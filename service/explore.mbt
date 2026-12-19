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
  #|This mandate explores while a check waits. On an exploration, choose one question within the mandate's scope that earlier turns have not settled, using their evidence and the problems the details list, for example wasted CPU, disk I/O or model calls, a missed handoff or usability friction. Say problem, a short stable name of the concrete problem, on every report about it: with failed for a failed attempt at it, and resolved:true only once its actual result is verified (installed, reproduced gone, compared). When one run verified several named problems resolved, list each in resolved_problems, the one list a report may hold: [{"problem":"its name","fact":"the evidence that verified it"}], one entry per problem with evidence of its own; never list one from prose, a closed ticket or a shared release alone. Pursue a finding through comparison, reproduction, a tracker follow-up when granted, installation and independent verification. An exploration that finds nothing reports status waiting, unchanged:true and its result in one sentence. Time passing starts no exploration: to have one, name lead, one specific question within the scope not yet tried, what and why in a sentence; with no lead you are not called until a check's evidence, an appointment or the owner. Keep the waiting check's await: it comes back to you when its evidence does, even when it comes while you answer another turn.

///|
/// The report field that names a specific investigation not yet tried:
/// the one thing that makes an exploration due (docs/adr/0020).
let lead_field : String = "lead"

///|
/// Why an exploration of `lead` is due: the wake its turn keeps, by which
/// a lead once explored is known as tried.
fn lead_why(lead : String) -> String {
  "\{exploration_why}, the lead the agent named: \{lead}"
}

///|
/// The lead an exploration's wake `why` names, or None.
fn lead_of(why : String) -> String? {
  why.strip_prefix(lead_why("")).map(l => l.to_owned())
}

///|
/// The lead `json` names, when mandate `id` has explored it in no turn
/// before: one line, at most 200 characters.
fn untried_lead(tx : @db.Tx, id : String, json : Json) -> String? raise {
  let lead = line(field(json, lead_field), 200)
  guard lead != "" &&
    tx
    .query("SELECT 1 FROM attempts WHERE id=? AND wake=? LIMIT 1", [
      Text(id),
      Text(lead_why(lead)),
    ])
    .is_empty() else {
    return None
  }
  Some(lead)
}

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
  why.has_prefix(await_came) ||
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
/// Keep what a turn of an exploring mandate showed (docs/adr/0020): the
/// problem it named, with its last fact and its failed attempts in a row,
/// and the explorations in a row that found nothing. Answers the problem to
/// review, when this was the second failed attempt in a row at it and no
/// review of it waits for new evidence, and that count.
fn Turn::pursue(
  self : Turn,
  tx : @db.Tx,
  json : Json,
  current : @core.Brief,
  finished~ : Bool,
  failed~ : Bool,
  resolutions~ : Map[String, String],
) -> (String?, Int32) raise {
  let plan = self.plan
  let id = plan.brief.id
  // New evidence or the owner's word: a review held for it may run again.
  if renewed(plan.due_reason) {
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
  // Problems one verification run resolved together, each with its own
  // evidence (docs/adr/0022).
  for problem, fact in resolutions {
    tx.execute(
      "UPDATE problems SET status='resolved',fact=?,failed=NULL,failures=0,turn=? WHERE id=? AND problem=?",
      [Text(fact), Int(self.number), Text(id), Text(problem)],
    )
  }
  let progress = finished ||
    ToJson::to_json(current.evidence) != ToJson::to_json(plan.brief.evidence) ||
    (problem != "" && known is None) ||
    resolved ||
    !resolutions.is_empty()
  let quiet = if progress {
    0
  } else if plan.due_reason.has_prefix(exploration_why) {
    plan.quiet + 1
  } else {
    plan.quiet
  }
  tx.execute("UPDATE enrollment SET quiet=? WHERE id=?", [Int(quiet), Text(id)])
  (if repeat { Some(problem) } else { None }, quiet)
}

///|
/// The report field that names the problems one verification run resolved
/// together, each with its own evidence (docs/adr/0022).
let resolved_problems : String = "resolved_problems"

///|
/// The problems a report resolves by its `resolved_problems` list, as
/// problem to fact: none without it. Err says why it could resolve
/// something falsely: a list that is empty or not one; an entry without a
/// problem an earlier turn of `id` named or without nonblank evidence of
/// its own; a name twice; one fact for two; a failed attempt beside it; or
/// the report's own problem listed and not resolved. Only an exploring
/// turn's report may carry one (`exploring`).
fn resolutions(
  tx : @db.Tx,
  id : String,
  json : Json,
  exploring~ : Bool,
) -> Result[Map[String, String], String] raise {
  guard json is Object(obj) && obj.get(resolved_problems) is Some(given) else {
    return Ok(Map([]))
  }
  let refuse = (why : String) => {
    Err(
      "resolved_problems is a list of {\"problem\",\"fact\"}, one for each problem an earlier turn named and this run verified resolved, each with evidence of its own: \{why}",
    )
  }
  guard exploring else {
    return refuse("only an exploring turn resolves problems")
  }
  guard given is Array(entries) && !entries.is_empty() else {
    return refuse("it is not a nonempty list")
  }
  if field(json, "failed") != "" {
    return refuse("failed says this step failed")
  }
  let out : Map[String, String] = Map([])
  for e in entries {
    let problem = line(field(e, "problem"), 80)
    let fact = field(e, "fact")
    if problem == "" || fact == "" {
      return refuse("an entry has no problem or no fact")
    }
    if out.contains(problem) {
      return refuse("\{problem} is listed twice")
    }
    if out.values().any(f => f == fact) {
      return refuse("two problems share one fact")
    }
    if tx
      .query("SELECT 1 FROM problems WHERE id=? AND problem=?", [
        Text(id),
        Text(problem),
      ])
      .is_empty() {
      return refuse("no earlier turn named \{problem}")
    }
    out[problem] = fact
  }
  let own = line(field(json, "problem"), 80)
  if own != "" && !(json is { "resolved": true, .. }) && out.contains(own) {
    return refuse("problem \{own} is reported open beside it")
  }
  Ok(out)
}
