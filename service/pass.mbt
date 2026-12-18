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
    "UPDATE attempts SET outcome=?, ended=?, usage=?, detail=? WHERE turn=? AND outcome IN ('checking','external','answered')",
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
async fn pass(job : @jobs.Job, db : String) -> @core.Answer {
  settle(job)
  if receive_answers(job) is Some(result) {
    return handoff(result)
  }
  guard claim(job) is Some(turn) else { return handoff({ "runner": "idle" }) }
  // A bound origin gets the turn: the runner starts no engine of its own.
  if turn.plan.phase != "review" &&
    job.store.read(tx => bound(tx, turn.plan.brief.id)) is Some(o) {
    return handoff(turn.deliver(o, db))
  }
  let probe = capacity(turn.plan.stop_percent, refresh=true)
  // A granted turn reads its checkout's issues before the call; the grant is
  // checked again as the prompt is made and as a write is kept.
  let fetched = match job.store.read(tx => granted(tx, turn.plan.brief.id)) {
    Some(g) if probe is Available(_, _, _) && turn.plan.phase != "review" =>
      Some((g.serial, issues(g.checkout)))
    _ => None
  }
  // The directory a new main session begins in, and resumes in after.
  let dir = @env.current_dir().unwrap_or(".")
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
          // An independent review speaks outside the main session, with no
          // tracker and no session of its own.
          let conversation = if turn.plan.phase == "review" {
            Independent
          } else {
            converse(tx, turn.plan.brief.id, turn.number, engine, account, dir)
          }
          // The grant the turn is shown, by its serial: a reply is judged
          // under it alone.
          let (shown, tracker) = match
            (granted(tx, turn.plan.brief.id), fetched, conversation) {
            (_, _, Independent) => (None, None)
            (Some(g), Some((serial, rows)), _) if g.serial == serial =>
              (
                Some((serial, rows)),
                Some(context(tx, turn.plan.brief.id, g, rows)),
              )
            _ => (None, None)
          }
          let prompt = turn.prompt(tx, tracker~, conversation~)
          tx.execute(
            "UPDATE attempts SET session=?,wake=?,prompt_bytes=? WHERE turn=?",
            [
              match conversation.serial() {
                Some(n) => Int(n)
                None => Null
              },
              Text(turn.plan.due_reason),
              Int(@utf8.encode(prompt).length()),
              Int(turn.number),
            ],
          )
          Ok((engine, account, model, shown, conversation, prompt))
        }
      }
    }).0
  guard prepared is Ok((engine, account, model, shown, conversation, prompt)) else {
    return prepared.unwrap_err()
  }
  let asked = Some(turn.ask(engine, account, model, prompt, conversation)) catch {
    _ => None
  }
  let id = turn.plan.brief.id
  let (result, key) = job.store.write(dry_run=false, tx => {
      guard asked is Some(answer) else {
        // The session may hold a turn the store never saw: the next turn
        // starts a new one from the checkpoint, and this one stays held.
        if conversation.serial() is Some(_) {
          close_session(tx, id, "a reply was lost")
        }
        return (turn.end(tx, "uncertain"), None)
      }
      guard answer is Replied(reply) else {
        // No turn ran: the call is not charged, and the next pass starts a
        // new session from the checkpoint.
        close_session(tx, id, "its engine no longer holds it")
        tx.execute(
          "UPDATE enrollment SET budget=budget+1 WHERE id=? AND budget IS NOT NULL",
          [Text(id)],
        )
        return (turn.end(tx, "missing"), None)
      }
      conversation.took(tx, id, reply)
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
  // What ends the wait, named explicitly; refused when nothing could show
  // it (docs/adr/0014).
  let followed = !tx
    .query("SELECT 1 FROM following WHERE id=? AND source<>'local'", [
      Text(b.id),
    ])
    .is_empty()
  let awaited = if review { Ok(None) } else { awaited_of(json, followed) }
  let refused = if invalid {
    Some(
      if review {
        "a review needs nonblank review, hypothesis, experiment and falsifier, status ready, a hypothesis other than the last, and no check or finish"
      } else {
        "an experiment's report needs a nonblank observation"
      },
    )
  } else if awaited is Err(why) {
    Some(why)
  } else {
    match self.report(json, key) {
      None =>
        Some(
          "the report does not parse: fact, next and status are strings, check a whole number, validation exactly test, measurement or observation, before and after strings of seconds",
        )
      Some(verb) => refusal(append(tx, verb, b.id, key, agent_failed=failed))
    }
  }
  if refused is Some(why) {
    return self.refuse(tx, json, why, reply)
  }
  let finish_refused = if !failed && json is { "finish": true, .. } {
    refusal(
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
      ),
    )
  } else {
    None
  }
  let finished = !failed &&
    json is { "finish": true, .. } &&
    finish_refused is None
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
    (
      None,
      match awaited {
        Ok(Some(a)) => "the agent awaits \{a}"
        _ => "the agent waits for outside evidence"
      },
    )
  } else if finished || stalled {
    (Some(at + backoff(stalls)), "backoff after an unchanged result")
  } else {
    (Some(at), "ready work")
  }
  tx.execute(
    "UPDATE enrollment SET revision=?,phase=?,stalls=?,due=?,hold=?,why=?,awaits=?,awaited=NULL WHERE id=?",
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
      match awaited {
        Ok(Some(a)) if waiting => Text(a)
        _ => Null
      },
      Text(b.id),
    ],
  )
  // A finish refused beside a report that was kept: the main session is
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
  // The review's answer goes to the main session once, on its next turn.
  if review {
    let answer : Map[String, Json] = { "turn": ToJson::to_json(self.number) }
    for k in ["review", "hypothesis", "experiment", "falsifier", "fact"] {
      answer[k] = Json::string(field(json, k))
    }
    tx.execute("UPDATE enrollment SET pending=? WHERE id=?", [
      Text(
        Json::object({ "independent_review": Json::object(answer) }).stringify(),
      ),
      Text(b.id),
    ])
  }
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
/// Tell the main session, once on its next turn, why its report was
/// refused and what it sent; with `now`, that turn is due immediately.
fn Turn::correct(
  self : Turn,
  tx : @db.Tx,
  json : Json,
  why : String,
  now~ : Bool = true,
) -> Unit raise {
  if now {
    tx.execute(
      "UPDATE enrollment SET phase='correct',due=?,hold=0,why=? WHERE id=?",
      [
        Int64(@jobs.clock(tx)),
        Text("a correction of a refused report"),
        Text(self.plan.brief.id),
      ],
    )
  }
  tx.execute("UPDATE enrollment SET pending=? WHERE id=?", [
    Text(
      Json::object({
        "correction": Json::string(
          "Your last report was refused: \{why}. Send it again corrected, as the same flat JSON. Never invent a value you did not observe or measure.",
        ),
        "refused": json,
      }).stringify(),
    ),
    Text(self.plan.brief.id),
  ])
}

///|
/// A refused report: nothing of it is kept. A main session gets one
/// precise correction (`Turn::correct`); a refused correction, or a
/// refused review, which has no session to correct in, waits visibly
/// until new evidence or an owner update.
fn Turn::refuse(
  self : Turn,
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
/// Deliver this turn to origin `o`, the conversation that created the
/// mandate or was bound to it (docs/adr/0013), by its engine's own path to
/// that exact conversation, once: never typed into a terminal, never sent
/// again. It is held, `delivered`, until that conversation answers it
/// (`runner answer`), the owner resolves it, or the origin ends. A block
/// that does not show that very conversation now (a shell, another
/// program, another thread of the engine), or a server that cannot be
/// verified, defers it, sending nothing; a confirmed closure stops the
/// mandate instead.
async fn Turn::deliver(self : Turn, o : Origin, db : String) -> Json {
  let id = self.plan.brief.id
  let store = self.job.store
  match showing(o) {
    Closed =>
      return store.write(dry_run=false, tx => {
          close_origin(tx, o.serial) |> ignore
          self.end(tx, "superseded")
        }).0
    Live => ()
    Unknown(why) =>
      return store.write(dry_run=false, tx => {
          // At its revision: the deferral holds, an owner update ends it.
          tx.execute(
            "UPDATE enrollment SET revision=?,due=?,why=? WHERE id=?",
            [
              Int(self.plan.brief.revision),
              Int64(@jobs.clock(tx) + 60000L),
              Text("delivery to its origin deferred, nothing sent: \{why}"),
              Text(id),
            ],
          )
          // A pending linked wake keeps its evidence and waits out the
          // same delay: else it is due again at once, and the same
          // evidence spins deferral on deferral (docs/adr/0014).
          tx.execute(
            "UPDATE following SET wake=MAX(wake,?) WHERE id=? AND wake IS NOT NULL",
            [Int64(@jobs.clock(tx) + 60000L), Text(id)],
          )
          let result = self.end(tx, "deferred")
          if result is Object(fields) {
            fields["deferred"] = Json::string(why)
          }
          result
        }).0
  }
  let secret = token()
  let prepared = store.write(dry_run=false, tx => {
      guard self.valid(tx) &&
        bound(tx, id) is Some(now) &&
        now.serial == o.serial else {
        return Err(self.end(tx, "superseded"))
      }
      tx.execute(
        "UPDATE enrollment SET budget=budget-1,last_turn=? WHERE id=?",
        [Int(self.number), Text(id)],
      )
      // The grant the turn is shown, by its serial: its issues are read on
      // demand (`runner turn --issues`) and again, fresh, at the write.
      let grant = granted(tx, id)
      let shown = grant.map(g => g.serial)
      // Named whole: the conversation runs it in a directory of its own.
      let exe = @env.args()[0]
      let binary = if exe.contains("/") { absolute(exe) } else { @core.binary }
      let command = "\{binary} --db \{quoted(absolute(db))} runner"
      let tracker = match grant {
        Some(g) =>
          match context(tx, id, g, None) {
            Object(fields) => {
              fields.remove("issues")
              fields.remove("read")
              fields["issues"] = Json::string(
                "\{command} turn \{id} --turn \{self.number} --issues lists the checkout's last \{LISTED}, open and closed",
              )
              Some(Json::object(fields))
            }
            other => Some(other)
          }
        None => None
      }
      let change = self.change(tx)
      let first = o.turns == 0
      let (_, details) = self.framed(tx, tracker~, conversation=Origin(first))
      details["turn"] = ToJson::to_json(self.number)
      details["rules"] = Json::string(
        instructions +
        (if grant is Some(_) { "\n" + granted_instructions } else { "" }),
      )
      details["answer"] = Json::string(
        "When the step is done, send the report once, as one flat JSON object, by running: \{command} answer \{id} --turn \{self.number} --report '<the JSON object>'. Its answer says it was received. Then tell the person the outcome, or the decision you need, in a line or two: no JSON there.",
      )
      let message = self.message(
        tx,
        change~,
        grant=grant.map(g => (g.serial, g.checkout)),
        first~,
        details="\{command} turn \{id} --turn \{self.number}",
      )
      tx.execute("UPDATE attempts SET context=? WHERE turn=?", [
        Text(Json::object(details).stringify()),
        Int(self.number),
      ])
      tx.execute(
        "UPDATE attempts SET outcome='external',origin=?,token=?,shown=?,wake=?,prompt_bytes=? WHERE turn=?",
        [
          Int(o.serial),
          Text(secret),
          match shown {
            Some(n) => Int(n)
            None => Null
          },
          Text(self.plan.due_reason),
          Int(@utf8.encode(message).length()),
          Int(self.number),
        ],
      )
      Ok(message)
    }).0
  guard prepared is Ok(message) else { return prepared.unwrap_err() }
  let (code, out, said) = queue(o, message)
  store.write(dry_run=false, tx => {
    if code == 0 && out.contains("Queued message") {
      // Queued is not received: the turn stays held until its answer.
      tx.execute(
        "UPDATE attempts SET outcome='delivered' WHERE turn=? AND outcome='external'",
        [Int(self.number)],
      )
      tx.execute("UPDATE origins SET turns=turns+1 WHERE serial=?", [
        Int(o.serial),
      ])
      let result : Json = {
        "runner": "delivered",
        "turn": ToJson::to_json(self.number),
        "id": Json::string(id),
        "origin": ToJson::to_json(o.serial),
      }
      tx.change(kind="attempt", id~, from=None, to=Some(result))
      result
    } else if code > 0 && out.trim().is_empty() {
      // Refused, nothing queued: shown, not tried again until a signal.
      tx.execute(
        "UPDATE enrollment SET budget=budget+1 WHERE id=? AND budget IS NOT NULL",
        [Text(id)],
      )
      let why = said.trim().split("\n").next().map_or("", l => l.to_owned())
      tx.execute(
        "UPDATE enrollment SET revision=?,due=NULL,hold=0,why=? WHERE id=?",
        [
          Int(self.plan.brief.revision),
          Text(
            "its origin refused the delivery (\{why}): bind it again from its conversation, or unbind it to run headless",
          ),
          Text(id),
        ],
      )
      let result = self.end(tx, "undelivered")
      if result is Object(fields) {
        fields["refused"] = Json::string(why)
      }
      result
    } else {
      // No answer: it may have been queued. Held, never sent again.
      self.end(tx, "uncertain")
    }
  }).0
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
/// `s` quoted for a POSIX shell.
fn quoted(s : String) -> String {
  "'" + s.replace_all(old="'", new="'\\''") + "'"
}

///|
/// Apply each answer an origin sent back (`runner answer`), as a turn's
/// reply: under the runner's lease, the mandate's revision, its origin
/// bound still the same, and the tracker grant its turn was shown, read
/// again. One that no longer holds is superseded, and nothing of it kept.
/// Answers the result of the first applied, if any.
async fn receive_answers(job : @jobs.Job) -> Json? {
  let answered = job.store.read(tx => {
    tx
    .query(
      "SELECT turn,id,phase,revision,answer,origin,shown,(SELECT checkout FROM grants WHERE id=a.id AND serial=a.shown) FROM attempts a WHERE outcome='answered' ORDER BY turn",
      [],
    )
    .map(r => {
      (
        r.int(0),
        r.text(1),
        r.text(2),
        r.int(3),
        r.text(4),
        r.int(5),
        if r.is_null(6) {
          None
        } else {
          Some(r.int(6))
        },
        if r.is_null(7) {
          None
        } else {
          Some(r.text(7))
        },
      )
    })
  })
  let mut first = None
  for row in answered {
    let (number, id, phase, revision, text, serial, shown, checkout) = row
    // Read fresh at the write boundary, and only for an answer that asks
    // for a write: every duplicate check runs on what the tracker holds
    // now, open and closed (docs/adr/0007).
    let asks = (@json.parse(text) catch { _ => Json::null() })
      is { "tracker": _, .. }
    let rows = match checkout {
      Some(c) if asks => issues(c)
      _ => None
    }
    let (result, key) = job.store.write(dry_run=false, tx => {
        // Disabled since: no plan to judge it by, nothing of it kept.
        guard schedule(tx).iter().find_first(p => p.brief.id == id) is Some(p) else {
          tx.execute(
            "UPDATE attempts SET outcome='superseded',ended=? WHERE turn=? AND outcome='answered'",
            [Int64(@jobs.clock(tx)), Int(number)],
          )
          let superseded : Json = {
            "runner": "superseded",
            "turn": ToJson::to_json(number),
          }
          return (superseded, None)
        }
        let turn : Turn = { plan: { ..p, phase, }, number, job, }
        guard @jobs.owns(tx, job.id, @jobs.pid()) &&
          p.brief.revision == revision &&
          p.brief.status is ("ready" | "waiting" | "blocked") &&
          bound(tx, id) is Some(o) &&
          o.serial == serial else {
          return (turn.end(tx, "superseded"), None)
        }
        let parsed = @json.parse(text) catch { _ => Json::null() }
        let report = match parsed {
          Object(obj) => reported(obj)
          _ => Json::object({})
        }
        let result = turn.apply(tx, {
          report,
          usage: Json::null(),
          session: None,
        })
        let key = propose(
          tx,
          turn,
          report,
          shown.map(n => (n, rows)),
          field(result, "runner"),
        )
        (result, key)
      }).0
    if key is Some(key) {
      send(job, key)
      if result is Object(fields) {
        fields["tracker"] = job.store.read(tx => receipt(tx, key))
      }
    }
    if first is None {
      first = Some(result)
    }
  }
  first
}
