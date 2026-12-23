///|
/// How long `runner enable` and `runner answer` wait for what the watcher
/// is about to do of a first handoff, in milliseconds: a delivery, then an
/// answer applied and its next wake checked, each a pass or two away.
const STARTUP_WAIT_MS : Int64 = 15000L

///|
/// Where a mandate's first handoff stands (docs/adr/0082), read from what
/// the store holds of it: the turns, the origin, the watcher's lease.
priv enum Startup {
  /// One useful turn went the whole way, and what wakes it next was
  /// checked: the proof kept, and whether the person was told.
  Proved(Json, Bool)
  /// The step it stands at, why, and what moves it on; `soon` when the
  /// watcher does within a pass or two.
  Lacking(step~ : String, why~ : String, fix~ : String, soon~ : Bool)
}

///|
/// The watcher of this store, a job of `runner start`: one that runs, else
/// one queued; a lost one is none.
fn watcher(tx : @db.Tx) -> @jobs.State? raise {
  let jobs = @jobs.active(
    tx,
    ToJson::to_json(@core.Request::Runner(Start)),
    @jobs.clock(tx),
  )
  match jobs.search_by(j => j.status == "running") {
    Some(i) => Some(jobs[i])
    None => jobs.search_by(j => j.status == "queued").map(i => jobs[i])
  }
}

///|
/// Owes mandate `id` a first handoff, as it is enabled: when `newly`
/// enrolled, or never yet answered. One owed or proved already stays, and
/// is taken up where it stopped: a refused or deferred delivery is due now,
/// and a prerequisite that failed is checked again.
fn owe_startup(tx : @db.Tx, id : String, newly~ : Bool) -> Unit raise {
  let at = @moondb.Value::Int64(@jobs.clock(tx))
  tx.execute(
    "INSERT OR IGNORE INTO startups(id) SELECT ?1 WHERE ?2 OR NOT EXISTS(SELECT 1 FROM attempts WHERE id=?1 AND detail IS NOT NULL AND outcome<>'rejected')",
    [Text(id), Int(if newly { 1 } else { 0 })],
  )
  tx.execute("UPDATE startups SET lacks=NULL WHERE id=?", [Text(id)])
  if !tx
    .query(
      "SELECT 1 FROM startups s JOIN attempts a ON a.turn=(SELECT MAX(turn) FROM attempts WHERE id=s.id) WHERE s.id=? AND s.proof IS NULL AND a.outcome IN ('deferred','undelivered')",
      [Text(id)],
    )
    .is_empty() {
    tx.execute("UPDATE enrollment SET due=? WHERE id=?", [at, Text(id)])
    tx.execute("UPDATE following SET wake=? WHERE id=? AND wake IS NOT NULL", [
      at,
      Text(id),
    ])
  }
}

///|
/// Turn `number` of mandate `id`, answered by its origin, was applied: what
/// its first handoff, not yet proved, rests on.
fn startup_applied(tx : @db.Tx, id : String, number : Int32) -> Unit raise {
  tx.execute("UPDATE startups SET turn=? WHERE id=? AND proof IS NULL", [
    Int(number),
    Text(id),
  ])
}

///|
/// Where mandate `id`'s first handoff stands; None when it owes none, as
/// every mandate enrolled before (docs/adr/0082).
fn startup_of(tx : @db.Tx, id : String) -> Startup? raise {
  guard tx
    .query(
      "SELECT s.lacks,s.proof,s.told IS NOT NULL,a.turn,o.shown FROM startups s LEFT JOIN origins o ON o.id=s.id AND o.ended IS NULL LEFT JOIN attempts a ON a.turn=s.turn AND a.origin=o.serial WHERE s.id=?",
      [Text(id)],
    )
    .get(0)
    is Some(r) &&
    latest(tx, id, now(tx)) is Some(b) else {
    return None
  }
  let again = "then `\{@core.binary} runner enable \{id}` again, which goes on from here"
  let lacking = (step, why, fix) => Some(Lacking(step~, why~, fix~, soon=false))
  let soon = (step, why, fix) => Some(Lacking(step~, why~, fix~, soon=true))
  let applied = !r.is_null(3)
  if b.status == "completed" && applied {
    // It finished on its first turn: nothing need wake it, or watch.
  } else if b.ended() {
    return lacking(
      "mandate",
      "the mandate is \{b.status}" +
      last_origin(tx, id).map_or("", w => " (\{w})"),
      "nothing more is sent: create a mandate again, from the conversation that should take it, to go on",
    )
  } else if b.status == "paused" {
    return lacking(
      "mandate",
      "the mandate is paused",
      "`\{@core.binary} mandate resume` once its owner wants it, \{again}",
    )
  } else if bound(tx, id) is None {
    return lacking(
      "origin",
      "no conversation is bound to it" +
      last_origin(tx, id).map_or("", w => " (\{w})") +
      ", so nothing can be delivered",
      "run `\{@core.binary} runner bind \{id}` in the Codex, Claude Code or agy conversation, in a Rex terminal, that should take its turns, \{again}",
    )
  } else {
    match watcher(tx) {
      None =>
        return lacking(
          "watcher",
          "no watcher runs on this store, so nothing would ever be delivered or woken",
          "`\{@core.binary} runner start`, \{again}",
        )
      Some(job) if job.status == "queued" =>
        return soon(
          "watcher",
          "the watcher, job \{job.id}, is queued and does not run yet",
          "`\{@core.binary} job list` shows what holds the job slots; free one, \{again}",
        )
      _ => ()
    }
  }
  if opt_text(r, 1) is Some(proof) {
    // Shown elsewhere since: the watcher looks again every two seconds.
    if opt_text(r, 4) is Some(why) && why != "shown" && !b.ended() {
      return soon("origin", why, "show that conversation there, \{again}")
    }
    return Some(Proved(@json.parse(proof), r.int(2) == 1))
  }
  if applied {
    if opt_text(r, 0) is Some(l) {
      let l = @json.parse(l)
      return lacking(label(l, "step"), label(l, "why"), label(l, "fix"))
    }
    return soon(
      "wake",
      "turn \{r.int(3)}'s report was applied; what it follows and what wakes it next are being checked",
      "wait a moment, \{again}",
    )
  }
  handoff_state(tx, id, again)
}

///|
/// Why mandate `id`'s last origin ended, if one did.
fn last_origin(tx : @db.Tx, id : String) -> String? raise {
  tx
  .query(
    "SELECT why FROM origins WHERE id=? AND ended IS NOT NULL ORDER BY serial DESC LIMIT 1",
    [Text(id)],
  )
  .get(0)
  .bind(r => opt_text(r, 0))
}

///|
/// Where the first turn of mandate `id`, watched and bound, stands on its
/// way to its origin and back; `again` ends each remedy.
fn handoff_state(tx : @db.Tx, id : String, again : String) -> Startup? raise {
  guard plan_for(tx, id) is Some(plan) else {
    return Some(
      Lacking(
        step="mandate",
        why="it is not enrolled",
        fix="`\{@core.binary} runner enable \{id}`",
        soon=false,
      ),
    )
  }
  let (turn, outcome, phase) = tx
    .query(
      "SELECT turn,outcome,phase FROM attempts WHERE id=? ORDER BY turn DESC LIMIT 1",
      [Text(id)],
    )
    .get(0)
    .map_or((0, "", ""), r => (r.int(0), r.text(1), r.text(2)))
  let (step, why, fix, soon) = match outcome {
    "checking" | "external" =>
      (
        "delivery",
        "turn \{turn} is being delivered",
        "wait a moment, \{again}",
        true,
      )
    "uncertain" =>
      (
        "delivery",
        "whether turn \{turn} was typed into its origin is not known, and it is never sent twice",
        "look in that conversation: if turn \{turn} is not there, `\{@core.binary} runner resolve \{turn}`, \{again}",
        false,
      )
    "delivered" =>
      (
        "answer",
        if phase == "correct" {
          "the last report was refused; turn \{turn} was typed into its origin conversation, says why, and awaits the corrected one"
        } else {
          "turn \{turn} was typed into its origin conversation and awaits its report there"
        },
        "take that turn as it comes in the conversation, do its step and send its report as its details say: its answer says whether the handoff is confirmed. If it never came, `\{@core.binary} runner resolve \{turn}`, \{again}",
        false,
      )
    "answered" | "held" =>
      (
        "report",
        "the report of turn \{turn} was received and is not applied yet",
        "if it stays so, \{restart}, \{again}",
        true,
      )
    _ =>
      match plan.due_ms {
        Some(due) if due <= @jobs.clock(tx) =>
          (
            if outcome == "rejected" {
              "report"
            } else {
              "delivery"
            },
            if outcome == "rejected" {
              "the report of turn \{turn} was refused; the next turn says why and asks for it corrected"
            } else {
              "its first turn is due and not delivered yet"
            },
            "if it stays so, `\{@core.binary} runner status` says why, \{again}",
            true,
          )
        due =>
          (
            "delivery",
            plan.due_reason,
            if outcome is ("deferred" | "undelivered") {
              "put that right, \{again} and tries at once"
            } else if due is None && !plan.held && plan.brief.status != "ready" {
              "a wait set before is kept, and nothing is typed for its own sake: the turn that ends it confirms the handoff"
            } else {
              "nothing to repair here: the turn that follows confirms the handoff"
            },
            false,
          )
      }
  }
  Some(Lacking(step~, why~, fix~, soon~))
}

///|
/// Checks what each first handoff whose turn was applied still rests on,
/// from this watcher's own process, whose PATH and access every later wake
/// uses: its followed source read now, and an awaited program asked its
/// version. All there, its proof is kept, once; else what lacks and its
/// remedy, checked again as `anew` (each minute), or once `runner enable`
/// asks. Reads one empty table while none is owed.
async fn prove_startups(job : @jobs.Job, anew~ : Bool = false) -> Unit {
  let owed = job.store.read(tx => {
    guard @jobs.owns(tx, job.id, @jobs.pid()) else { return [] }
    tx
    .query(
      "SELECT id FROM startups WHERE turn IS NOT NULL AND proof IS NULL AND (? OR lacks IS NULL)",
      [Int(if anew { 1 } else { 0 })],
    )
    .map(r => r.text(0))
    // One paused, stopped, unbound or not yet applied is not looked at.
    .filter(id => {
      startup_of(tx, id) is Some(Lacking(step="source" | "wake", ..))
    })
  })
  for id in owed {
    let lack = match source_lack(job, id) {
      Some(why) => Some(("source", why))
      None => wake_lack(job, id).map(why => ("wake", why))
    }
    job.store.write(dry_run=false, tx => {
      guard @jobs.owns(tx, job.id, @jobs.pid()) &&
        startup_of(tx, id) is Some(Lacking(step="source" | "wake", ..)) else {
        return
      }
      let (column, kept) = match lack {
        Some((step, (why, fix))) =>
          (
            "lacks",
            Lacking(
              step~,
              why~,
              fix="\{fix}, then `\{@core.binary} runner enable \{id}` again: only this is checked again",
              soon=false,
            ).show(id),
          )
        None => ("proof", startup_proof(tx, job, id))
      }
      tx.execute(
        "UPDATE startups SET \{column}=?,proved=? WHERE id=? AND COALESCE(\{column},'')<>?",
        [
          Text(kept.stringify()),
          if lack is None {
            Int64(@jobs.clock(tx))
          } else {
            Null
          },
          Text(id),
          Text(kept.stringify()),
        ],
      )
      if changes(tx) == 1 {
        tx.change(kind="startup", id~, from=None, to=Some(kept))
      }
    })
    |> ignore
  }
}

///|
/// The source mandate `id` follows, but a local one, and whether its last
/// read was not whole.
fn followed_source(tx : @db.Tx, id : String) -> (String, Bool)? raise {
  tx
  .query(
    "SELECT source,retry=1 OR observed IS NULL FROM following WHERE id=? AND source<>'local'",
    [Text(id)],
  )
  .get(0)
  .map(r => (r.text(0), r.int(1) == 1))
}

///|
/// Why mandate `id`'s followed source cannot be read by this process now,
/// and the remedy; None when it can, whole, or none is followed.
async fn source_lack(job : @jobs.Job, id : String) -> (String, String)? {
  let following = () => job.store.read(tx => followed_source(tx, id))
  guard following() is Some((source, unread)) else { return None }
  if which("factorium") is None {
    return Some(
      (
        "the watcher cannot read \{source}: factorium is not on its PATH",
        "install factorium, or run `\{@core.binary} runner stop` and `\{@core.binary} runner start` where it is on the PATH",
      ),
    )
  }
  let read = match (issue_ref(source), source.split_once(":")) {
    (Some((repo, n)), _) =>
      factorium(["issue", "show", repo, n]) is { "status": String(_), .. }
    (_, Some((_, n))) =>
      factorium(["goal", "show", n.to_owned()]) is { "state": String(_), .. }
    _ => false
  }
  // Readable now, though its last read failed: read whole by this process.
  // A read is dropped when another process wrote meanwhile (`observe`),
  // which says nothing of the source: read again, a few times at most.
  if read && unread {
    let cursor = () => job.store.read(tx => tx.cursor())
    for _ in 0..<5 {
      let before = cursor()
      follow_links(job, Meter::new())
      if following() is Some((_, false)) || cursor() == before {
        break
      }
    }
  }
  if read && following() is Some((_, false)) {
    return None
  }
  Some(
    (
      "the watcher cannot read \{source}\{if read { " whole" } else { "" }}",
      "check that `factorium` shows \{source} on this host, or follow the right source with `\{@core.binary} briefing follow \{id}`",
    ),
  )
}

///|
/// Why what mandate `id` waits for could never wake it, and the remedy: an
/// awaited program that answers this process no version. None otherwise.
async fn wake_lack(job : @jobs.Job, id : String) -> (String, String)? {
  check_awaits(job, Meter::new(), only=id)
  job.store
  .read(tx => {
    tx
    .query(
      "SELECT awaits,COALESCE(awaited,'') FROM enrollment WHERE id=? AND awaits LIKE '\{installed_prefix}%'",
      [Text(id)],
    )
    .get(0)
    .map(r => (r.text(0), r.text(1)))
  })
  .bind(pair => {
    let (named, seen) = pair
    guard printed_version(seen) is None &&
      installed(named) is Some((program, _, _)) else {
      return None
    }
    Some(
      (
        "it waits for \{wanted(false, named)}, and the watcher cannot tell its version: \{seen}",
        "put \{program} on the watcher's PATH so that `\{program} --version` answers (restart the watcher if its PATH changed), or wait for something else",
      ),
    )
  })
}

///|
/// The proof of mandate `id`'s first handoff, by the watcher `job`: the
/// turn that went to its origin and back, what it follows, what wakes it
/// next, what was not tried, and `tell`, all of it for the person, in the
/// language of their words.
fn startup_proof(tx : @db.Tx, job : @jobs.Job, id : String) -> Json raise {
  let b = latest(tx, id, now(tx)).unwrap()
  let o = bound(tx, id).unwrap()
  let r = tx.query(
      "SELECT a.turn,a.outcome,a.detail FROM startups s JOIN attempts a ON a.turn=s.turn WHERE s.id=?",
      [Text(id)],
    )[0]
  let source = followed_source(tx, id).map(f => f.0)
  let zh = chinese(b.words + b.outcome + b.next)
  let say = (en : String, cn : String) => if zh { cn } else { en }
  // Writing to a tracker cannot be tried without publishing something.
  let untried = if source is Some(_) &&
    tx
    .query("SELECT 1 FROM actions WHERE id=? AND status='done' LIMIT 1", [
      Text(id),
    ])
    .is_empty() {
    known_checkouts(tx, id)
  } else {
    []
  }
  let parts = [
    say(
      "Following \{id} works: turn \{r.int(0)} came to this conversation, and its report was received and applied: \{sentence(false, label(json_at(r, 2), "fact"))}",
      "\{id} 的跟踪已经实际跑通：第 \{r.int(0)} 轮送到了这个对话，回报也已收到并生效：\{sentence(true, label(json_at(r, 2), "fact"))}",
    ),
    next_wake(tx, b, source, zh),
  ]
  if !untried.is_empty() {
    let targets = untried.join(say(", ", "、"))
    parts.push(
      say(
        "Not tried, because it would publish something: opening an issue or commenting in \{targets}.",
        "没有试过的：在 \{targets} 开 issue 或留言，因为一试就会真的发出去。",
      ),
    )
  }
  {
    "turn": ToJson::to_json(r.int(0)),
    "outcome": Json::string(r.text(1)),
    "watcher": Json::string(job.id),
    "build": driving(tx, job.id).map_or(Json::null(), Json::string),
    "origin": origin_json(o, "bound"),
    "source": source.map_or(Json::null(), Json::string),
    "unverified": Json::array(
      untried.map(c => Json::string("writing to \{c}'s tracker")),
    ),
    "tell": Json::string(parts.join(say(" ", ""))),
  }
}

///|
/// What wakes mandate `b` next, armed as the store holds it, as a person
/// says it.
fn next_wake(
  tx : @db.Tx,
  b : @core.Brief,
  source : String?,
  zh : Bool,
) -> String raise {
  let say = (en : String, cn : String) => if zh { cn } else { en }
  guard !b.ended() && plan_for(tx, b.id) is Some(plan) else {
    return say(
      "It is finished, so nothing wakes it again.", "它已经完成，之后不会再唤醒。",
    )
  }
  let left = plan.due_ms.map_or(0L, t => t - @jobs.clock(tx))
  if plan.due_ms is Some(_) && left <= 0L {
    return say(
      "It goes on at once: \{sentence(false, b.next)}",
      "它马上接着做：\{sentence(true, b.next)}",
    )
  }
  let wakes = []
  if plan.due_ms is Some(_) {
    let after = spoken(zh, (left + 59999L) / 60000L * 60L)
    wakes.push(
      say(
        "its own check in about \{after}",
        "约 \{after} 后它自己的检查",
      ),
    )
  }
  if !plan.hold {
    if plan.await_named is Some(a) && a.has_prefix(installed_prefix) {
      let seen = tx.query(
        "SELECT COALESCE(awaited,'') FROM enrollment WHERE id=?",
        [Text(b.id)],
      )[0].text(0)
      wakes.push(
        say(
          "\{wanted(false, a)} installed here (now \{seen}, checked every minute)",
          "本机装上 \{wanted(true, a)}（现在是 \{seen}，每分钟查一次）",
        ),
      )
    }
    if source is Some(s) {
      wakes.push(
        say(
          "\{s} moving (an ask, a person's comment, trouble or the work done)",
          "\{s} 有实质进展（有人提问或留言、出问题或做完）",
        ),
      )
    }
  }
  wakes.push(say("your word here", "你在这里说一声"))
  say(
    "What wakes it next: \{wakes.join(", or ")}.",
    "接下来唤醒它的是：\{wakes.join("；或 ")}。",
  )
}

///|
/// Takes, once, what the person is to be told of mandate `id`'s proved
/// first handoff: none once taken. With `waited`, only when no command had
/// it in the time one waits for it.
fn take_told(tx : @db.Tx, id : String, waited~ : Bool = false) -> String? raise {
  let at = @jobs.clock(tx)
  tx.execute(
    "UPDATE startups SET told=? WHERE id=? AND told IS NULL AND proof IS NOT NULL AND proved<=?",
    [Int64(at), Text(id), Int64(if waited { at - STARTUP_WAIT_MS } else { at })],
  )
  guard changes(tx) == 1 else { return None }
  tx
  .query("SELECT json_extract(proof,'$.tell') FROM startups WHERE id=?", [
    Text(id),
  ])
  .get(0)
  .map(r => r.text(0))
}

///|
/// A first handoff as status, enable and answer show it. Only `confirmed`
/// says that it works.
fn Startup::show(self : Startup, id : String) -> Json {
  match self {
    Proved(proof, told) =>
      {
        "id": Json::string(id),
        "confirmed": true,
        "told": Json::boolean(told),
        "proof": proof,
      }
    Lacking(step~, why~, fix~, ..) =>
      {
        "id": Json::string(id),
        "confirmed": false,
        "step": Json::string(step),
        "why": Json::string(why),
        "fix": Json::string(fix),
      }
  }
}

///|
/// Each enrolled mandate's first handoff, but those owed none.
fn startups_json(tx : @db.Tx) -> Json raise {
  Json::array(
    tx
    .query("SELECT id FROM startups ORDER BY id", [])
    .filter_map(r => startup_of(tx, r.text(0)).map(s => s.show(r.text(0)))),
  )
}

///|
/// Starts the watcher mandate `id`'s first handoff lacks, when that is what
/// it lacks: none runs, or the one queued has lost its process. Not in a
/// store whose clock a simulation holds, which drives its own passes.
async fn start_watcher(store : @db.Store, id : String, db : String) -> Unit {
  let lacks = store.read(tx => {
    guard startup_of(tx, id) is Some(Lacking(step="watcher", ..)) else {
      return None
    }
    Some(watcher(tx).map(j => j.id))
  })
  guard lacks is Some(queued) && !@jobs.simulated(store) else { return }
  let job = match queued {
    Some(job) => job
    None => @jobs.queue(store, ToJson::to_json(@core.Request::Runner(Start)))
  }
  spawn(job, db)
}

///|
/// `answer`, of a command about mandate `id`, with `startup`: where its
/// first handoff stands once the watcher has done what it does within
/// seconds, waited for at most `STARTUP_WAIT_MS`. Confirmed and not told,
/// it holds `tell`, for the person, given once, to one command of the
/// mandate's own conversation.
async fn with_startup(
  store : @db.Store,
  id : String,
  answer : @core.Answer,
) -> @core.Answer {
  guard answer is Handoff(body~) && @json.parse(body) is Object(fields) else {
    return answer
  }
  let end = @async.now() + STARTUP_WAIT_MS
  let mut state = store.read(tx => startup_of(tx, id))
  while state is Some(Lacking(soon=true, ..)) && @async.now() < end {
    @async.sleep(50)
    state = store.read(tx => startup_of(tx, id))
  }
  guard state is Some(s) else { return answer }
  let shown = s.show(id)
  // Told where the mandate lives: an owner's shell elsewhere takes nothing.
  let here = callers() is Ok(found) &&
    store.read(tx => bound(tx, id)) is Some(o) &&
    found.iter().any(c => c.is_origin(o))
  if here &&
    s is Proved(_, false) &&
    shown is Object(startup) &&
    store.write(dry_run=false, tx => take_told(tx, id)).0 is Some(tell) {
    startup["tell"] = Json::string(tell)
    startup["how"] = "tell the person this once, in their language, beside what the step found"
  }
  fields["startup"] = shown
  Handoff(body=Json::object(fields).stringify())
}

///|
/// What the details of a turn that may prove the first handoff add to how
/// it is reported.
let startup_answer : String = "This turn is the mandate's first handoff. The command waits some seconds until the report is applied and what wakes the mandate next is checked, then answers startup. Only with confirmed true does the follow work: then tell the person startup.tell, once, in their language, with what you found. Else tell them what it says is lacking and its fix, and do that fix yourself when it is within your scope. A report received is no confirmation."
