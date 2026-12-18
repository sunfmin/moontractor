///|
/// Why an exploration is due: another direction of an ongoing mandate's
/// scope while a check waits (docs/adr/0020). A turn whose trigger starts
/// with it is an exploration.
let exploration_why : String = "an exploration of another direction in the mandate's scope"

///|
/// Why a review is due after two failed attempts in a row at one problem.
let repair_review : String = "two failed attempts in a row at problem "

///|
/// What an exploring conversation is told, beside the rules every turn
/// gets: no checklist, only how to choose and report (docs/adr/0020).
let exploration_instructions : String =
  #|This mandate explores while a check waits. On an exploration, choose one question within the mandate's scope that earlier turns have not settled, using their evidence and the problems the details list, for example wasted CPU, disk I/O or model calls, a missed handoff or usability friction. Say problem, a short stable name of the concrete problem, on every report about it: with failed for a failed attempt at it, and resolved:true only once its actual result is verified (installed, reproduced gone, compared). Pursue a finding through comparison, reproduction, a tracker follow-up when granted, installation and independent verification. An exploration that finds nothing reports status waiting, unchanged:true and its result in one sentence. Keep the waiting check's await: it comes back to you when its evidence does.

///|
/// The delay before the next exploration after `quiet` explorations in a
/// row that found nothing: 900, 1800, then 3600 seconds, hourly after.
fn cadence(quiet : Int32) -> Int64 {
  if quiet <= 0 {
    900000L
  } else if quiet == 1 {
    1800000L
  } else {
    3600000L
  }
}

///|
/// Whether a turn due for `why` was woken by something new: linked
/// evidence, an awaited build or the owner's word.
fn renewed(why : String) -> Bool {
  why.has_prefix("new linked evidence") ||
  why.has_prefix("its await came") ||
  why.has_prefix("an owner update")
}

///|
/// `runner explore ID` (`on`) or `--off`: Some refusal, or None when done.
/// On, for an enrolled ongoing validation mandate, its first exploration is
/// due now unless something else is; off withdraws a due exploration and
/// keeps the rest: evidence, waits, problems, origin, grant and limits.
fn explore(tx : @db.Tx, id : String, on : Bool) -> @core.Answer? raise {
  if tx.query("SELECT 1 FROM enrollment WHERE id=?", [Text(id)]).is_empty() {
    return Some(
      @core.Answer::usage(
        "enable `\{id}` first: only an enrolled mandate explores",
      ),
    )
  }
  if !on {
    tx.execute(
      "UPDATE enrollment SET explore=0,due=CASE WHEN why LIKE ? THEN NULL ELSE due END,why=CASE WHEN why LIKE ? THEN NULL ELSE why END WHERE id=?",
      [Text(exploration_why + "%"), Text(exploration_why + "%"), Text(id)],
    )
    return None
  }
  guard latest(tx, id, now(tx)) is Some(b) &&
    b.mode == "ongoing" &&
    b.order == "validate" else {
    return Some(
      @core.Answer::usage(
        "only an ongoing validation mandate explores: finite, time-boxed and notify-only work keep their waits",
      ),
    )
  }
  tx.execute("UPDATE enrollment SET explore=1 WHERE id=?", [Text(id)])
  if b.status is ("waiting" | "blocked") {
    tx.execute(
      "UPDATE enrollment SET revision=?,due=?,hold=0,phase='explore',why=? WHERE id=? AND due IS NULL AND phase<>'review'",
      [
        Int(b.revision),
        Int64(@jobs.clock(tx)),
        Text(exploration_why + ": turned on by the owner"),
        Text(id),
      ],
    )
  }
  None
}

///|
/// The problems mandate `id`'s turns named, open first, the last 10.
fn problems_of(tx : @db.Tx, id : String) -> Array[Json] raise {
  tx
  .query(
    "SELECT problem,status,fact,failed,failures,reviewed FROM problems WHERE id=? ORDER BY status='resolved',turn DESC LIMIT 10",
    [Text(id)],
  )
  .map(r => {
    let json : Map[String, Json] = {
      "problem": Json::string(r.text(0)),
      "status": Json::string(r.text(1)),
      "fact": Json::string(r.text(2)),
      "failures": ToJson::to_json(r.int(4)),
      "review_waits_for_new_evidence": Json::boolean(r.int(5) == 1),
    }
    if !r.is_null(3) {
      json["failed"] = Json::string(r.text(3))
    }
    Json::object(json)
  })
}

///|
/// Where a turn of an exploring mandate leads (docs/adr/0020): the phase,
/// when it is due and why, and what it awaits. Two failed attempts in a row
/// at one problem, with no review of it since new evidence, start one
/// review; an agent's timer is kept; ready work goes on now; else the next
/// turn explores, after `cadence` of the explorations in a row that found
/// nothing. Keeps each named problem and that count.
fn Turn::pursue(
  self : Turn,
  tx : @db.Tx,
  json : Json,
  current : @core.Brief,
  finished~ : Bool,
  stalled~ : Bool,
  failed~ : Bool,
  stalls~ : Int32,
  timer~ : Int64?,
  not_before~ : Bool,
  awaited~ : String?,
) -> (String, Int64?, String, String?) raise {
  let plan = self.plan
  let id = plan.brief.id
  let at = @jobs.clock(tx)
  let renewal = renewed(plan.due_reason)
  if renewal {
    tx.execute("UPDATE problems SET reviewed=0 WHERE id=?", [Text(id)])
  }
  let problem = line(field(json, "problem"), 80)
  let resolved = problem != "" && !failed && json is { "resolved": true, .. }
  let known = if problem == "" {
    None
  } else {
    tx
    .query("SELECT failures,reviewed FROM problems WHERE id=? AND problem=?", [
      Text(id),
      Text(problem),
    ])
    .get(0)
    .map(r => (r.int(0), r.int(1) == 1))
  }
  let failures = if failed { known.map_or(0, k => k.0) + 1 } else { 0 }
  let repeat = failures >= 2 && known is Some((_, false))
  if problem != "" {
    tx.execute(
      (
        #|INSERT INTO problems(id,problem,status,fact,failed,failures,reviewed,turn) VALUES(?,?,?,?,?,?,?,?)
        #|ON CONFLICT(id,problem) DO UPDATE SET status=excluded.status,fact=excluded.fact,failed=excluded.failed,failures=excluded.failures,reviewed=MAX(reviewed,excluded.reviewed),turn=excluded.turn
      ),
      [
        Text(id),
        Text(problem),
        Text(if resolved { "resolved" } else { "open" }),
        Text(field(json, "fact")),
        if failed {
          Text(field(json, "failed"))
        } else {
          Null
        },
        Int(if repeat { 0 } else { failures }),
        Int(if repeat { 1 } else { 0 }),
        Int(self.number),
      ],
    )
  }
  let progress = finished ||
    ToJson::to_json(current.evidence) != ToJson::to_json(plan.brief.evidence) ||
    (problem != "" && known is None) ||
    resolved
  let explored = plan.due_reason.has_prefix(exploration_why)
  let quiet = if progress {
    0
  } else if explored {
    plan.quiet + 1
  } else {
    plan.quiet
  }
  tx.execute("UPDATE enrollment SET quiet=? WHERE id=?", [Int(quiet), Text(id)])
  // The check that waits keeps what it awaits while other work goes on,
  // until a turn woken for it says what it waits for now.
  let waiting = current.status != "ready"
  let awaits = match awaited {
    Some(a) if waiting => Some(a)
    _ if renewal => None
    _ =>
      tx
      .query(
        "SELECT awaits FROM enrollment WHERE id=? AND awaits IS NOT NULL",
        [Text(id)],
      )
      .get(0)
      .map(r => r.text(0))
  }
  let ready = if current.evidence.is_empty() { "act" } else { "verify" }
  let (phase, due, why) = if repeat {
    ("review", Some(at), repair_review + problem)
  } else if timer is Some(delay) {
    (
      "unblock",
      Some(at + delay),
      if not_before {
        "the agent's not-before"
      } else {
        "the agent's fallback check; new evidence comes first"
      },
    )
  } else if finished {
    ("explore", Some(at + backoff(stalls)), "the next round")
  } else if !waiting && !stalled {
    (ready, Some(at), "ready work")
  } else if !waiting && failed {
    (ready, Some(at + backoff(stalls)), "backoff after a failed attempt")
  } else {
    let delay = cadence(quiet)
    (
      "explore",
      Some(at + delay),
      exploration_why +
      ": no ready work, \{delay / 1000L} s after the last turn" +
      (if quiet > 0 {
        " and \{quiet} exploration(s) in a row that found nothing"
      } else {
        ""
      }),
    )
  }
  (phase, due, why, awaits)
}
