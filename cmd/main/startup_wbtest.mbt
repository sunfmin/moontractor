///|
/// A trial on the wall clock: a watcher is started and paced as on a host.
async fn live_trial(body : async (Trial) -> Unit) -> Unit {
  trial(t => {
    t.sql("DELETE FROM store_config WHERE key='job_clock_ms'")
    body(t.with_tool())
  })
}

///|
/// The ordinary path of following `source` from the conversation `here`:
/// mandate `id` created, its source followed, enabled. What enable says of
/// its first handoff.
async fn Trial::follow_from(
  self : Trial,
  here : Map[String, String],
  id : String,
  source~ : String = "local",
  words~ : String = "Please track this",
) -> Json {
  self.from(here, [
    "mandate", "create", id, "--key", "t1", "--words", words, "--outcome", "The trial is verified",
    "--scope", "Isolated", "--criterion", "A receipt", "--next", "Check first handoff",
  ])
  |> ignore
  self.from(here, [
    "briefing", "follow", id, "--revision", "1", "--source", source,
  ])
  |> ignore
  self.enabled(here, id)
}

///|
async fn Trial::enabled(
  self : Trial,
  here : Map[String, String],
  id : String,
) -> Json {
  startup(self.from(here, ["runner", "enable", id]))
}

///|
/// What a command's answer says of the first handoff.
fn startup(answer : Json) -> Json raise {
  guard answer is { "startup": s, .. } else { fail(answer.stringify()) }
  s
}

///|
/// Asserts that `s` claims nothing and lacks `step`, its why holding `why`
/// and its remedy `fix`.
fn lacks(
  s : Json,
  step : String,
  why~ : String = "",
  fix~ : String = "",
) -> Unit raise {
  assert_true(
    s
    is {
      "confirmed": false,
      "step": String(at),
      "why": String(w),
      "fix": String(f),
      "tell"? : None,
      ..
    } &&
    at == step &&
    w.contains(why) &&
    f.contains(fix),
    msg="want \{step}: \{s.stringify()}",
  )
}

///|
/// What confirmed startup `s` gives to tell the person.
fn tells(s : Json) -> String raise {
  guard s is { "confirmed": true, "tell": String(tell), .. } else {
    fail("nothing to tell: \{s.stringify()}")
  }
  tell
}

///|
/// The first handoffs told so far: each `tell` is taken by one command or
/// one message.
fn Trial::told(self : Trial) -> Int32 raise {
  self.store.read(tx => {
    tx.query("SELECT COUNT(*) FROM startups WHERE told IS NOT NULL", [])[0].int(
      0,
    )
  })
}

///|
async test "the reported trial, with no Rex, tracker or watcher: follow and enable name the missing step and its remedy, and nothing claims success" {
  trial(t => {
    let bare = outside_rex({ "PATH": "/usr/bin:/bin", "TRIAL": t.db })
    t.sql("DELETE FROM store_config WHERE key='job_clock_ms'")
    t.from(bare, [
      "mandate", "create", "trial", "--key", "t1", "--words", "Please track this",
      "--outcome", "Test missing dependencies", "--scope", "Isolated", "--criterion",
      "A receipt", "--next", "Check first handoff",
    ])
    |> ignore
    // Recorded alone, it stays passive.
    assert_true(
      t.runner(["status"]) is { "jobs": [], "plans": [], "startups": [], .. },
    )
    let followed = t.from(bare, [
      "briefing", "follow", "trial", "--revision", "1", "--source", "crew:Sample",
    ])
    assert_true(
      followed
      is { "changed": true, "unread": String(why), "fix": String(fix), .. } &&
      why.contains("crew:Sample could not be read") &&
      fix.contains("put ringmaster on the PATH"),
      msg=followed.stringify(),
    )
    lacks(
      t.enabled(bare, "trial"),
      "origin",
      why="nothing can be delivered",
      fix="runner bind trial",
    )
    let state = t.runner(["status"])
    assert_true(
      state is { "jobs": [], "startups": [{ "confirmed": false, .. }], .. },
      msg=state.stringify(),
    )
  })
}

///|
async test "the watcher proves a crew follow only when it can read that crew itself" {
  crew_trial(t => {
    // This watcher's PATH starts with just the trial's Rex.
    let t = { ..t.own_rex(), path: t.db + ".bin:/usr/bin:/bin", }
    t.sql("DELETE FROM store_config WHERE key='job_clock_ms'")
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    lacks(t.follow_from(here, "ship", source="crew:Test crew"), "answer")
    let answered = t.reply_to(here, "ship", t.queued("thread-a")[0], {
      "fact": "checked the build",
      "next": "verify the result",
      "status": "waiting",
      "await": "linked",
    })
    lacks(
      startup(answered),
      "source",
      why="ringmaster is not on its PATH",
      fix="put ringmaster on the watcher's PATH",
    )
    // Even a complete observation from an older build proves no live read.
    for retry in [1, 0] {
      t.sql(
        "UPDATE following SET source='app#42',retry=\{retry},observed='{}' WHERE id='ship'",
      )
      let archived = t.enabled(here, "ship")
      lacks(archived, "source", fix="crew:TITLE or local")
      assert_true(
        archived is { "why": "the watcher cannot read app#42", .. },
        msg=archived.stringify(),
      )
    }
    @fs.write_text(
      t.db + ".bin/ringmaster",
      @fs.read_text("tests/standins/ringmaster"),
      permission=0o755,
    )
    t.briefing([
      "follow",
      "ship",
      "--source",
      "crew:Test crew",
      "--revision",
      t.revision("ship"),
    ])
    |> ignore
    @fs.write_text(t.db + ".ringmaster-calls", "")
    let tell = tells(t.enabled(here, "ship"))
    assert_true(
      tell.contains(
        "crew:Test crew reporting, asking a question or needing help",
      ),
      msg=tell,
    )
    assert_true(
      @fs.read_text(t.db + ".ringmaster-calls").contains(
        "log --crew Test crew --json",
      ),
    )
    assert_eq(t.messages(), 1)
    t.runner(["stop"]) |> ignore
  })
}

///|
async test "every new follow is proved by its first useful turn, for each engine and each kind of wait, a second one beside a running watcher: told once, no turn more" {
  live_trial(t => {
    t.issue(0)
    @fs.write_text(
      t.db + ".goal",
      (
        #|{"goal":7,"of":1,"name":"migration","state":"open","under_way":[{"issue":"app#1"}]}
      ),
    )
    @fs.write_text(t.db + ".tool-version", "1.0.0")
    let cases : Array[(String, String, String, Json, String, String)] = [
      (
        "codex",
        "app#1",
        "Please track this",
        ({ "await": "linked" } : Json),
        "What wakes it next: app#1 moving",
        "Following codex works:",
      ),
      (
        "claude-code",
        "local",
        "请跟踪这件事",
        { "await": "installed:tool>=1.1.0" },
        "本机装上 tool 1.1.0 或更高版本（现在是 tool 1.0.0",
        "接下来唤醒它的是",
      ),
      (
        "agy",
        "goal:7",
        "Please track this",
        { "await": "linked", "wake_seconds": 3600 },
        "its own check in about 1 hour, or goal:7 moving",
        "Following agy works:",
      ),
    ]
    let follow = async fn(
      case : (String, String, String, Json, String, String),
    ) -> Unit {
      let (engine, source, words, wait, wakes, also) = case
      let block = "block:\{engine}"
      let thread = "thread-\{engine}"
      let here = t.in_rex(block, thread, engine~)
      // Delivered for real, and still no success.
      lacks(
        t.follow_from(here, engine, source~, words~),
        "answer",
        why="awaits its report",
      )
      let messages = t.queued(thread)
      assert_eq(messages.length(), 1)
      let turn = t.from(here, [
        "runner",
        "turn",
        engine,
        "--turn",
        named(messages[0]),
      ])
      assert_true(turn.stringify().contains("mandate's first handoff"))
      let answered = t.reply_to(
        here,
        engine,
        messages[0],
        merged(
          {
            "fact": Json::string("\{engine} checked the sample"),
            "next": "verify the result",
            "status": "waiting",
          },
          match wait {
            Object(o) => o
            _ => fail("no wait")
          },
        ),
      )
      let proof = startup(answered)
      assert_true(
        proof is { "proof": { "unverified": [], .. }, .. },
        msg=proof.stringify(),
      )
      let tell = tells(proof)
      assert_false(tell.contains("opening an issue"), msg=tell)
      for said in [engine, "\{engine} checked the sample", wakes, also] {
        assert_true(tell.contains(said), msg="\{said}: \{tell}")
      }
      // Repeated, it says so and gives nothing more to tell.
      assert_true(
        t.enabled(here, engine)
        is { "confirmed": true, "told": true, "tell"? : None, .. },
      )
      assert_eq(t.queued(thread).length(), 1)
    }
    for case in cases {
      t.conversation("block:\{case.0}", "thread-\{case.0}", engine=case.0)
    }
    // One is busy with a turn of the person's: it takes this one after.
    @fs.write_text(t.db + ".rex-state.block:agy", "working")
    // The first starts the watcher; the others come beside it, at once.
    follow(cases[0])
    @async.all(cases[1:].to_owned().map(case => () => follow(case))) |> ignore
    assert_eq(t.told(), 3)
    // One watcher carries all three without proposing work.
    let state = t.runner(["status"])
    assert_true(
      state
      is { "jobs": [{ "status": "running", .. }], "attempts": [_, _, _], .. },
      msg=state.stringify(),
    )
    assert_eq(t.rows("SELECT count(*) FROM actions"), "0\n")
  })
}

///|
async test "a switched origin, a refused delivery, a refused report, an unreadable source and an awaited program that does not answer each claim nothing, and the handoff goes on from there, told once" {
  live_trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    // Its block shows another conversation: nothing is typed.
    t.shows("block:a", "thread-other")
    let fix = "and tries at once"
    lacks(
      t.follow_from(here, "ship", source="app#1"),
      "delivery",
      why="deferred",
      fix~,
    )
    t.shows("block:a", "thread-a")
    @fs.write_text(t.db + ".deliver-fail", "")
    lacks(t.enabled(here, "ship"), "delivery", why="nothing typed", fix~)
    @fs.remove(t.db + ".deliver-fail")
    assert_eq(t.messages(), 0)
    lacks(t.enabled(here, "ship"), "answer")
    // Refused, its report proves nothing; the corrected one is applied.
    let wait : Json = {
      "fact": "checked the sample",
      "next": "verify the result",
      "status": "waiting",
      "await": "installed:tool>=1.1.0",
    }
    let refused = t.reply_to(
      here,
      "ship",
      t.queued("thread-a")[0],
      merged(wait, { "status": "ready" }),
    )
    lacks(startup(refused), "answer", why="the last report was refused")
    // Applied; but what it follows cannot be read, then the program it
    // waits for does not answer.
    let answered = t.reply_to(here, "ship", t.queued("thread-a")[1], wait)
    lacks(
      startup(answered),
      "source",
      why="cannot read app#1",
      fix="ringmaster log",
    )
    t.issue(0)
    lacks(
      t.enabled(here, "ship"),
      "wake",
      why="cannot tell its version",
      fix="put tool on the watcher's PATH",
    )
    // Its watcher killed, the lease gone stale: enable starts another, which
    // goes on from the same step.
    guard t.runner(["status"]) is { "jobs": [{ "job": String(job), .. }], .. } else {
      fail("no watcher")
    }
    let killed = runner_pid(t.db, job.to_string())
    @process.run("kill", ["-KILL", killed.to_string()]) |> ignore
    t.sql("UPDATE jobs SET lease_until=0 WHERE status='running'")
    @fs.write_text(t.db + ".tool-version", "1.0.0")
    assert_eq(t.told(), 0)
    let tell = tells(t.enabled(here, "ship"))
    assert_true(tell.contains("turn "), msg=tell)
    assert_eq(t.told(), 1)
    // The two turns the work needed, and none to confirm.
    assert_eq(t.messages(), 2)
    // Its watcher stopped since, it is not called working.
    t.runner(["stop"]) |> ignore
    guard t.runner(["status"]) is { "startups": [now], .. } else {
      fail("no startup")
    }
    lacks(now, "watcher", fix="runner start")
  })
}

///|
/// The proof of a first handoff, applied by a watcher on the held clock.
async fn Trial::watched(self : Trial) -> Unit {
  let store = self.store
  self.runner(["start"]) |> ignore
  until(
    "the first handoff proved",
    () => {
      store.read(tx => {
        !tx
        .query("SELECT 1 FROM startups WHERE proof IS NOT NULL", [])
        .is_empty()
      })
    },
    async fn() { @async.sleep(20) },
  )
  self.runner(["stop"]) |> ignore
}

///|
async test "a wait set before, a pause, a stop, a closed origin and one unbound are kept, their step named and nothing typed" {
  trials(["wait", "pause", "stop", "close", "unbind"], (t, held) => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.from(here, [
      "mandate", "create", "ship", "--key", "t1", "--words", "Track", "--outcome",
      "Verified", "--scope", "Isolated", "--criterion", "A receipt", "--next", "Check",
    ])
    |> ignore
    if held == "wait" {
      invoke(t.exe, t.db, [
        "report", "ship", "--key", "w", "--revision", "1", "--fact", "awaiting the build",
        "--next", "verify it", "--status", "waiting",
      ])
      |> ignore
    }
    // In a simulation's store none is started: the step is the watcher.
    lacks(t.enabled(here, "ship"), "watcher", fix="runner start")
    match held {
      "pause" | "stop" =>
        invoke(t.exe, t.db, [held, "ship", "--key", held, "--revision", "1"])
        |> ignore
      "close" => t.close_block("block:a")
      "unbind" => t.runner(["unbind", "ship"]) |> ignore
      _ => ()
    }
    t.once("idle") |> ignore
    match held {
      "wait" => {
        let job = queued_id(t.runner(["start"]))
        until(
          "the watcher runs",
          async fn() { status(t.db, job) == "running" },
          async fn() { @async.sleep(20) },
        )
        lacks(
          t.enabled(here, "ship"),
          "delivery",
          why="waits for",
          fix="a wait set before is kept",
        )
        t.runner(["stop"]) |> ignore
      }
      "pause" => lacks(t.enabled(here, "ship"), "mandate", why="is paused")
      "unbind" =>
        lacks(t.enabled(here, "ship"), "origin", why="unbound by the owner")
      // An ended mandate is not enabled again: status says what became of it.
      "stop" | "close" => {
        guard t.runner(["status"]) is { "startups": [now], .. } else {
          fail("no startup")
        }
        lacks(now, "mandate", why="is stopped")
      }
      _ => fail(held)
    }
    assert_eq(t.messages(), 0)
  })
}

///|
async test "rebound before it is proved, the handoff is proved in the new conversation; with no command to take it, the next message tells it, once" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    t.conversation("block:b", "thread-b")
    let first = t.in_rex("block:a", "thread-a")
    t.create_in(first, "ship") |> ignore
    t.once("delivered") |> ignore
    let here = t.in_rex("block:b", "thread-b")
    t.from(here, ["runner", "bind", "ship"]) |> ignore
    t.once("delivered") |> ignore
    let messages = t.queued("thread-b")
    assert_eq(messages.length(), 1)
    // No watcher runs: received is not confirmed.
    let answered = t.reply_to(here, "ship", messages[0], {
      "fact": "checked the sample",
      "next": "verify the result",
      "status": "waiting",
      "wake_seconds": 60,
    })
    lacks(startup(answered), "watcher")
    t.watched()
    // Its owner's shell elsewhere does not take what the person is told.
    assert_eq(t.told(), 0)
    t.runner(["enable", "ship"]) |> ignore
    assert_eq(t.told(), 0)
    t.clock(1060000L)
    @fs.write_text(t.db + ".deliver-fail", "")
    t.once("undelivered") |> ignore
    assert_eq(t.told(), 0)
    @fs.remove(t.db + ".deliver-fail")
    t.clock(1120000L)
    t.once("delivered") |> ignore
    let second = t.queued("thread-b")[1]
    assert_true(
      second.contains("Tell the person this once: Following ship works: turn 2"),
      msg=second,
    )
    t.reply_to(here, "ship", second, {
      "fact": "verified the sample",
      "next": "verify it again",
      "status": "waiting",
      "wake_seconds": 60,
    })
    |> ignore
    t.once("waiting") |> ignore
    t.clock(1180000L)
    t.once("delivered") |> ignore
    assert_false(t.queued("thread-b")[2].contains("Tell the person this once"))
    assert_eq(t.queued("thread-a").length(), 1)
  })
}

///|
async test "a mandate enrolled before the upgrade owes no first handoff, and enabling it again sends nothing; one never answered is taken up" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    for id in ["old", "stuck"] {
      t.create_in(here, id) |> ignore
    }
    // As an earlier build left them.
    t.sql("DELETE FROM startups")
    t.reply({
      "fact": "checked the sample",
      "next": "verify the result",
      "status": "waiting",
    })
    assert_true(t.once("waiting") is { "id": "old", .. })
    assert_true(t.runner(["status"]) is { "startups": [], .. })
    let again = t.from(here, ["runner", "enable", "old"])
    assert_true(again is Object(fields) && !fields.contains("startup"))
    t.enabled(here, "stuck") |> lacks("watcher")
    assert_eq(t.messages(), 1)
    // Disabled, it owes none; enrolled anew, a new one.
    t.runner(["disable", "stuck"]) |> ignore
    assert_true(t.runner(["status"]) is { "startups": [], .. })
    t.runner(["disable", "old"]) |> ignore
    t.enabled(here, "old") |> lacks("watcher")
  })
}
