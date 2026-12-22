///|
/// One pass, as it answers: nothing done for it. The job `runner once`
/// queues, run by the binary's `job run` as its detached runner is, but in
/// the foreground: one process, where `once --wait` starts five and polls.
/// A test of the detached pass calls `runner once` itself.
async fn Trial::pass(self : Trial) -> Json {
  let store = jobs_store(self.db)
  defer store.close()
  self.pass_on(store)
}

///|
/// `pass` on the trial's store, already open: a simulation of many passes
/// opens it once, as each open holds up every test of the process.
async fn Trial::pass_on(self : Trial, store : @db.Store) -> Json {
  let once : @core.Request = Runner(Once)
  let id = @jobs.queue(store, ToJson::to_json(once))
  let ran = @async.with_timeout(END, () => {
    @process.run(
      self.exe,
      ["job", "run", id, "--db", self.db],
      extra_env=outside_rex({ "PATH": self.path, "TRIAL": self.db }),
      stdin=Empty,
      stdout=Collect,
      stderr=Collect,
      accepted_exit_code=_ => true,
    )
  })
  // A runner of this store still ending may have taken it: it is that one's
  // to end, as `once --wait` waits for it.
  until(
    "the pass ended",
    () => !(@jobs.state(store, id).status is ("queued" | "running")),
    () => @async.sleep(10),
  )
  let state = @jobs.state(store, id)
  guard state is { status: "done", answer: Some(answer), .. } else {
    fail(
      ToJson::to_json(state).stringify() + ran.stdout_text() + ran.stderr_text(),
    )
  }
  answer
}

///|
/// Mandate `id`, created by the conversation `thread` in block `block`,
/// which it shows, and enrolled.
async fn Trial::bound_to(
  self : Trial,
  id : String,
  block~ : String = "block:a",
  thread~ : String = "thread-a",
) -> Map[String, String] {
  self.conversation(block, thread)
  let here = self.in_rex(block, thread)
  self.create_in(here, id) |> ignore
  here
}

///|
/// Drive bound mandate `id` into its review: two turns that change nothing.
async fn Trial::stall(
  self : Trial,
  here : Map[String, String],
  id : String,
  thread~ : String = "thread-a",
) -> Unit {
  let same : Json = {
    "fact": "same result",
    "next": "retry",
    "status": "ready",
    "unchanged": true,
  }
  for at in [1000000L, 1120000L] {
    self.clock(at)
    assert_true(self.pass() is { "runner": "delivered", .. })
    self.reply_to(here, id, self.queued(thread).last().unwrap(), same) |> ignore
    assert_true(self.pass() is { "runner": "unchanged", .. })
  }
  assert_true(self.plan(id) is { "phase": "review", .. })
}

///|
let review : Json = {
  "fact": "compared samples",
  "review": "same result twice",
  "hypothesis": "cache masks change",
  "experiment": "cold read",
  "falsifier": "same cold timing",
  "status": "ready",
  "next": "measure",
}

///|
async test "an unbound mandate runs no model and queues nothing: it waits, saying how to bind" {
  trial(t => {
    // Outside Rex: no origin.
    t.enroll_outside("index")
    t.clock(1000000L + 2L * 86400000L)
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_true(
      t.plan("index") is { "due_reason": String(why), .. } &&
      !t.plan("index").stringify().contains("due_ms") &&
      why.contains("no origin conversation") &&
      why.contains("runner bind index"),
      msg=t.plan("index").stringify(),
    )
    // An unverified capture binds nothing, and waits the same way.
    let env = t.in_rex("block:b", "thread-b")
    env["REX_WHOAMI_BLOCK"] = "block:other"
    t.create_in(env, "unverified") |> ignore
    assert_true(t.pass() is { "runner": "idle", .. })
    // Bound from its conversation, its turn goes there.
    t.conversation("block:a", "thread-a")
    t.from(t.in_rex("block:a", "thread-a"), ["runner", "bind", "index"])
    |> ignore
    assert_true(t.pass() is { "runner": "delivered", "id": "index", .. })
    assert_eq(t.queued("thread-a").length(), 1)
  })
}

///|
async test "unbind parks a mandate: no headless turn, and a bind brings it back to its conversation" {
  trial(t => {
    let here = t.bound_to("index")
    assert_true(t.pass() is { "runner": "delivered", .. })
    t.reply_to(here, "index", t.queued("thread-a")[0], {
      "fact": "f",
      "next": "n",
      "status": "ready",
    })
    |> ignore
    assert_true(t.pass() is { "runner": "progress", .. })
    let unbound = t.runner(["unbind", "index"])
    assert_true(
      unbound is { "runner": "unbound", "parked": String(how), .. } &&
      how.contains("runner bind index"),
      msg=unbound.stringify(),
    )
    t.clock(1000000L + 86400000L)
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_true(
      t.plan("index") is { "due_reason": String(why), .. } &&
      why.contains("unbound by the owner"),
      msg=t.plan("index").stringify(),
    )
    t.from(here, ["runner", "bind", "index"]) |> ignore
    assert_true(t.pass() is { "runner": "delivered", .. })
    assert_eq(t.queued("thread-a").length(), 2)
  })
}

///|
async test "an independent review runs once in a labelled Rex terminal of its origin's session, and its answer reaches the origin once" {
  trial(t => {
    let here = t.bound_to("index")
    t.stall(here, "index")
    @fs.write_text(t.db + ".review-reply", review.stringify())
    t.clock(1360000L)
    let started = t.pass()
    assert_true(
      started
      is {
        "runner": "reviewing",
        "turn": 3,
        "block": "block:review-1",
        "label": "moontractor review index turn 3",
        ..
      },
      msg=started.stringify(),
    )
    let launched = @fs.read_text(t.db + ".rex-calls")
    assert_true(
      launched.contains(
        "run --session session:trial --label moontractor review index turn 3 --focus=false --shell=none",
      ),
      msg=launched,
    )
    // Fresh, from the evidence alone, review only.
    let prompt = @fs.read_text(t.db + ".review-prompts")
    assert_true(prompt.contains("independent reviewer"), msg=prompt)
    assert_true(prompt.contains("same result"), msg=prompt)
    assert_false(prompt.contains("\"history\""), msg=prompt)
    assert_eq(
      @fs.read_text(t.db + ".review-runs"),
      "\{t.db}.codex-home \{@process.run("pwd", [], stdout=Collect).stdout_text().trim()}\n",
    )
    assert_true(t.pass() is { "runner": "reviewed", "turn": 3, .. })
    // Once, to the origin, with the experiment.
    assert_true(t.pass() is { "runner": "delivered", "turn": 4, .. })
    let message = t.queued("thread-a").last().unwrap()
    assert_true(message.contains("An independent review"), msg=message)
    assert_true(message.contains("cache masks change"), msg=message)
    t.clock(1400000L)
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_eq(@fs.read_text(t.db + ".reviewers").split("\n").count() - 1, 1)
  })
}

///|
async test "a bound working turn is never told to stay read-only, and a conversation told so before hears that it no longer holds" {
  trial(t => {
    let here = t.bound_to("index")
    assert_true(t.pass() is { "runner": "delivered", .. })
    let first = t.queued("thread-a")[0]
    let details = t.from(here, ["runner", "turn", "index", "--turn", "1"])
    guard details is { "rules": String(rules), .. } else {
      fail(details.stringify())
    }
    for
      word in [
        "read-only", "No side effects", "Perform one bounded", "no-side-effect",
      ] {
      assert_false(first.contains(word), msg=first)
      assert_false(
        rules.contains(word) && !rules.contains("no longer"),
        msg=rules,
      )
    }
    assert_true(rules.contains("own rules"), msg=rules)
    assert_true(rules.contains("tracker"), msg=rules)
    // A conversation bound before, which a turn told to stay read-only.
    t.reply_to(here, "index", first, {
      "fact": "f",
      "next": "n",
      "status": "ready",
    })
    |> ignore
    assert_true(t.pass() is { "runner": "progress", .. })
    let store = @db.open(t.db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE origins SET rules=0", [])
    })
    |> ignore
    store.close()
    assert_true(t.pass() is { "runner": "delivered", .. })
    let told = t.queued("thread-a")[1]
    assert_true(told.contains("no longer holds"), msg=told)
    t.reply_to(here, "index", told, {
      "fact": "g",
      "next": "m",
      "status": "ready",
    })
    |> ignore
    assert_true(t.pass() is { "runner": "progress", .. })
    assert_true(t.pass() is { "runner": "delivered", .. })
    assert_false(t.queued("thread-a")[2].contains("no longer holds"))
  })
}

///|
/// The reviewers Rex was asked to start so far.
async fn Trial::reviewers(self : Trial) -> Int32 {
  let path = self.db + ".reviewers"
  if @fs.exists(path) {
    @fs.read_text(path).split("\n").count() - 1
  } else {
    0
  }
}

///|
/// The reviewer of turn `turn` answers `json`, as its Codex writes its last
/// message, and its terminal closes.
async fn Trial::reviewer_answers(
  self : Trial,
  turn : Int32,
  json : Json,
  block~ : String = "block:review-1",
) -> Unit {
  @fs.write_text(self.db + ".reviews/turn-\{turn}.json", json.stringify())
  self.close_block(block)
}

///|
async test "a review Rex refuses starts none and is tried again in a minute, and one Rex never confirmed is found by its label, never started twice" {
  trial(t => {
    let here = t.bound_to("index")
    t.stall(here, "index")
    @fs.write_text(t.db + ".rex-run-fail", "")
    t.clock(1360000L)
    let refused = t.pass()
    assert_true(
      refused is { "runner": "unlaunched", "refused": String(why), .. } &&
      why.contains("not found"),
      msg=refused.stringify(),
    )
    assert_true(
      t.plan("index") is { "due_reason": String(why), "phase": "review", .. } &&
      why.contains("could not start in Rex") &&
      why.contains("no reviewer runs anywhere else"),
      msg=t.plan("index").stringify(),
    )
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_eq(t.reviewers(), 0)
    // A minute on, Rex makes the terminal but its answer is lost.
    @fs.remove(t.db + ".rex-run-fail")
    @fs.write_text(t.db + ".rex-run-lost", "")
    t.clock(1420000L)
    assert_true(t.pass() is { "runner": "reviewing", "block": Json::Null, .. })
    // Found by its label, held: no second reviewer however often it passes.
    for _ in 0..<3 {
      assert_true(t.pass() is { "runner": "idle", .. })
    }
    assert_eq(t.reviewers(), 1)
    assert_true(
      t.plan("index") is { "due_reason": String(why), .. } &&
      why.contains("block focus block:review-1") &&
      why.contains("moontractor review index turn 4"),
      msg=t.plan("index").stringify(),
    )
    assert_true(
      t.runner(["status"])
      is {
        "reviews": [
          {
            "turn": 4,
            "id": "index",
            "outcome": "reviewing",
            "label": "moontractor review index turn 4",
            "block": "block:review-1",
            "find": String(_),
            ..
          },
          { "turn": 3, "outcome": "unlaunched", "find": Json::Null, .. },
        ],
        ..
      },
    )
    t.reviewer_answers(4, review)
    assert_true(t.pass() is { "runner": "reviewed", "turn": 4, .. })
    assert_true(t.pass() is { "runner": "delivered", "turn": 5, .. })
    assert_eq(t.reviewers(), 1)
  })
}

///|
async test "a reviewer that closes without an answer, or outlives its lifetime, ends its review, which waits for a new signal" {
  trial(t => {
    let here = t.bound_to("index")
    t.stall(here, "index")
    // No answer: its Codex exits, its terminal closes with it.
    t.clock(1360000L)
    assert_true(t.pass() is { "runner": "reviewing", .. })
    assert_true(t.pass() is { "runner": "unanswered", .. })
    assert_true(
      t.plan("index") is { "due_reason": String(why), .. } &&
      why.contains("closed without an answer") &&
      !t.plan("index").stringify().contains("due_ms"),
      msg=t.plan("index").stringify(),
    )
    t.clock(1360000L + 86400000L)
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_eq(t.reviewers(), 1)
    // An owner update starts another, which runs past its lifetime.
    invoke(t.exe, t.db, [
      "report",
      "index",
      "--revision",
      t.revision("index"),
      "--key",
      "owner",
      "--fact",
      "cache flushed by hand",
      "--next",
      "retry",
      "--status",
      "ready",
    ])
    |> ignore
    t.runner(["enable", "index", "--budget", "9", "--seconds", "60"]) |> ignore
    @fs.write_text(t.db + ".review-hold", "")
    assert_true(
      t.pass() is { "runner": "reviewing", "block": "block:review-2", .. },
    )
    t.clock(1360000L + 86400000L + 59000L)
    assert_true(t.pass() is { "runner": "idle", .. })
    t.clock(1360000L + 86400000L + 61000L)
    assert_true(t.pass() is { "runner": "expired", .. })
    assert_eq(@fs.read_text(t.db + ".rex-closed"), "block:review-2\n")
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_eq(t.reviewers(), 2)
  })
}

///|
async test "a review whose mandate is paused, rebound or loses its origin is discarded and its terminal closed, and a new runner settles one an old one started" {
  for case in ["restart", "pause", "rebind", "closure"] {
    trial(t => {
      let here = t.bound_to("index")
      t.stall(here, "index")
      @fs.write_text(t.db + ".review-hold", "")
      t.clock(1360000L)
      assert_true(t.pass() is { "runner": "reviewing", .. })
      match case {
        "pause" =>
          invoke(t.exe, t.db, [
            "pause",
            "index",
            "--revision",
            t.revision("index"),
            "--key",
            "pause",
          ])
          |> ignore
        "rebind" => {
          t.conversation("block:b", "thread-b")
          t.from(t.in_rex("block:b", "thread-b"), ["runner", "bind", "index"])
          |> ignore
        }
        "closure" => t.close_block("block:a")
        _ => ()
      }
      // Each pass is a runner of its own: the one that started it is gone.
      @fs.write_text(t.db + ".reviews/turn-3.json", review.stringify())
      let settled = t.pass()
      if case == "restart" {
        assert_true(settled is { "runner": "reviewed", .. }, msg=case)
        assert_true(t.pass() is { "runner": "delivered", .. })
        assert_false(@fs.exists(t.db + ".rex-closed"))
      } else {
        assert_true(
          settled is { "runner": "superseded", "closed": "block:review-1", .. } ||
          // Its origin's closure is seen first, the review after.
          (case == "closure" && settled is { "runner": "origin closed", .. }),
          msg=case + " " + settled.stringify(),
        )
        if case == "closure" {
          t.pass() |> ignore
        }
        assert_eq(@fs.read_text(t.db + ".rex-closed"), "block:review-1\n")
        assert_false(@fs.exists(t.db + ".reviews/turn-3.json"))
        t.clock(1420000L)
        t.pass() |> ignore
        for message in t.queued("thread-a") {
          assert_false(message.contains("independent review"), msg=case)
        }
        let history = invoke(t.exe, t.db, ["history", "index"]).stringify()
        assert_false(history.contains("cache masks change"), msg=case)
      }
      // Rebound, its review starts again for the conversation bound now.
      assert_eq(t.reviewers(), if case == "rebind" { 2 } else { 1 }, msg=case)
    })
  }
}

///|
async test "a review runs while its origin is busy with another mandate's turn, and its answer reaches the origin once, after that turn" {
  trial(t => {
    let here = t.bound_to("index")
    t.stall(here, "index")
    t.create_in(here, "other") |> ignore
    @fs.write_text(t.db + ".review-hold", "")
    t.clock(1360000L)
    assert_true(t.pass() is { "runner": "reviewing", "id": "index", .. })
    assert_true(t.pass() is { "runner": "delivered", "id": "other", .. })
    let busy = t.queued("thread-a").last().unwrap()
    t.reviewer_answers(3, review)
    assert_true(t.pass() is { "runner": "reviewed", .. })
    // The experiment waits for the conversation's outstanding turn.
    assert_true(t.pass() is { "runner": "idle", .. })
    t.reply_to(here, "other", busy, {
      "fact": "other measured",
      "next": "go on",
      "status": "waiting",
    })
    |> ignore
    assert_true(t.pass() is { "runner": "waiting", "id": "other", .. })
    assert_true(t.pass() is { "runner": "delivered", "id": "index", .. })
    let told = t
      .queued("thread-a")
      .filter(m => m.contains("An independent review"))
    assert_eq(told.length(), 1)
    assert_eq(t.reviewers(), 1)
  })
}

///|
async test "a store from before retires its engine sessions and capacity, keeps their history, parks an unbound mandate and tells a bound conversation once" {
  with_store(db => {
    let exe = binary()
    let old = @db.open(
      db,
      migrations=@core.migrations[:@core.migrations
      .search_by(m => m.contains("DROP TABLE capacity"))
      .unwrap()].to_owned(),
    )
    old.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO sessions(id,engine,account,session,dir,first_turn,turns) VALUES('index','codex','test','thread-old','/tmp',1,3)",
        [],
      )
      tx.execute("INSERT INTO capacity VALUES(80,5,'interactive reserve')", [])
      tx.execute(
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,turns,state) VALUES('told','unix:///trial/rex.sock','host-trial','session:trial','block:a','codex','thread-a',0,2,'bound')",
        [],
      )
      tx.execute(
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,turns,state) VALUES('fresh','unix:///trial/rex.sock','host-trial','session:trial','block:a','codex','thread-a',0,0,'bound')",
        [],
      )
    })
    |> ignore
    old.close()
    let store = jobs_store(db)
    let kept = store.read(tx => {
      let r = tx.query(
          "SELECT ended IS NOT NULL,why,turns,(SELECT group_concat(id||rules) FROM origins ORDER BY serial),(SELECT COUNT(*) FROM sqlite_master WHERE name='capacity') FROM sessions",
          [],
        )[0]
      (r.int(0), r.text(1), r.int(2), r.text(3), r.int(4))
    })
    store.close()
    assert_eq(
      kept,
      (
        1, "retired: Moon Tractor starts no engine session (docs/adr/0015)", 3, "told0,fresh1",
        0,
      ),
    )
    let (code, out, _) = run(["runner", "status", "--db", db], exe~)
    assert_eq(code, 0, msg=out)
    assert_true(
      @json.parse(out)
      is { "sessions": [{ "session": "thread-old", "live": false, .. }], .. },
      msg=out,
    )
  })
}

///|
async test "a restricted mandate stays restricted in its conversation: notify-only never enrolls, and a stated scope reaches the turn with the rule to keep it" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    let create = fn(id : String, scope : String, more : Array[String]) {
      [
        "mandate", "create", id, "--key", "open", "--words", "Watch", "--outcome",
        "Told", "--scope", scope, "--criterion", "Notice", "--next", "Look", ..more,
      ]
    }
    t.from(here, create("watch", "Samples", ["--notify-only"])) |> ignore
    let (code, out, _) = run(
      ["--db", t.db, "runner", "enable", "watch"],
      exe=t.exe,
    )
    assert_eq(code, 2, msg=out)
    t.from(here, create("look", "Read only: no edits, report what you see", []))
    |> ignore
    t.runner(["enable", "look"]) |> ignore
    assert_true(t.pass() is { "runner": "delivered", "id": "look", .. })
    assert_eq(t.queued("thread-a").length(), 1)
    let details = t.from(here, ["runner", "turn", "look", "--turn", "1"])
    assert_true(
      details
      is {
        "rules": String(rules),
        "brief": { "scope": "Read only: no edits, report what you see", .. },
        ..
      } &&
      rules.contains("Keep every restriction the person or the mandate states"),
      msg=details.stringify(),
    )
  })
}
