///|
let report_fields : Array[String] = [
  "fact", "next", "status", "check", "reference", "validation", "failed", "hypothesis",
  "before", "after", "timing", "quality", "resources", "unknowns", "measured", "value",
  "unit", "subject", "hold", "drop",
]

///|
fn[Job] PlannedTurn::end(
  self : PlannedTurn[Job],
  tx : @db.Tx,
  outcome : String,
  reply? : Reply,
) -> Json raise {
  tx.execute(
    "UPDATE attempts SET outcome=?, ended=?, usage=?, detail=? WHERE turn=? AND outcome IN ('checking','external','answered','reviewing')",
    [
      Text(outcome),
      if outcome == "uncertain" {
        Null
      } else {
        Int64(@jobs.clock(tx))
      },
      reply.map_or(Null, r => Text(r.usage.stringify())),
      reply.map_or(Null, r => Text(r.report.stringify())),
      Int(self.number),
    ],
  )
  if changes(tx) == 0 {
    return { "runner": "superseded" }
  }
  let result : Json = {
    "runner": Json::string(outcome),
    "turn": ToJson::to_json(self.number),
    "id": Json::string(self.plan.brief.id),
  }
  tx.change(kind="attempt", id=self.plan.brief.id, from=None, to=Some(result))
  result
}

///|
/// One pass: answers an origin sent back and reviewers' answers come
/// first; then at most one due turn, which goes to the conversation bound
/// to its mandate, its origin, or, for an independent review, to a fresh
/// reviewer in a Rex terminal beside it. The runner starts no engine of its
/// own, and a mandate with no origin is never due (docs/adr/0015).
async fn pass(job : @jobs.Job, db : String) -> @core.Answer {
  let meter = Meter::new()
  defer flush(job.store, meter)
  recount(job.store)
  settle(job)
  if receive_answers(job) is Some(result) {
    return handoff(result)
  }
  if settle_reviews(job) is Some(result) {
    return handoff(result)
  }
  guard claim(job) is Some(turn) else { return handoff({ "runner": "idle" }) }
  let m = meter.for_mandate(Some(turn.plan.brief.id))
  guard job.store.read(tx => bound(tx, turn.plan.brief.id)) is Some(o) else {
    // Unbound since it was claimed: nothing is sent, nothing runs.
    return handoff(
      job.store.write(dry_run=false, tx => turn.end(tx, "superseded")).0,
    )
  }
  if turn.plan.phase == "review" {
    return handoff(turn.review(o, db, meter=m))
  }
  handoff(turn.deliver(o, db, meter=m))
}

///|
/// Shared atomic pre-flight for both delivered turns and independent
/// reviews: verify lease, revision and bound origin, debit budget, and
/// frame the turn's context.
fn prepare_turn(
  tx : @db.Tx,
  turn : Turn,
  o : Origin,
  tracker~ : Json,
  first~ : Bool,
  review~ : Bool,
) -> Result[(Map[String, Json], Bool), Json] raise {
  let id = turn.plan.brief.id
  guard turn.valid(tx) && bound(tx, id) is Some(now) && now.serial == o.serial else {
    return Err(turn.end(tx, "superseded"))
  }
  tx.execute("UPDATE enrollment SET budget=budget-1,last_turn=? WHERE id=?", [
    Int(turn.number),
    Text(id),
  ])
  Ok(turn.framed(tx, tracker~, first~, review~))
}

///|
/// Read a trimmed string field from report JSON `json` at `name` (empty for
/// missing or non-string values). Distinct from `label`, which preserves
/// whitespace and stringifies numbers.
fn field(json : Json, name : String) -> String {
  if json is Object(obj) && obj.get(name) is Some(String(s)) {
    s.trim().to_owned()
  } else {
    ""
  }
}

///|
/// Only report fields cross from model output to a mandate write. The
/// runner supplies the operation, revision, key and target.
fn[Job] PlannedTurn::report(
  self : PlannedTurn[Job],
  json : Json,
  key : String,
) -> @core.MandateVerb? {
  guard json is Object(obj) else { return None }
  let b = self.plan.brief
  let request : Map[String, Json] = {
    "command": "mandate",
    "verb": "report",
    "id": Json::string(b.id),
    "revision": ToJson::to_json(b.revision),
    "key": Json::string(key),
  }
  for name in report_fields {
    if obj.get(name) is Some(value) {
      request[name] = value
    }
  }
  let parsed : @core.Request = @json.from_json(Json::object(request)) catch {
    _ => return None
  }
  if parsed is Mandate(verb) {
    Some(verb)
  } else {
    None
  }
}

///|
/// Whether two next steps are one: a closing 。 alone makes no other.
fn same_step(a : String, b : String) -> Bool {
  a.trim_end(chars="。") == b.trim_end(chars="。")
}

///|
/// The latest applied working report of mandate `id` and its outcome,
/// excluding reviews and rejected reports.
fn last_report(tx : @db.Tx, id : String) -> (Json?, String) raise {
  tx
  .query(
    "SELECT detail,outcome FROM attempts WHERE id=? AND detail IS NOT NULL AND outcome NOT IN ('reviewed','rejected') ORDER BY turn DESC LIMIT 1",
    [Text(id)],
  )
  .get(0)
  .map_or((None, ""), r => (Some(@json.parse(r.text(0))), r.text(1)))
}

///|
fn[Job] PlannedTurn::apply(
  self : PlannedTurn[Job],
  tx : @db.Tx,
  reply : Reply,
) -> Json raise {
  let plan = self.plan
  let b = plan.brief
  let json = reply.report
  // Whatever a reviewer says of the mandate's state, its answer is the next
  // thing the origin takes up, and finishing stays with the origin.
  if plan.phase == "review" && json is Object(fields) {
    fields["status"] = "ready"
    fields.remove("finish")
  }
  let at = @jobs.clock(tx)
  let key = internal_key(tx, b.id, "runner-\{self.number}")
  let review = plan.phase == "review"
  let review_fields = ["review", "hypothesis", "experiment", "falsifier"]
  let previous = last_report(tx, b.id).0
  let same = previous is Some(old) && field(old, "fact") == field(json, "fact")
  let failed = field(json, "failed") != ""
  let invalid = if review {
    field(json, "review") == "" ||
    // The experiment it ran, or a new one for the origin to run.
    (
      field(json, "observation") == "" &&
      (
        review_fields.iter().any(k => field(json, k) == "") ||
        (
          previous is Some(old) &&
          field(old, "hypothesis") == field(json, "hypothesis")
        )
      )
    )
  } else {
    plan.phase == "experiment" &&
    field(json, "observation") == "" &&
    !reviewer_ran(tx, b.id)
  }
  // What ends the wait, named explicitly; refused when nothing could show
  // it (docs/adr/0014).
  let followed = tx
    .query("SELECT source FROM following WHERE id=? AND source<>'local'", [
      Text(b.id),
    ])
    .get(0)
    .map(r => r.text(0))
    .filter(valid_source)
  let named = field(json, "await")
  let awaited = if review {
    Ok(None)
  } else if !replaying() && (named == "each" || !waited(named).is_empty()) {
    Err(
      "await linked for a followed crew, owner, or installed:PROGRAM>=VERSION",
    )
  } else {
    awaited_of(
      json,
      followed is Some(_),
      goal=followed.map_or(false, s => s.has_prefix("goal:")),
    )
  }
  // An exploring mandate goes on elsewhere while a check waits, and
  // reviews only a repair that failed twice (docs/adr/0020).
  let exploring = plan.explore && !review
  let resolutions = resolutions(tx, b.id, json, exploring~)
  // A research turn's answer, checked before anything is kept
  // (docs/adr/0029).
  let research = researched(tx, self, json, exploring~)
  let settled = if review { Ok(Map([])) } else { answers(tx, b.id, json) }
  let handled = if review { Ok(None) } else { handled(json) }
  let refused = if invalid {
    Some(
      if review {
        "a review needs a nonblank review, and either observation, what the experiment it ran showed, or hypothesis, experiment and falsifier, the hypothesis other than the last"
      } else {
        no_observation
      },
    )
  } else if awaited is Err(why) {
    Some(why)
  } else if resolutions is Err(why) {
    Some(why)
  } else if research is Err(why) {
    Some(why)
  } else if settled is Err(why) {
    Some(why)
  } else if handled is Err(why) {
    Some(why)
  } else {
    match self.report(json, key) {
      None =>
        Some(
          "the report does not parse: fact, next and status are strings, check and measured whole numbers, value a string, validation exactly test, measurement or observation, before and after strings of seconds",
        )
      Some(verb) =>
        refusal(
          append(tx, verb, b.id, key, agent_failed=failed, turn=self.number),
        )
    }
  }
  if refused is Some(why) {
    return self.refuse(tx, json, why, reply)
  }
  let finish_refused = if !failed && json is { "finish": true, .. } {
    let key = internal_key(tx, b.id, key + "-finish")
    refusal(
      append(
        tx,
        Finish(id=b.id, key~, revision=b.revision + 1, dry_run=false),
        b.id,
        key,
        turn=self.number,
      ),
    )
  } else {
    None
  }
  let finished = !failed &&
    json is { "finish": true, .. } &&
    finish_refused is None
  let current = latest(tx, b.id, now(tx)).unwrap()
  // The report's own word that nothing moved, which nothing beside it undoes.
  let said_stalled = json is { "unchanged": true, .. } || failed
  // The installation this turn told, whatever it was due for (a delivery
  // tried again says so instead), and the version it told: what this report
  // acknowledges, not what came since (docs/adr/0061).
  let told = told_installation(tx, self.number)
  let verified = !review &&
    verified_build(tx, b, self.number, json, told, awaited.unwrap_or(None))
  let stalled = same ||
    said_stalled ||
    (
      !finished &&
      !verified &&
      current.evidence.length() == b.evidence.length() &&
      same_step(b.next, current.next)
    )
  let stalls = if review {
    plan.stalls
  } else if stalled {
    plan.stalls + 1
  } else {
    0
  }
  let waiting = current.status != "ready"
  let timer = if waiting &&
    json is { "wake_seconds": Number(s, ..), .. } &&
    s >= 1 &&
    s <= 86400 &&
    s == s.to_int().to_double() {
    Some((s * 1000).to_int64())
  } else {
    None
  }
  // A timer is a fallback check that new evidence pre-empts, unless the
  // agent names it a not-before (docs/adr/0010).
  let not_before = timer is Some(_) && json is { "not_before": true, .. }
  // A review and its experiment that moved nothing are not tried again
  // until something new arrives.
  let fruitless = plan.phase == "experiment" && stalled
  // Waiting with no timer of its own, a mandate needs no call until a
  // signal: time passing is none.
  // A conclusion is kept with its thread; a transfer worth testing, or
  // one a local test supported, is a finding handed to pursue (docs/adr/0029).
  let research_found = research is Ok(Some((a, record))) &&
    keep_conclusion(tx, b.id, self.number, a, record)
  settle_answered(tx, settled.unwrap_or(Map([])))
  let settled_named = !review &&
    self.settle_requests(tx, handled.unwrap_or(None))
  // The problem to review, if any.
  let repair = if exploring {
    self.pursue(
      tx,
      json,
      current,
      finished~,
      failed~,
      // A question settled on evidence is a finding (docs/adr/0085).
      found=research_found || !settled.unwrap_or(Map([])).is_empty(),
      resolutions=resolutions.unwrap_or(Map([])),
    )
  } else {
    None
  }
  // The questions the report proposes joined the backlog as it came, but
  // one an earlier build received (docs/adr/0085); which is explored next,
  // and when, is selected once the turn has ended (docs/adr/0027).
  if exploring &&
    !tx
    .query("SELECT 1 FROM attempts WHERE turn=? AND questions IS NULL", [
      Int(self.number),
    ])
    .is_empty() {
    intake(tx, b, self.number, json, explores=true) |> ignore
  }
  let awaits = match awaited {
    Ok(Some(a)) if waiting => Some(a)
    // An exploring mandate's check keeps its await until a turn woken for
    // it names its wait again.
    _ if plan.explore && !renewed(plan.due_reason) => plan.await_named
    _ => None
  }
  // An installation that came while this turn awaited its answer: its wake
  // is kept, due once the origin is free (now, or at the agent's
  // not-before), and the agent need not name its wait again. A report that
  // finished, or that awaits something else, ends it.
  let came = if review ||
    finished ||
    told is Some(_) ||
    renewed(plan.due_reason) {
    None
  } else {
    tx
    .query(
      "SELECT why,wake_kind,wake_ref FROM enrollment WHERE id=? AND awaits IS NULL AND phase='unblock' AND why IS NOT NULL",
      [Text(b.id)],
    )
    .get(0)
    .filter(r => {
      installed_from_row(r) is Some(a) && awaits.map_or(true, x => x == a)
    })
    .map(r => r.text(0))
  }
  let (phase, due, why, awaits) = decide_turn(
    at~,
    review~,
    exploring~,
    repair~,
    stalls~,
    fruitless~,
    waiting~,
    finished~,
    stalled~,
    has_evidence=!current.evidence.is_empty(),
    timer~,
    not_before~,
    awaited=awaited.unwrap_or(None),
    awaits~,
    came~,
  )
  tx.execute(
    "UPDATE enrollment SET revision=?,phase=?,stalls=?,due=?,hold=?,why=?,wake_kind=NULL,wake_ref=NULL,awaited=CASE WHEN ? AND awaits IS ? THEN awaited END,acknowledged=COALESCE(?,CASE WHEN awaits=? THEN acknowledged END),awaits=? WHERE id=?",
    [
      Int(current.revision),
      Text(phase),
      Int(stalls),
      due.map_or(Null, t => Int64(t)),
      Int(if not_before { 1 } else { 0 }),
      Text(why),
      // An exploring mandate's kept await keeps what was last seen of it,
      // and a kept installation wake what came.
      Int(if plan.explore || came is Some(_) { 1 } else { 0 }),
      awaits.map_or(Null, a => Text(a)),
      // An await kept keeps what was acknowledged of it.
      match told {
        Some((named, seen)) if awaits == Some(named) => Text(seen)
        _ => Null
      },
      awaits.map_or(Null, a => Text(a)),
      awaits.map_or(Null, a => Text(a)),
      Text(b.id),
    ],
  )
  heed(tx, b.id, current.next)
  // A finish refused beside a report that was kept: the origin is
  // told why once, and may finish properly at once.
  // When only the status stood in its way, at once; when evidence is
  // missing, on the next wake, which that evidence needs anyway.
  if finish_refused is Some(why) && plan.phase != "correct" {
    self.correct(
      tx,
      json,
      "finish was refused: \{why}. The report itself was kept. Finish only with status ready once every criterion has a successful check",
      now=!(current.show() is { "missing": [_, ..], .. }),
    )
  }
  // The review's answer goes to the origin once, on its next turn.
  if review {
    let answer : Map[String, Json] = { "turn": ToJson::to_json(self.number) }
    for k in [..review_fields, "observation", "acted", "fact", "next"] {
      if field(json, k) != "" {
        answer[k] = Json::string(field(json, k))
      }
    }
    tx.execute("UPDATE enrollment SET pending=? WHERE id=?", [
      Text(
        Json::object({ "independent_review": Json::object(answer) }).stringify(),
      ),
      Text(b.id),
    ])
  }
  // What a turn woken by new evidence moved, for the stall a mandate's
  // own turns show (docs/adr/0026).
  if exploring {
    turn_sampled(
      tx,
      b.id,
      stall_source(plan.due_reason, told.map(t => t.0)),
      finished || !stalled || (settled_named && !said_stalled),
    )
  }
  let result = self.end(
    tx,
    if review {
      "reviewed"
    } else if finished {
      "verified"
    } else if stalled {
      "unchanged"
    } else if waiting {
      "waiting"
    } else {
      "progress"
    },
    reply~,
  )
  // Free once more, the mandate is given its next question, if any: by
  // the one selection path every source takes (docs/adr/0027).
  if exploring && !finished {
    offer(tx, b.id)
  }
  result
}

///|
/// Pure next-enrollment transition computed from validated turn facts
/// (phase, due time, reason, and awaited target, including `came` preemption).
fn decide_turn(
  at~ : Int64,
  review~ : Bool,
  exploring~ : Bool,
  repair~ : String?,
  stalls~ : Int32,
  fruitless~ : Bool,
  waiting~ : Bool,
  finished~ : Bool,
  stalled~ : Bool,
  has_evidence~ : Bool,
  timer~ : Int64?,
  not_before~ : Bool,
  awaited~ : String?,
  awaits~ : String?,
  came~ : String?,
) -> (String, Int64?, String, String?) {
  let untimed = waiting && timer is None
  let phase = if review {
    "experiment"
  } else if repair is Some(_) ||
    (!exploring && stalls >= 2 && !fruitless && !untimed) {
    "review"
  } else if timer is Some(_) {
    "unblock"
  } else if waiting || finished {
    "explore"
  } else if has_evidence {
    "verify"
  } else {
    "act"
  }
  let (due, why) = if review {
    (Some(at), "the experiment the review designed")
  } else if repair is Some(problem) {
    // The review waits for the agent's own timer, a not-before or a
    // fallback check alike (docs/adr/0020).
    (
      Some(at + timer.unwrap_or(0L)),
      repair_review +
      problem +
      (match timer {
        None => ""
        Some(_) if not_before => ", at the agent's not-before"
        Some(_) => ", at the agent's fallback check; new evidence comes first"
      }),
    )
  } else if fruitless && timer is None && !exploring {
    (None, "a review and its experiment changed nothing")
  } else if timer is Some(delay) {
    let floor = if phase == "review" { backoff(stalls) } else { 0L }
    (
      Some(at + delay.max(floor)),
      if not_before {
        not_before_why
      } else {
        fallback_check_why
      },
    )
  } else if untimed {
    (
      None,
      match awaited {
        Some(a) => waiting_await_prefix + a
        None => waiting_outside
      },
    )
  } else if finished || stalled {
    (Some(at + backoff(stalls)), "backoff after an unchanged result")
  } else {
    (Some(at), ready_work_why)
  }
  match came {
    Some(wake) =>
      (
        "unblock",
        Some(if not_before { due.unwrap_or(at) } else { at }),
        wake,
        None,
      )
    None => (phase, due, why, awaits)
  }
}

///|
/// Whether the last review of mandate `id` ran its experiment itself: the
/// origin then goes on from what it showed, and owes no observation.
fn reviewer_ran(tx : @db.Tx, id : String) -> Bool raise {
  tx
  .query(
    "SELECT detail FROM attempts WHERE id=? AND outcome='reviewed' ORDER BY turn DESC LIMIT 1",
    [Text(id)],
  )
  .get(0)
  .map_or(false, r => field(parse_json(r.text(0)), "observation") != "")
}

///|
/// Why an experiment's report without what it observed is refused.
let no_observation : String = "an experiment's report needs a nonblank observation"

///|
/// Why `answer` refused a write, or None when it took it.
fn refusal(answer : @core.Answer) -> String? {
  match answer {
    Handoff(..) => None
    Refused(error~, ..) => Some(error)
    _ => Some("refused")
  }
}

///|
/// Tell the origin, once on its next turn, why its report was
/// refused and what it sent; with `now`, that turn is due immediately.
fn[Job] PlannedTurn::correct(
  self : PlannedTurn[Job],
  tx : @db.Tx,
  json : Json,
  why : String,
  now~ : Bool = true,
) -> Unit raise {
  if now {
    tx.execute(
      "UPDATE enrollment SET phase='correct',due=?,hold=0,why=? WHERE id=?",
      [Int64(@jobs.clock(tx)), Text(correction_why), Text(self.plan.brief.id)],
    )
  }
  tx.execute("UPDATE enrollment SET pending=? WHERE id=?", [
    Text(
      Json::object({
        "correction": Json::string(
          "Your last report was refused: \{why}. Send it again corrected, as the same flat JSON. Never invent a value you did not observe or measure.",
        ),
        "why": Json::string(why),
        "refused": json,
      }).stringify(),
    ),
    Text(self.plan.brief.id),
  ])
}

///|
/// A refused report: nothing of it is kept. The origin gets one
/// precise correction (`Turn::correct`); a refused correction, or a
/// refused review, which has no session to correct in, waits visibly
/// until new evidence or an owner update.
fn[Job] PlannedTurn::refuse(
  self : PlannedTurn[Job],
  tx : @db.Tx,
  json : Json,
  why : String,
  reply : Reply,
) -> Json raise {
  let b = self.plan.brief
  tx.execute("UPDATE enrollment SET revision=?,stalls=stalls+1 WHERE id=?", [
    Int(b.revision),
    Text(b.id),
  ])
  let review = self.plan.phase == "review"
  if review || self.plan.phase == "correct" {
    tx.execute(
      "UPDATE enrollment SET phase=?,due=NULL,hold=0,why=?,pending=NULL WHERE id=?",
      [
        Text(if review { "review" } else { "correct" }),
        Text(
          (if review {
            "the review was refused: "
          } else {
            "its corrected report was refused too: "
          }) +
          why,
        ),
        Text(b.id),
      ],
    )
  } else {
    self.correct(tx, json, why)
  }
  let result = self.end(tx, "rejected", reply~)
  if result is Object(fields) {
    fields["refused"] = Json::string(why)
  }
  result
}

///|
/// Whether origin `o` shows its conversation now, as `state` says and as a
/// turn sent there or a review answered to it needs: None when it does. A
/// confirmed closure stops the mandate (`close_origin`); a block that does
/// not show that very conversation now (a shell, another program, another
/// thread of the engine), or a server that cannot be verified defers the
/// turn a minute, nothing sent or started. Answers the turn's end otherwise.
fn Turn::reach(self : Turn, o : Origin, state : Liveness) -> Json? raise {
  let store = self.job.store
  match state {
    Live => None
    Closed =>
      Some(
        store.write(dry_run=false, tx => {
          close_origin(tx, o.serial) |> ignore
          self.end(tx, "superseded")
        }).0,
      )
    Unknown(why) =>
      Some(
        store.write(dry_run=false, tx => {
          self.postpone(
            tx,
            60000L,
            "delivery to its origin deferred, nothing sent: \{why}",
          )
          let result = self.end(tx, "deferred")
          if result is Object(fields) {
            fields["deferred"] = Json::string(why)
          }
          result
        }).0,
      )
  }
}

///|
/// Hold this turn's mandate `wait` ms, saying `why`, at its revision: the
/// deferral holds, an owner update ends it. A pending linked wake keeps its
/// evidence and waits out the same delay: else it is due again at once,
/// and the same evidence spins deferral on deferral (docs/adr/0014).
fn Turn::postpone(
  self : Turn,
  tx : @db.Tx,
  wait : Int64,
  why : String,
) -> Unit raise {
  let id = self.plan.brief.id
  let due_reason = self.plan.due_reason
  tx.execute("UPDATE enrollment SET revision=?,due=?,why=? WHERE id=?", [
    Int(self.plan.brief.revision),
    Int64(@jobs.clock(tx) + wait),
    // A question keeps its own reason, else the next try asks nothing.
    Text(if speculative(due_reason) { due_reason } else { why }),
    Text(id),
  ])
  tx.execute(
    "UPDATE following SET wake=MAX(wake,?) WHERE id=? AND wake IS NOT NULL",
    [Int64(@jobs.clock(tx) + wait), Text(id)],
  )
  put_off_gathered(tx, id, wait)
  put_off_turnings(tx, id, wait)
}

///|
/// How long a lead waits for a busy block before it looks again.
const BUSY_WAIT_MS : Int64 = 300000L

///|
/// Deliver this turn to origin `o`, the conversation that created the
/// mandate or was bound to it (docs/adr/0013), once, by the one Rex
/// delivery every engine shares (docs/adr/0018): typed into its block,
/// never sent again. It is held, `delivered`, until that conversation
/// answers it (`runner answer`), the owner resolves it, or the origin ends.
/// A block that does not show that very conversation now (a shell, another
/// program, another conversation of the engine), or a server that cannot
/// be verified, defers it, sending nothing; a confirmed closure stops the
/// mandate instead.
async fn Turn::deliver(
  self : Turn,
  o : Origin,
  db : String,
  meter? : Meter,
) -> Json {
  let id = self.plan.brief.id
  let store = self.job.store
  // A lead is speculative: it never interrupts a block busy with other
  // work, and waits for it, its wake kept (docs/adr/0020).
  let (state, busy) = if speculative(self.plan.due_reason) {
    sight(store, o, meter?)
  } else {
    (showing(o, meter?), false)
  }
  if self.reach(o, state) is Some(result) {
    return result
  }
  if busy {
    return store.write(dry_run=false, tx => {
        self.postpone(tx, BUSY_WAIT_MS, self.plan.due_reason)
        let result = self.end(tx, "deferred")
        if result is Object(fields) {
          fields["deferred"] = Json::string("its block is busy")
        }
        result
      }).0
  }
  identify(store, id)
  let secret = token()
  let binary = invoked(@env.args()[0])
  // What the conversation is shown: the same command, as short as it runs.
  let short = spelled(
    binary,
    which(@core.binary),
    absolute(db),
    @env.get_env_vars(),
  )
  let prepared = store.write(dry_run=false, tx => {
      // From here on, the turn as it is told (docs/adr/0064).
      let plan = match refreshed(tx, self.plan) {
        Ok(plan) => plan
        Err(source) => {
          // Its wake stays as it was: the plan withholds it until then.
          let result = self.end(tx, "deferred")
          if result is Object(fields) {
            fields["deferred"] = Json::string(unread_why(source))
          }
          return Err(result)
        }
      }
      let self : Turn = { ..self, plan, }
      // Named whole: the conversation runs it in a directory of its own.
      let command = "\{binary} --db \{quoted(absolute(db))} runner"
      let tracker = context(
        tx,
        id,
        "After this report is applied, the director can read its proposals with \{command} turn \{id} --turn \{self.number} --plan",
      )
      let first = o.turns == 0
      let (details, fresh) = match
        prepare_turn(tx, self, o, tracker~, first~, review=false) {
        Ok(prepared) => prepared
        Err(ended) => return Err(ended)
      }
      details["turn"] = ToJson::to_json(self.number)
      details["rules"] = keep_rules(
        tx,
        working_instructions +
        "\n" +
        report_format +
        "\n" +
        tracker_instructions +
        (if self.plan.explore { "\n" + exploration_instructions } else { "" }) +
        (if self.plan.explore && proactive(tx, id) {
          "\n" + architecture_instructions
        } else {
          ""
        }),
      )
      details["answer"] = Json::string(
        "When the step is done, send the report once, as one flat JSON object, by running: \{command} answer \{id} --turn \{self.number} --report '<the JSON object>'. Its answer says it was received. Then tell the person, in their language and a sentence or two, what you actually found or did, what it changes for the work and the next step; or, when they must decide, the choice and its real tradeoff. Say what was verified and what risk remains. Do not restate the update or the report: no JSON, no field names, no greeting or sign-off." +
        (if self.plan.explore { " " + follow_up } else { "" }) +
        (if startup_of(tx, id) is Some(Lacking(..)) {
          " " + startup_answer
        } else {
          ""
        }),
      )
      // Why this question and not another (docs/adr/0056).
      if speculative(self.plan.due_reason) &&
        chosen_json(tx, id) is Some({ "reason": reason, .. } as chosen) {
        details["chosen_because"] = reason
        // As chosen, with the question it goes with (docs/adr/0065).
        if chosen is { "said": { "left_out": landed, .. }, .. } {
          details["changes_left_out"] = {
            "landed": landed,
            "note": Json::string(changes_left_out_note),
          }
        }
      }
      // The questions that go with this turn, as they stand now
      // (docs/adr/0057).
      let together = self.together(tx, pending=details.contains("pending"))
      if self.plan.explore {
        show_unanswered(tx, id, details)
      }
      let asked = lead_of(self.plan.due_reason).bind(q => {
        open_questions(tx, id).iter().find_first(c => c.question == q)
      })
      if together is Some(t) {
        details["together"] = t.show(tx)
      } else if asked is Some(c) {
        details["question"] = kept_questions(tx, [c.serial])[0]
      }
      if improves_itself(tx, id) {
        details["harms"] = harms_told(tx)
      }
      // One question beside the news, never two.
      let moved = match self.ask_moved(tx, details, together) {
        None if together is None => self.ask_hindered(tx, details)
        said => said
      }
      let story = self.load_story(
        tx,
        together~,
        queued?=asked,
        moved?,
        details~,
        fresh~,
        origin=o,
        retold=!first && o.rules == 0,
        locator="\{short} turn \{id} --turn \{self.number}",
        read="\{short} requests \{id}",
      )
      // Proved, and no command was there to take it: told with this turn.
      let confirmed = take_told(tx, id, waited=true)
      // What its report acknowledges (docs/adr/0061).
      for told in story.news {
        if told is Installed(seen) {
          details["installed"] = {
            "await": Json::string(story.awaited),
            "seen": Json::string(seen),
          }
        }
      }
      let message = render_message(story, confirmed?)
      tx.execute("UPDATE attempts SET context=? WHERE turn=?", [
        Text(Json::object(details).stringify()),
        Int(self.number),
      ])
      tx.execute(
        "UPDATE attempts SET outcome='external',origin=?,token=?,wake=?,prompt_bytes=? WHERE turn=?",
        [
          Int(o.serial),
          Text(secret),
          Text(self.plan.due_reason),
          Int(@utf8.encode(message).length()),
          Int(self.number),
        ],
      )
      Ok((self, message, confirmed))
    }).0
  guard prepared is Ok((self, message, confirmed)) else {
    return prepared.unwrap_err()
  }
  let sent = type_in(o, message)
  // Refused: nothing typed. A block gone is closure, as a watch finds it;
  // else a failure that may pass, tried again a few times.
  let closed = sent is Refused(_) && liveness(o) is Closed
  store.write(dry_run=false, tx => {
    match sent {
      Typed => {
        // Told the rules that hold now, in this message or before it.
        tx.execute("UPDATE origins SET turns=turns+1,rules=1 WHERE serial=?", [
          Int(o.serial),
        ])
        // Paused, steered, stopped or disabled while it was being typed,
        // or its runner's lease lost: its answer is refused, nothing of it
        // kept.
        guard self.valid(tx) else { return self.end(tx, "superseded") }
        told(tx, id, self.plan.due_reason, self.number)
        // Typed is not received: the turn stays held until its answer.
        tx.execute(
          "UPDATE attempts SET outcome='delivered' WHERE turn=? AND outcome='external'",
          [Int(self.number)],
        )
        let result : Json = {
          "runner": "delivered",
          "turn": ToJson::to_json(self.number),
          "id": Json::string(id),
          "origin": ToJson::to_json(o.serial),
          "transport": "typed",
        }
        tx.change(kind="attempt", id~, from=None, to=Some(result))
        result
      }
      Refused(said) => {
        refund_turn(tx, id)
        if confirmed is Some(_) {
          tx.execute("UPDATE startups SET told=NULL WHERE id=?", [Text(id)])
        }
        if closed {
          close_origin(tx, o.serial) |> ignore
          return self.end(tx, "superseded")
        }
        let why = first_line(said)
        // The refusals in a row to this origin, this one among them.
        let tries = tx
          .query(
            "SELECT COUNT(*) FROM attempts WHERE id=? AND origin=? AND outcome='undelivered' AND turn>COALESCE((SELECT MAX(turn) FROM attempts WHERE id=? AND origin=? AND outcome<>'undelivered' AND turn<>?),0)",
            [Text(id), Int(o.serial), Text(id), Int(o.serial), Int(self.number)],
          )
          .get(0)
          .map_or(0, r => r.int(0)) +
          1
        if tries < DELIVERY_TRIES {
          // The update is kept: the same wake is due again after a while.
          let wait = 60000L << (tries - 1)
          self.postpone(
            tx,
            wait,
            "delivery to its origin refused, nothing typed (\{why}); tried again in \{wait / 60000L} min, \{DELIVERY_TRIES - tries} more time(s)",
          )
        } else {
          tx.execute(
            "UPDATE enrollment SET revision=?,due=NULL,hold=0,why=? WHERE id=?",
            [
              Int(self.plan.brief.revision),
              Text(
                "its origin refused the delivery \{tries} times in a row (\{why}): nothing runs until a signal, an owner update or a bind again from its conversation (runner bind \{id} there)",
              ),
              Text(id),
            ],
          )
          put_off_gathered(tx, id, GATHER_MS)
          put_off_turnings(tx, id, GATHER_MS)
        }
        let result = self.end(tx, "undelivered")
        if result is Object(fields) {
          fields["refused"] = Json::string(why)
        }
        result
      }
      // No answer: it may have been typed. Held, never sent again.
      Unknown => {
        told(tx, id, self.plan.due_reason, self.number, arrived=false)
        self.end(tx, "uncertain")
      }
    }
  }).0
}

///|
/// How many refusals in a row a pending update survives, each tried again
/// after twice the wait before (1, 2, 4 minutes), before it waits for a
/// signal.
const DELIVERY_TRIES : Int32 = 3

///|
/// The runner's own program, from `exe`, how it was invoked: a path, made
/// absolute; a bare name, found on the PATH, by its name.
fn invoked(exe : String) -> String {
  if exe.contains("/") {
    absolute(exe)
  } else {
    @core.binary
  }
}

///|
/// `path` from the runner's directory, when it is relative.
fn absolute(path : String) -> String {
  match @env.current_dir() {
    Some(dir) if !path.has_prefix("/") =>
      dir +
      "/" +
      (if path.has_prefix("./") { path[2:].to_owned() } else { path })
    _ => path
  }
}

///|
/// The runner's command for the store `db`, as an origin conversation is
/// shown it: the program by its name when `found` on the PATH is it, no
/// `--db` for the default store, and a path under the home from `~`, so
/// the message names no home directory (docs/adr/0016).
fn spelled(
  binary : String,
  found : String?,
  db : String,
  env : Map[String, String],
) -> String {
  let home = env.get("HOME").unwrap_or("")
  let shell = (path : String) => {
    let (lead, rest) = match path.strip_prefix(home + "/") {
      Some(rest) if home != "" => ("~/", rest.to_owned())
      _ => ("", path)
    }
    let safe = rest
      .iter()
      .all(c => {
        c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '.' | '_' | '-' | '/')
      })
    lead + (if safe { rest } else { quoted(rest) })
  }
  let program = if found == Some(binary) { @core.binary } else { shell(binary) }
  // The default as the conversation, without the runner's environment,
  // finds it.
  let plain = env.iter().filter(kv => kv.0 != "MOONTRACTOR_DB")
    |> Map::from_iter
  if db == @db.path("", name=@core.binary, env=plain) {
    "\{program} runner"
  } else {
    "\{program} --db \{shell(db)} runner"
  }
}

///|
/// `s` quoted for a POSIX shell.
fn quoted(s : String) -> String {
  "'" + s.replace_all(old="'", new="'\\''") + "'"
}

///|
/// An answer still applies while its brief is current and active.
fn Plan::takes_answer(self : Plan, revision : Int32) -> Bool {
  self.brief.revision == revision &&
  self.brief.status is ("ready" | "waiting" | "blocked")
}

///|
/// The runner applies an answer on a later pass. Read the plan it would
/// leave now, including any question selected when the turn ends. Roll
/// back only the preview, keeping the answer and its questions as received.
fn preview_wait(
  tx : @db.Tx,
  plan : Plan,
  number : Int32,
  report : Json,
  held~ : Bool,
) -> Json raise {
  tx.execute("SAVEPOINT preview_wait", [])
  if held {
    tx.execute("UPDATE attempts SET outcome='answered' WHERE turn=?", [
      Int(number),
    ])
  }
  let turn : PlannedTurn[Unit] = { plan, number, job: (), }
  let result = turn.apply(tx, { report, usage: Json::null(), })
  let wake = plan_for(tx, plan.brief.id).unwrap().wake(preview=true)
  tx.execute("ROLLBACK TO preview_wait", [])
  tx.execute("RELEASE preview_wait", [])
  if result is { "refused": reason, .. } && wake is Object(fields) {
    fields["refused"] = reason
  }
  wake
}

///|
/// Apply each answer an origin sent back (`runner answer`), as a turn's
/// reply: under the runner's lease, the mandate's revision and its origin
/// bound still the same. One that no longer holds is superseded, and nothing of it kept.
/// Answers the result of the first applied, if any.
fn receive_answers(job : @jobs.Job) -> Json? raise {
  let answered = job.store.read(tx => {
    tx
    .query(
      "SELECT turn,id,phase,revision,answer,origin,COALESCE(wake,'') FROM attempts a WHERE outcome='answered' ORDER BY turn",
      [],
    )
    .map(r => {
      (r.int(0), r.text(1), r.text(2), r.int(3), r.text(4), r.int(5), r.text(6))
    })
  })
  let mut first = None
  for row in answered {
    let (number, id, phase, revision, text, serial, wake) = row
    let report = parse_report(text)
    let result = job.store.write(dry_run=false, tx => {
        // Disabled since: no plan to judge it by, nothing of it kept.
        guard plan_for(tx, id, with_problems=true) is Some(p) else {
          tx.execute(
            "UPDATE attempts SET outcome='superseded',ended=? WHERE turn=? AND outcome='answered'",
            [Int64(@jobs.clock(tx)), Int(number)],
          )
          let superseded : Json = {
            "runner": "superseded",
            "turn": ToJson::to_json(number),
          }
          return superseded
        }
        // Judged by why it was due, as it was delivered.
        let turn : Turn = {
          plan: { ..p, phase, due_reason: wake, },
          number,
          job,
        }
        guard @jobs.owns(tx, job.id, @jobs.pid()) &&
          p.takes_answer(revision) &&
          bound(tx, id) is Some(o) &&
          o.serial == serial else {
          return turn.end(tx, "superseded")
        }
        let result = turn.apply(tx, { report, usage: Json::null(), })
        if field(result, "runner")
          is ("progress" | "waiting" | "unchanged" | "verified") {
          startup_applied(tx, id, number)
        }
        propose(tx, turn, report, result)
      }).0
    if first is None {
      first = Some(result)
    }
  }
  first
}

///|
/// Keeps `text`, the rules a turn is given, once however many turns are
/// given it (docs/adr/0066), and answers its number, which stands for it in
/// the turn's kept details.
fn keep_rules(tx : @db.Tx, text : String) -> Json raise {
  tx.execute("INSERT OR IGNORE INTO turn_rules(text) VALUES(?)", [Text(text)])
  let row = tx.query("SELECT serial FROM turn_rules WHERE text=?", [Text(text)])[0]
  ToJson::to_json(row.int(0))
}

///|
/// `runner turn ID --turn N`: the details of a turn delivered to an
/// origin, as it was delivered: why it was due, the brief, new evidence,
/// anything it is told once, the rules, the checkouts and how to
/// report. Read only the stored context, including on old --issues calls.
fn details(store : @db.Store, id : String, turn : Int32) -> @core.Answer raise {
  let found = store.read(tx => {
    tx
    .query(
      "SELECT a.outcome,a.context,(SELECT text FROM turn_rules WHERE serial=json_extract(a.context,'$.rules')) FROM attempts a WHERE turn=? AND id=? AND context IS NOT NULL",
      [Int(turn), Text(id)],
    )
    .get(0)
    .map(r => (r.text(0), r.text(1), opt_text(r, 2)))
  })
  guard found is Some((outcome, context, rules)) else {
    return @core.Answer::usage(
      "turn \{turn} of `\{id}` was never delivered to an origin",
    )
  }
  guard @json.parse(context) is Object(fields) else {
    return @core.Answer::usage("turn \{turn} of `\{id}` kept no details")
  }
  // A turn from before the step holds the text itself, and has no number.
  if rules is Some(text) {
    fields["rules"] = Json::string(text)
  }
  fields["runner"] = Json::string("turn")
  fields["outcome"] = Json::string(outcome)
  handoff(Json::object(fields))
}
