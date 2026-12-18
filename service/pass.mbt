///|
let report_fields : Array[String] = [
  "fact", "next", "status", "check", "reference", "validation", "failed", "hypothesis",
  "before", "after", "quality", "resources", "unknowns",
]

///|
fn Turn::end(
  self : Turn,
  tx : @db.Tx,
  outcome : String,
  reply? : Reply,
) -> Json raise {
  tx.execute(
    "UPDATE attempts SET outcome=?, ended=?, usage=?, detail=? WHERE turn=? AND outcome IN ('checking','external')",
    [
      Text(outcome),
      if outcome == "uncertain" {
        Null
      } else {
        Int64(@jobs.clock(tx))
      },
      if reply is Some(r) {
        Text(r.usage.stringify())
      } else {
        Null
      },
      if reply is Some(r) {
        Text(r.report.stringify())
      } else {
        Null
      },
      Int(self.number),
    ],
  )
  if tx.query("SELECT changes()", [])[0].int(0) == 0 {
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
async fn pass(job : @jobs.Job) -> @core.Answer {
  settle(job)
  guard claim(job) is Some(turn) else { return handoff({ "runner": "idle" }) }
  let probe = capacity(turn.plan.stop_percent, refresh=true)
  // A granted turn reads its checkout's issues before the call; the grant is
  // checked again as the prompt is made and as a write is kept.
  let fetched = match job.store.read(tx => granted(tx, turn.plan.brief.id)) {
    Some(g) if probe is Available(_, _, _) =>
      Some((g.serial, issues(g.checkout)))
    _ => None
  }
  let prepared = job.store.write(dry_run=false, tx => {
      guard turn.valid(tx) else {
        return Err(handoff(turn.end(tx, "superseded")))
      }
      match probe {
        Wait(reason) => {
          tx.execute("INSERT OR REPLACE INTO capacity VALUES(?,?,?)", [
            Int(turn.plan.stop_percent),
            Int64(@jobs.clock(tx) + 300000L),
            Text(reason),
          ])
          Err(handoff(turn.end(tx, "deferred")))
        }
        Available(engine, account, model) => {
          tx.execute("DELETE FROM capacity WHERE slot=?", [
            Int(turn.plan.stop_percent),
          ])
          // An unlimited mandate's NULL count stays NULL: no countdown.
          tx.execute(
            "UPDATE enrollment SET budget=budget-1,last_turn=? WHERE id=?",
            [Int(turn.number), Text(turn.plan.brief.id)],
          )
          tx.execute(
            "UPDATE attempts SET outcome='external', retry=? WHERE turn=?",
            [Int(if turn.plan.stalls > 0 { 1 } else { 0 }), Int(turn.number)],
          )
          // The grant the turn is shown, by its serial: a reply is judged
          // under it alone.
          let (shown, tracker) = match
            (granted(tx, turn.plan.brief.id), fetched) {
            (Some(g), Some((serial, rows))) if g.serial == serial =>
              (
                Some((serial, rows)),
                Some(context(tx, turn.plan.brief.id, g, rows)),
              )
            _ => (None, None)
          }
          Ok((engine, account, model, shown, turn.prompt(tx, tracker~)))
        }
      }
    }).0
  guard prepared is Ok((engine, account, model, shown, prompt)) else {
    return prepared.unwrap_err()
  }
  let reply = Some(turn.ask(engine, account, model, prompt)) catch { _ => None }
  let (result, key) = job.store.write(dry_run=false, tx => {
      guard reply is Some(reply) else {
        return (turn.end(tx, "uncertain"), None)
      }
      guard turn.valid(tx) else { return (turn.end(tx, "superseded"), None) }
      let result = turn.apply(tx, reply)
      (result, propose(tx, turn, reply.report, shown, field(result, "runner")))
    }).0
  if key is Some(key) {
    send(job, key)
    if result is Object(fields) {
      fields["tracker"] = job.store.read(tx => receipt(tx, key))
    }
  }
  handoff(result)
}

///|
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
fn Turn::report(self : Turn, json : Json, key : String) -> @core.MandateVerb? {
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
fn Turn::apply(self : Turn, tx : @db.Tx, reply : Reply) -> Json raise {
  let plan = self.plan
  let b = plan.brief
  let json = reply.report
  let at = @jobs.clock(tx)
  let key = "runner-\{self.number}"
  let review = plan.phase == "review"
  let previous = tx
    .query(
      "SELECT detail FROM attempts WHERE id=? AND detail IS NOT NULL AND outcome NOT IN ('reviewed','rejected') ORDER BY turn DESC LIMIT 1",
      [Text(b.id)],
    )
    .get(0)
    .map(r => @json.parse(r.text(0)))
  let same = previous is Some(old) && field(old, "fact") == field(json, "fact")
  let failed = field(json, "failed") != ""
  let invalid = if review {
    ["review", "hypothesis", "experiment", "falsifier"]
    .iter()
    .any(k => field(json, k) == "") ||
    field(json, "status") != "ready" ||
    (
      previous is Some(old) &&
      field(old, "hypothesis") == field(json, "hypothesis")
    ) ||
    json is { "check": Number(_, ..), .. } ||
    json is { "finish": true, .. }
  } else {
    plan.phase == "experiment" && field(json, "observation") == ""
  }
  guard !invalid &&
    self.report(json, key) is Some(verb) &&
    append(tx, verb, b.id, key, agent_failed=failed) is Handoff(..) else {
    tx.execute(
      "UPDATE enrollment SET revision=?,phase='review',due=NULL,stalls=stalls+1 WHERE id=?",
      [Int(b.revision), Text(b.id)],
    )
    return self.end(tx, "rejected", reply~)
  }
  let finished = !failed &&
    json is { "finish": true, .. } &&
    append(
      tx,
      Finish(
        id=b.id,
        key=key + "-finish",
        revision=b.revision + 1,
        dry_run=false,
      ),
      b.id,
      key + "-finish",
    )
    is Handoff(..)
  let current = latest(tx, b.id, now(tx)).unwrap()
  let stalled = same ||
    json is { "unchanged": true, .. } ||
    failed ||
    (
      !finished &&
      current.evidence.length() == b.evidence.length() &&
      b.next == current.next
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
  let untimed = waiting && timer is None
  let phase = if review {
    "experiment"
  } else if stalls >= 2 && !fruitless && !untimed {
    "review"
  } else if timer is Some(_) {
    "unblock"
  } else if waiting || finished {
    "explore"
  } else if !current.evidence.is_empty() {
    "verify"
  } else {
    "act"
  }
  let (due, why) = if review {
    (Some(at), "the experiment the review designed")
  } else if fruitless && timer is None {
    (None, "a review and its experiment changed nothing")
  } else if timer is Some(delay) {
    let floor = if phase == "review" { backoff(stalls) } else { 0L }
    (
      Some(at + delay.max(floor)),
      if not_before {
        "the agent's not-before"
      } else {
        "the agent's fallback check; new evidence comes first"
      },
    )
  } else if untimed {
    (None, "the agent waits for outside evidence")
  } else if finished || stalled {
    (Some(at + backoff(stalls)), "backoff after an unchanged result")
  } else {
    (Some(at), "ready work")
  }
  tx.execute(
    "UPDATE enrollment SET revision=?,phase=?,stalls=?,due=?,hold=?,why=? WHERE id=?",
    [
      Int(current.revision),
      Text(phase),
      Int(stalls),
      match due {
        Some(t) => Int64(t)
        None => Null
      },
      Int(if not_before { 1 } else { 0 }),
      Text(why),
      Text(b.id),
    ],
  )
  self.end(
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
}
