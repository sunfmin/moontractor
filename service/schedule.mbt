///|
/// A local limit of an enrolled mandate: a count or a time, or
/// none, the owner's explicit choice, never a large number (docs/adr/0008).
priv enum Limit {
  Finite(Int32)
  Unlimited
}

///|
impl ToJson for Limit with fn to_json(self) {
  match self {
    Finite(n) => ToJson::to_json(n)
    Unlimited => Json::string("unlimited")
  }
}

///|
/// The limit as the store keeps it: NULL is none.
fn Limit::value(self : Limit) -> @moondb.Value {
  match self {
    Finite(n) => Int(n)
    Unlimited => Null
  }
}

///|
/// The limit in column `i` of `r`: NULL is none.
fn limit_at(r : @moondb.Row, i : Int32) -> Limit raise {
  if r.is_null(i) {
    Unlimited
  } else {
    Finite(r.int(i))
  }
}

///|
#derive(ToJson)
priv struct Plan {
  brief : @core.Brief
  phase : String
  due_ms : Int64?
  /// When what its next step does not wait for is told, unless another wake
  /// takes it along first (docs/adr/0086).
  gathered_ms : Int64?
  /// Whether `due_ms` is a not-before that new evidence waits for, rather
  /// than a fallback check it pre-empts.
  hold : Bool
  /// Why the next call is due, or what it waits for.
  due_reason : String
  /// The source a chosen reconsideration waits for, last read in part:
  /// nothing is due until it is read whole (docs/adr/0064).
  unread : String?
  /// What wakes a mandate that waits, and how to wake it by hand.
  wakes_on : String?
  /// What a waiting mandate awaits, as it was named, and what the runner
  /// last saw of it: nothing calls the agent until it comes
  /// (docs/adr/0014).
  awaits : String?
  /// How to go on when the owner alone can end this wait.
  fix : String?
  remaining : Limit
  seconds : Limit
  stalls : Int32
  last_turn : Int32
  interventions : Int32
  held : Bool
  /// Whether it explores other directions while a check waits: enrolled
  /// so, and ongoing validation work (docs/adr/0020).
  explore : Bool
  /// Its exploration policy, and which rule set it (docs/adr/0056).
  explore_rule : String?
  /// The explorations in a row that found nothing.
  quiet : Int32
  /// The concrete problems its turns named, open first.
  problems : Array[Json]?
  /// What it awaits, as its report named it.
  await_named : String?
  /// What the runner measured for it, each condition's samples and
  /// episodes (docs/adr/0026).
  signals : Array[Json]?
  /// Its exploration: the policy and how to change it, the question
  /// selected, why it won and when it is eligible, and the backlog
  /// (docs/adr/0027).
  exploration : Json?
}

///|
/// The part of the plan a wait's reporter needs, in the same terms and
/// units as runner status. A preview shows what applying it now would do.
fn Plan::wake(self : Plan, preview~ : Bool) -> Json {
  let fields : Map[String, Json] = {
    "preview": Json::boolean(preview),
    "due_reason": Json::string(self.due_reason),
    "due_ms": self.due_ms.map_or(Json::null(), ToJson::to_json),
    "gathered_ms": self.gathered_ms.map_or(Json::null(), ToJson::to_json),
    "hold": Json::boolean(self.hold),
    "awaits": self.awaits.map_or(Json::null(), Json::string),
    "wakes_on": self.wakes_on.map_or(Json::null(), Json::string),
    "fix": self.fix.map_or(Json::null(), Json::string),
  }
  fields.retain((_, v) => !(v is Null))
  Json::object(fields)
}

///|
/// Each enrolled mandate's next call. Pass `with_status=false` for
/// scheduling without building `problems`/`signals`/`exploration` JSON.
fn schedule(tx : @db.Tx, with_status~ : Bool = true) -> Array[Plan] raise {
  let at = @jobs.clock(tx)
  tx.query(enrolled, []).map(r => plan_row(tx, r, at, with_status~))
}

///|
/// `p` with the problems its turns named, open first, when it explores.
fn attach_problems(tx : @db.Tx, p : Plan) -> Plan raise {
  if p.explore {
    {
      ..p,
      problems: Some(problems_of(tx, p.brief.id)).filter(x => !x.is_empty()),
    }
  } else {
    p
  }
}

///|
/// The plan of mandate `id` alone, without scanning the whole store or
/// building unused status JSON; with its problems when `with_problems`.
fn plan_for(
  tx : @db.Tx,
  id : String,
  with_problems~ : Bool = false,
) -> Plan? raise {
  tx
  .query(enrolled_for, [Text(id)])
  .get(0)
  .map(r => {
    let p = plan_row(tx, r, @jobs.clock(tx), with_status=false)
    if with_problems {
      attach_problems(tx, p)
    } else {
      p
    }
  })
}

///|
/// Each enrolled mandate's next call: deterministic, so that no model runs
/// to learn that nothing happened. A wait for outside evidence calls no one
/// until new linked evidence, an owner update or the agent's own timer; a
/// timer is a fallback that evidence pre-empts unless the agent named it a
/// not-before (docs/adr/0010).
fn plan_row(
  tx : @db.Tx,
  r : @moondb.Row,
  at : Int64,
  with_status~ : Bool,
) -> Plan raise {
  let b = brief(r.text(0), at / 1000L)
  let changed = b.revision != r.int(1)
  let held = !r.is_null(10)
  // A held turn's outcome, by its number: one delivered to an origin
  // waits for its report there.
  let outcome = if held {
    tx
    .query("SELECT outcome FROM attempts WHERE turn=?", [Int(r.int(10))])
    .get(0)
    .map(row => row.text(0))
  } else {
    None
  }
  let delivered = outcome is Some("delivered" | "answered")
  let stored = opt_int64(r, 2)
  let hold = r.int(12) != 0
  let source = opt_text(r, 14)
  let active = b.status is ("ready" | "waiting" | "blocked")
  // New linked evidence ends a wait, and comes before a fallback check;
  // a not-before keeps it, remembered, until then.
  let review = r.text(3) == "review"
  let gathered = opt_int64(r, 27).filter(_ => active).map(t => t + GATHER_MS)
  let ripe = gathered.filter(t => t <= at && !review)
  let comes = active && (changed || stored is None || !hold)
  // So does a criterion that turned for the worse, once (docs/adr/0087).
  let turned = comes && !r.is_null(28)
  let linked = (comes && (!r.is_null(11) || ripe is Some(_))) || turned
  let phase = if review {
    "review"
  } else if linked {
    "unblock"
  } else if changed {
    if b.status == "ready" {
      "act"
    } else {
      "explore"
    }
  } else {
    r.text(3)
  }
  let calls = limit_at(r, 4)
  let off = if delivered {
    let turn = r.int(10)
    Some(
      "turn \{turn} was delivered to its origin conversation and awaits its report there; runner resolve \{turn} gives it up",
    )
  } else if outcome is Some("reviewing") {
    Some(reviewing(tx, r.int(10)))
  } else if held {
    Some(
      "an attempt is unfinished: runner status shows it, and runner resolve TURN releases an uncertain one",
    )
  } else if calls is Finite(0) {
    Some("its count of calls is spent: enable it again to renew")
  } else if b.order != "validate" {
    Some("notify-only work stays manual")
  } else if !active {
    Some("the mandate is \{b.status}")
  } else if r.is_null(15) {
    // Never run on its own: no model, no queue (docs/adr/0015).
    Some(
      "no origin conversation (" +
      (if r.is_null(19) {
        "none was bound: created outside Rex, before origins or unverified"
      } else {
        r.text(19)
      }) +
      "): " +
      parked(b.id),
    )
  } else if !delivers(r.text(15)) {
    Some(
      "its origin is a \{r.text(15)} conversation, to which no supported path delivers (docs/adr/0013): " +
      parked(b.id),
    )
  } else if !r.is_null(16) && r.text(3) != "review" {
    // One turn at a time in one conversation: the next waits for the
    // outstanding one's report.
    Some(
      "its origin conversation awaits the report of another mandate's turn \{r.int(16)}",
    )
  } else {
    None
  }
  let stored_why = opt_text(r, 13)
  let unread = if off is None &&
    !linked &&
    !changed &&
    reconsiders(stored_why.unwrap_or(""), opt_text(r, 22)) is Some(_) {
    opt_text(r, 26)
  } else {
    None
  }
  let due = if off is Some(_) || unread is Some(_) {
    None
  } else if linked {
    [opt_int64(r, 11).map_or(ripe, t => Some(t)), opt_int64(r, 28)]
    .iter()
    .filter_map(t => t)
    .minimum()
  } else if !changed {
    stored
  } else if b.status == "ready" {
    Some(r.int64(9))
  } else if b.mode == "ongoing" {
    Some(r.int64(9) + backoff(r.int(6)))
  } else {
    None
  }
  // What can wake it: the source, the repairs beside it and the issues its
  // next step names (docs/adr/0036).
  let watched = if replaying() {
    source.map(s => {
      let others = named_issues(tx, b.id, b.next, awaits_of(tx, b.id)).0.filter(n => {
          !s.split(" ").any(w => w.trim_end(chars=",") == n)
        },
      )
      [s, ..others].join(" and ")
    })
  } else {
    source.filter(s => crew_title(s) is Some(_))
  }
  let named = opt_text(r, 17)
  let installation = named.map_or(false, a => a.has_prefix(installed_prefix))
  let waits_for = match watched {
    Some(s) => "new evidence from \{s} or an owner update"
    None if installation => "the installation or an owner update"
    None => "an owner update: no source is followed, so no evidence can wake it"
  }
  let explore = r.int(20) != 0 && b.mode == "ongoing" && b.order == "validate"
  // A check an exploring mandate keeps waiting for while it goes on.
  let open_check = explore && off is None && named is Some(_)
  let waiting = off is None && due is None && b.status != "ready"
  let owner_only = waiting &&
    watched is None &&
    !installation &&
    gathered is None &&
    unread is None
  let awaits = if waiting || open_check {
    Some(
      match (named, watched) {
        (Some(a), _) if installation =>
          "the installed \{a[installed_prefix.length():]}, which the runner checks itself each minute; last seen: " +
          (if r.is_null(18) { "not yet checked" } else { r.text(18) }) +
          opt_text(r, 25).map_or("", told => {
            "; told of \{told}, so only a later one wakes it"
          })
        (Some("owner") | None, None) if owner_only =>
          "the owner: nothing it follows can end this wait"
        (Some("owner") | None, None) => "the owner"
        // What it follows still wakes it while the agent names the owner:
        // `wakes_on` and the pass say the same (docs/adr/0041).
        (_, Some(s)) if crew_title(s) is Some(_) =>
          "a question, a worker needing help or a report from \{s}, or an owner update"
        (a, Some(s)) =>
          (if a is Some("owner") { "the owner, or " } else { "" }) +
          "a material change of \{s}: an ask, stuck, a closure without its work, a wait added, a person's comment, or the work done"
        (Some(a), None) => "\{a}, which no followed source can show"
      },
    )
  } else {
    None
  }
  let due_reason = match (off, due) {
    (Some(why), _) => why
    (None, None) if unread is Some(s) => unread_why(s)
    (None, Some(_)) if review =>
      match stored_why {
        Some(w) if keeps_review_reason(w) => w
        _ =>
          "Repeated stalls require evidence review after backoff or any later requested wake."
      }
    (None, Some(_)) if turned => turned_why
    (None, Some(_)) if linked =>
      "\{linked_evidence_prefix} from \{source.unwrap()}"
    (None, Some(_)) if changed =>
      "\{owner_update_prefix} at revision \{b.revision}"
    (None, Some(_)) if hold =>
      "the agent's not-before; new evidence waits for it"
    (None, Some(_)) => stored_why.unwrap_or(ready_work_why)
    (None, None) =>
      stored_why.map_or("", w => w + "; ") + "waits for " + waits_for
  }
  {
    brief: b,
    phase,
    due_ms: due,
    // Past it, a hold or what is still unread decides, not this time.
    gathered_ms: gathered.filter(t => t > at),
    hold: hold && due is Some(_) && !linked && !changed,
    due_reason,
    unread,
    awaits,
    fix: if owner_only {
      Some(
        "Only an owner update can wake it. To resume work once this wait is recorded, use `mandate report` with `--status ready`, a new `--key` and `--revision \{b.revision}`.",
      )
    } else {
      None
    },
    wakes_on: if (off is None && due is None) || open_check {
      Some(
        match watched {
          Some(s) => "a material change of \{s} wakes it; or report or steer it"
          None =>
            "follow a source with briefing follow \{b.id} --revision \{b.revision} --source 'crew:TITLE', or report or steer it"
        },
      )
    } else {
      None
    },
    remaining: calls,
    seconds: limit_at(r, 5),
    stalls: r.int(6),
    last_turn: r.int(7),
    interventions: r.int(8),
    held,
    explore,
    explore_rule: if with_status {
      Some(rule_of(b, r.int(20), r.int(24)))
    } else {
      None
    },
    quiet: r.int(21),
    await_named: named,
    problems: if with_status && explore {
      Some(problems_of(tx, b.id)).filter(p => !p.is_empty())
    } else {
      None
    },
    signals: if with_status && explore {
      Some(signals_of(tx, b.id)).filter(s => !s.is_empty())
    } else {
      None
    },
    exploration: if with_status && explore {
      Some(
        exploration_of(
          tx,
          b.id,
          r.int(20),
          r.int(21),
          opt_text(r, 22),
          r.int(23),
          r.int(7),
        ),
      )
    } else {
      None
    },
  }
}

///|
/// Shared SELECT body for `enrolled` and `enrolled_for`.
let enrolled_select : String =
  #|SELECT h.brief,e.revision,e.due,e.phase,e.budget,e.seconds,e.stalls,e.last_turn,e.interventions,e.changed,
  #| (SELECT MAX(turn) FROM attempts WHERE id=e.id AND ended IS NULL), (SELECT wake FROM following WHERE id=e.id AND retry=0),
  #| e.hold,e.why,(SELECT source||COALESCE(' and the repair '||(SELECT group_concat(checkout||'#'||issue,', ') FROM actions WHERE id=e.id AND followed=1)||' it opened','') FROM following WHERE id=e.id),
  #| o.engine,(SELECT MIN(a.turn) FROM attempts a JOIN origins s ON s.serial=a.origin
  #|  WHERE a.ended IS NULL AND a.outcome<>'reviewing' AND a.id<>e.id AND s.block=o.block AND s.conversation=o.conversation),
  #| e.awaits,e.awaited,
  #| (SELECT why FROM origins WHERE id=e.id AND ended IS NOT NULL ORDER BY serial DESC LIMIT 1),
  #| e.explore,e.quiet,e.chosen,e.research,e.rule,e.acknowledged,
  #| (SELECT source FROM following WHERE id=e.id AND retry=1),
  #| (SELECT MIN(at) FROM gathered WHERE id=e.id),
  #| (SELECT MIN(due) FROM turnings WHERE id=e.id AND told IS NULL)
  #|FROM enrollment e LEFT JOIN origins o ON o.id=e.id AND o.ended IS NULL JOIN history h ON h.seq=(
  #| SELECT MAX(seq) FROM history WHERE id=e.id AND brief IS NOT NULL)

///|
/// Each enrolled mandate with its latest brief, whether an attempt of it is
/// unfinished (by the `unfinished` index), its linked wake and source, its
/// origin's engine, another mandate's turn outstanding in the same
/// conversation, what it awaits, and why its last origin ended. The source
/// names the repairs followed beside it (docs/adr/0021).
let enrolled : String = enrolled_select + "\nORDER BY e.id"

///|
let enrolled_for : String = enrolled_select + "\nWHERE e.id=?"

///|
/// Refund one turn to `id`'s enrollment budget when it never launched/delivered.
fn refund_turn(tx : @db.Tx, id : String) -> Unit raise {
  tx.execute(
    "UPDATE enrollment SET budget=budget+1 WHERE id=? AND budget IS NOT NULL",
    [Text(id)],
  )
}

///|
fn backoff(stalls : Int32) -> Int64 {
  60000L << stalls.min(6)
}

///|
fn next_due(tx : @db.Tx) -> Int64? raise {
  // Wake on a competing lease even when its held mandate is the sole
  // enrollment. A killed runner cannot announce its own disappearance.
  if tx
    .query(
      "SELECT COALESCE(j.lease_until,0) FROM attempts a JOIN jobs j ON j.id=a.job WHERE a.outcome IN ('checking','external')",
      [],
    )
    .get(0)
    is Some(r) {
    return Some(r.int64(0) + 1L)
  }
  // An origin's answer is applied at once.
  if !tx
    .query("SELECT 1 FROM attempts WHERE outcome='answered' LIMIT 1", [])
    .is_empty() {
    return Some(0L)
  }
  // A reviewer running in Rex is looked at every few seconds, with no
  // model: its answer, its terminal's closure, its lifetime.
  let mut due = if tx
    .query("SELECT 1 FROM attempts WHERE outcome='reviewing' LIMIT 1", [])
    .is_empty() {
    None
  } else {
    Some(@jobs.clock(tx) + REVIEW_POLL_MS)
  }
  for p in schedule(tx, with_status=false) {
    // Held or handed off, only its due time says when to look.
    let gathered = if p.held { None } else { p.gathered_ms }
    for t in [p.due_ms, gathered].iter().filter_map(t => t) {
      if due is None || due.unwrap() > t {
        due = Some(t)
      }
    }
  }
  due
}

///|
fn score(p : Plan, turn : Int32) -> Int32 {
  let priority = match p.brief.priority {
    "urgent" => 3
    "high" => 2
    "low" => 0
    _ => 1
  }
  let task = match p.phase {
    "unblock" | "verify" | "experiment" | "review" | "correct" => 2
    "explore" => 0
    _ => 1
  }
  priority * 3 + task + (turn - p.last_turn) / 2
}

///|
/// A report can be applied inside a savepoint to read its plan without
/// a runner job. Only a turn with a job can deliver, review or claim work.
priv struct PlannedTurn[Job] {
  plan : Plan
  number : Int32
  job : Job
}

///|
type Turn = PlannedTurn[@jobs.Job]

///|
fn claim(job : @jobs.Job) -> Turn? raise {
  job.store.write(dry_run=false, tx => {
    reconcile(tx)
    let at = @jobs.clock(tx)
    guard @jobs.owns(tx, job.id, @jobs.pid()) &&
      tx
      .query(
        "SELECT 1 FROM attempts WHERE outcome IN ('checking','external')",
        [],
      )
      .is_empty() else {
      return None
    }
    // The next question of a mandate free for one, a measured anomaly a
    // check's evidence went before among them (docs/adr/0027).
    select_all(tx)
    let n = tx.query("SELECT COALESCE(MAX(turn),0)+1 FROM attempts", [])[0].int(
      0,
    )
    let mut chosen : Plan? = None
    let mut best = (-1, 0, false, 0L)
    for p in schedule(tx, with_status=false) {
      let end = p.brief.deadline.map(s => @string.parse_int64(s))
      let rank = (score(p, n), -p.last_turn, end is Some(_), -end.unwrap_or(0L))
      if p.due_ms is Some(due) && due <= at && rank > best {
        best = rank
        chosen = Some(p)
      }
    }
    guard chosen is Some(p) else { return None }
    let p = attach_problems(tx, p)
    tx.execute(
      "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(?,?,?,?,?,?,?,?,'checking')",
      [
        Int(n),
        Text(p.brief.id),
        Int(p.brief.revision),
        Text(job.id),
        Int(@jobs.pid()),
        Text(p.phase),
        Int64(p.due_ms.unwrap()),
        Int64(at),
      ],
    )
    Some({ plan: p, number: n, job, })
  }).0
}

///|
fn Turn::valid(self : Turn, tx : @db.Tx) -> Bool raise {
  let b = self.plan.brief
  @jobs.owns(tx, self.job.id, @jobs.pid()) &&
  tx
  .query(
    "SELECT 1 FROM enrollment e JOIN attempts a ON a.id=e.id WHERE e.id=? AND e.last_turn IN (?,?) AND a.turn=? AND a.outcome IN ('checking','external')",
    [Text(b.id), Int(self.plan.last_turn), Int(self.number), Int(self.number)],
  )
  .length() ==
  1 &&
  latest(tx, b.id, now(tx)) is Some(current) &&
  b.revision == current.revision &&
  current.status != "expired"
}
