///|
async test "a pass without enrollment spends nothing and leaves the cursor alone" {
  with_store(db => {
    let exe = binary()
    invoke(exe, db, create()) |> ignore
    let (code, out, _) = run(["runner", "once", "--wait", "--db", db], exe~)
    assert_eq(code, 0, msg=out)
    assert_true(@json.parse(out) is { "runner": "idle", .. }, msg=out)
    assert_true(invoke(exe, db, ["list"]) is { "cursor": "1", .. })
  })
}

///|
priv struct Trial {
  db : String
  exe : String
  path : String
}

///|
async fn trial(body : async (Trial) -> Unit) -> Unit {
  with_store(db => {
    let here = @process.run("pwd", [], stdout=Collect)
      .stdout_text()
      .trim()
      .to_owned()
    let t : Trial = {
      db,
      exe: binary(),
      path: here + "/tests/standins:/bin:/usr/bin",
    }
    t.clock(1000000L)
    body(t)
  })
}

///|
async fn Trial::clock(self : Trial, ms : Int64) -> Unit {
  hold_clock(self.db, ms)
}

///|
async fn Trial::runner(self : Trial, args : Array[String]) -> Json {
  let result = @process.run(
    self.exe,
    ["--db", self.db, "runner", ..args],
    extra_env=outside_rex({
      "PATH": self.path,
      "TRIAL": self.db,
      "STABLEHAND_CONFIG_DIR": self.db + ".empty-home",
    }),
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  let text = result.stdout_text()
  assert_eq(result.exit_code, 0, msg=text + result.stderr_text())
  @json.parse(text)
}

///|
async fn Trial::enroll(
  self : Trial,
  id : String,
  options~ : Array[String] = [],
) -> Unit {
  invoke(
    self.exe,
    self.db,
    [
      "create", id, "--key", "open", "--words", "Review", "--outcome", "Validated",
      "--scope", "Samples", "--criterion", "Verify", "--next", "Start", ..options,
    ],
  )
  |> ignore
  self.runner(["enable", id]) |> ignore
}

///|
async fn Trial::reply(self : Trial, json : Json) -> Unit {
  let event : Json = {
    "type": "item.completed",
    "item": { "type": "agent_message", "text": Json::string(json.stringify()) },
  }
  @fs.write_text(self.db + ".reply", event.stringify() + "\n")
}

///|
async fn Trial::once(self : Trial, outcome : String) -> Json {
  let response = self.runner(["once", "--wait", "--timeout", "15"])
  guard response is { "runner": String(s), .. } && s == outcome else {
    fail(response.stringify() + " expected " + outcome)
  }
  response
}

///|
let checked : Json = {
  "fact": "verified sample",
  "next": "done",
  "check": 1,
  "reference": "sample",
  "validation": "test",
  "status": "ready",
  "finish": true,
}

///|
async test "depletion waits without calls then a blocked branch yields to independent verification" {
  trial(t => {
    t.enroll("independent")
    t.enroll("blocked", options=["--priority", "urgent"])
    @fs.write_text(t.db + ".empty", "")
    t.once("deferred") |> ignore
    @fs.remove(t.db + ".empty")
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".calls"), "pick\n")
    t.clock(1300000L)
    t.reply({ "fact": "no signal", "next": "input", "status": "blocked" })
    assert_true(t.once("waiting") is { "id": "blocked", .. })
    t.reply(checked)
    assert_true(t.once("verified") is { "id": "independent", .. })
    assert_true(
      invoke(t.exe, t.db, ["show", "independent"])
      is { "mandate": { "status": "completed", "rounds": 1, .. }, .. },
    )
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\neffect\n")
    assert_true(
      t.runner(["status"])
      is { "attempts": [{ "usage": { "input_tokens": 10, .. }, .. }, ..], .. },
    )
  })
}

///|
async test "a manual waiting report on an ongoing mandate counts an intervention and calls no one" {
  trial(t => {
    t.enroll("index", options=["--mode", "ongoing"])
    t.clock(1010000L)
    invoke(t.exe, t.db, measured()) |> ignore
    let state = t.runner(["status"])
    // A wait as the agent's: no backoff, no exploration (docs/adr/0014).
    assert_true(
      state
      is {
        "plans": [
          {
            "interventions": 2,
            "awaits": String(what),
            "due_reason": String(why),
            ..
          },
        ],
        ..
      } &&
      !state.stringify().contains("due_ms") &&
      what.contains("the owner") &&
      why.contains("the owner reported a wait"),
      msg=state.stringify(),
    )
    t.clock(1070000L)
    t.once("idle") |> ignore
  })
}

///|
async test "no-ticket exploration backs off across rounds, insists on a review before another fix and never loops on it" {
  trial(t => {
    t.enroll("index", options=["--mode", "ongoing"])
    t.reply(checked)
    t.once("verified") |> ignore
    t.once("idle") |> ignore
    t.clock(1060000L)
    t.once("verified") |> ignore
    t.clock(1179999L)
    t.once("idle") |> ignore
    t.clock(1180000L)
    t.once("verified") |> ignore
    assert_true(
      t.runner(["status"])
      is { "plans": [{ "phase": "review", "stalls": 2, .. }], .. },
    )
    t.clock(1420000L)
    // A review names no wait: an await beside it is ignored, not refused.
    t.reply({
      "fact": "compared samples",
      "review": "same result twice",
      "hypothesis": "cache masks change",
      "experiment": "cold read",
      "falsifier": "same cold timing",
      "status": "ready",
      "next": "measure",
      "await": "owner",
    })
    t.once("reviewed") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("verified sample"))
    t.reply({
      "fact": "cold timing unchanged",
      "observation": "no effect",
      "unchanged": true,
      "status": "ready",
      "next": "new test",
    })
    t.once("unchanged") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("cold read"))
    // A review and its experiment that moved nothing are not run again
    // until something new arrives.
    t.clock(1900000L + 2L * 86400000L)
    t.once("idle") |> ignore
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "plans": [{ "due_reason": String(why), "wakes_on": String(_), .. }],
        ..
      } &&
      why.contains("changed nothing"),
      msg=state.stringify(),
    )
  })
}

///|
async fn Trial::held(self : Trial) -> String {
  self.enroll("index")
  self.reply(checked)
  @fs.write_text(self.db + ".hold", "")
  let id = queued_id(self.runner(["once"]))
  @async.with_timeout(10000, () => {
    while !@fs.exists(self.db + ".effects") {
      @async.sleep(10)
    }
  })
  id
}

///|
async test "simultaneous runners and loss after an effect never dispatch it twice" {
  trial(t => {
    let id = t.held()
    t.once("idle") |> ignore
    let store = jobs_store(t.db)
    defer store.close()
    let pid = store.read(tx => {
      tx.query("SELECT runner FROM jobs WHERE id=?", [Text(id)])[0].int(0)
    })
    @process.run("kill", ["-KILL", pid.to_string()]) |> ignore
    @fs.remove(t.db + ".hold")
    t.clock(1020000L)
    t.once("idle") |> ignore
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "attempts": [
          { "outcome": "uncertain", "external_pid": Number(_, ..), .. },
        ],
        ..
      },
      msg=state.stringify(),
    )
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n")
    t.runner(["resolve", "1"]) |> ignore
    assert_true(
      t.runner(["status"]) is { "plans": [{ "held": false, .. }], .. },
    )
  })
}

///|
async test "pause and redirect fence an in-flight answer" {
  trial(t => {
    let id = t.held()
    invoke(t.exe, t.db, action("pause", 1, "pause")) |> ignore
    invoke(t.exe, t.db, [
      "steer", "index", "--revision", "2", "--key", "redirect", "--words", "new",
      "--outcome", "new", "--scope", "local", "--criterion", "new", "--next", "new",
    ])
    |> ignore
    @fs.remove(t.db + ".hold")
    let (code, _, _) = run(
      ["--db", t.db, "job", "wait", id, "--timeout", "10"],
      exe=t.exe,
    )
    assert_eq(code, 0)
    t.once("idle") |> ignore
    assert_true(
      invoke(t.exe, t.db, ["show", "index"])
      is {
        "mandate": {
          "revision": 3,
          "status": "paused",
          "next": "new",
          "evidence": [],
          ..
        },
        ..
      },
    )
  })
}

///|
async test "start watches changes without idle probes and stop preserves enrollment" {
  trial(t => {
    let job = queued_id(t.runner(["start", "--jobs", "2"]))
    @async.with_timeout(5000, () => {
      while status(t.db, job) != "running" {
        @async.sleep(20)
      }
    })
    let second = queued_id(t.runner(["start"]))
    let (code, out, _) = run(
      ["--db", t.db, "job", "wait", second, "--timeout", "5"],
      exe=t.exe,
    )
    assert_eq(code, 0, msg=out)
    assert_true(@json.parse(out) is { "runner": "stopped", .. }, msg=out)
    assert_eq(status(t.db, job), "running")
    assert_false(@fs.exists(t.db + ".calls"))
    t.reply(checked)
    t.enroll("index")
    @async.with_timeout(10000, () => {
      while !(t.runner(["status"])
            is { "attempts": [{ "outcome": "verified", .. }], .. }) {
        @async.sleep(100)
      }
    })
    assert_true(
      t.runner(["stop"])
      is { "jobs": [], "plans": [{ "remaining": "unlimited", .. }], .. },
    )
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n")
    assert_eq(status(t.db, job), "canceled")
  })
}

///|
async test "performance comparisons keep pairs and flag inconsistent quality" {
  for
    (before, after, verdict) in [
      ("1", "2", "regression"),
      ("2", "1", "improvement"),
    ] {
    trial(t => {
      t.enroll("index")
      for i in 1..<=6 {
        let quality = if i == 6 { "changed" } else { "equal" }
        invoke(
          t.exe,
          t.db,
          [
            ..action("report", i, i.to_string()),
            "--fact",
            "paired",
            "--before",
            before,
            "--after",
            after,
            "--quality",
            quality,
            "--reference",
            "same sample",
            "--next",
            "repeat",
          ],
        )
        |> ignore
        let answer = t.runner(["compare", "index"])
        if i == 1 || i == 6 {
          assert_true(
            answer is { "verdict": "insufficient", .. },
            msg=answer.stringify(),
          )
        }
        if i == 5 {
          assert_true(
            answer is { "verdict": String(v), .. } && v == verdict,
            msg=answer.stringify(),
          )
        }
      }
    })
  }
}

///|
async test "missing limits, interactive reserve, deadline and spent budget prevent dispatch" {
  trial(t => {
    t.enroll("index", options=["--deadline", "1600"])
    // The interactive reserve is a finite mandate's.
    t.runner(["enable", "index", "--budget", "8", "--seconds", "120"]) |> ignore
    for value in ["null", "81"] {
      @fs.write_text(t.db + ".used", value)
      t.once("deferred") |> ignore
      t.clock(if value == "null" { 1300000L } else { 1600000L })
    }
    t.once("idle") |> ignore
    assert_false(@fs.exists(t.db + ".effects"))
    @fs.remove(t.db + ".used")
    t.enroll("limited")
    t.runner(["enable", "limited", "--budget", "1", "--seconds", "120"])
    |> ignore
    t.reply({ "fact": "step one", "next": "step two", "status": "ready" })
    t.once("progress") |> ignore
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n")
  })
}

///|
async test "a timed wait wakes once and an equal priority peer gets its turn" {
  trial(t => {
    t.enroll("a")
    t.enroll("b")
    t.reply({ "fact": "first step", "next": "step two", "status": "ready" })
    assert_true(t.once("progress") is { "id": "a", .. })
    t.reply({
      "fact": "settling",
      "next": "read sample",
      "status": "waiting",
      "wake_seconds": 5,
    })
    assert_true(t.once("waiting") is { "id": "b", .. })
    t.reply(checked)
    assert_true(t.once("verified") is { "id": "a", .. })
    t.clock(1004999L)
    t.once("idle") |> ignore
    t.clock(1005000L)
    assert_true(t.once("verified") is { "id": "b", .. })
    t.once("idle") |> ignore
  })
}

///|
async test "queue timing starts at enrollment and retains millisecond precision" {
  trial(t => {
    t.clock(1000123L)
    t.enroll("index")
    t.clock(1000199L)
    t.reply(checked)
    t.once("verified") |> ignore
    let answer = t.runner(["status"])
    assert_true(
      answer
      is {
        "totals": [{ "calls": 1, "wait_ms": 76, "end_to_end_ms": 76, .. }],
        ..
      },
      msg=answer.stringify(),
    )
  })
}

///|
async test "an overdue call is held for reconciliation" {
  trial(t => {
    t.enroll("index")
    t.runner(["enable", "index", "--budget", "8", "--seconds", "1"]) |> ignore
    t.reply(checked)
    @fs.write_text(t.db + ".hold", "")
    t.once("uncertain") |> ignore
    @fs.remove(t.db + ".hold")
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n")
  })
}

///|
async test "Codex terminal success and exit zero are both required before accepting evidence" {
  trial(t => {
    let results = []
    for
      i, (terminal, code) in [
        ("turn.failed", "1"),
        ("turn.completed", "7"),
        ("", "0"),
        ("turn.failed", "0"),
      ] {
      let id = i.to_string()
      t.enroll(id)
      t.reply(checked)
      if terminal != "" {
        let event : Json = { "type": Json::string(terminal) }
        @fs.write_text(t.db + ".reply", event.stringify() + "\n", append=true)
      }
      @fs.write_text(t.db + ".exit", code)
      let answer = t.runner(["once", "--wait", "--timeout", "10"])
      let state = invoke(t.exe, t.db, ["show", id])
      results.push(
        answer is { "runner": "uncertain", .. } &&
        state is { "mandate": { "revision": 1, "status": "ready", .. }, .. },
      )
    }
    assert_eq(results, [true, true, true, true])
    t.once("idle") |> ignore
    assert_eq(
      @fs.read_text(t.db + ".effects"),
      "effect\neffect\neffect\neffect\n",
    )
  })
}

///|
async test "Claude accepts only its own successful terminal result with exit zero" {
  trial(t => {
    @fs.write_text(t.db + ".claude", "")
    let results = []
    for
      i, (subtype, code) in [
        ("error_max_turns", "0"),
        ("success", "1"),
        ("success", "0"),
      ] {
      t.enroll(i.to_string())
      let event : Json = {
        "type": "result",
        "subtype": Json::string(subtype),
        "is_error": false,
        "result": Json::string(checked.stringify()),
      }
      @fs.write_text(t.db + ".reply", event.stringify() + "\n")
      @fs.write_text(t.db + ".exit", code)
      let answer = t.runner(["once", "--wait", "--timeout", "10"])
      results.push(answer is { "runner": "uncertain", .. })
    }
    assert_eq(results, [true, true, false])
    assert_true(
      invoke(t.exe, t.db, ["show", "2"])
      is { "mandate": { "status": "completed", .. }, .. },
    )
    t.once("idle") |> ignore
  })
}

///|
async test "the earliest deadline wins equal service ties in either name order" {
  trial(t => {
    t.reply(checked)
    for (early, other) in [("aaaa", "zzzz"), ("zzzz2", "aaaa2")] {
      t.enroll(other)
      t.enroll(early, options=["--deadline", "1060"])
      let won = t.once("verified")
      assert_true(
        won is { "id": String(id), .. } && id == early,
        msg=won.stringify(),
      )
      t.once("verified") |> ignore
    }
  })
}

///|
/// Stalls the initial direction `stalls` times on a timed wait, then steers
/// to a local sample with two criteria; answers the clock after the steer.
async fn Trial::steered(self : Trial, stalls : Int32) -> Int64 {
  self.enroll("index", options=["--mode", "ongoing"])
  let mut at = 1000000L
  self.reply({
    "fact": "export pending",
    "next": "wait for export",
    "status": "waiting",
    "unchanged": true,
    "wake_seconds": 21600,
  })
  for i in 0..<stalls {
    if i > 0 {
      at = at + 21600000L
      self.clock(at)
    }
    self.once("unchanged") |> ignore
  }
  guard self.runner(["status"]) is { "plans": [{ "remaining": left, .. }], .. } &&
    invoke(self.exe, self.db, ["show", "index"])
    is { "mandate": { "revision": Number(r, ..), .. }, .. } else {
    fail("not enrolled")
  }
  invoke(self.exe, self.db, [
    "steer",
    "index",
    "--revision",
    r.to_int().to_string(),
    "--key",
    "steer",
    "--words",
    "local",
    "--outcome",
    "sample validated",
    "--scope",
    "local sample",
    "--criterion",
    "sample passes",
    "--criterion",
    "sample repeats",
    "--next",
    "test sample",
  ])
  |> ignore
  let plan = self.runner(["status"])
  assert_true(
    plan
    is { "plans": [{ "phase": "act", "stalls": 0, "remaining": l, .. }], .. } &&
    l == left,
    msg=plan.stringify(),
  )
  at
}

///|
/// The first report on the new direction after `stalls` stalls: due in
/// `wake` ms from `at`, its plan `unblock`, held until then.
async fn Trial::due(self : Trial, at : Int64, wake : Int64) -> Unit {
  let plan = self.runner(["status"])
  assert_true(
    plan
    is {
      "plans": [{ "due_ms": String(due), "phase": "unblock", "stalls": s, .. }],
      ..
    } &&
    due == (at + wake).to_string() &&
    s is (0 | 1),
    msg=plan.stringify(),
  )
  self.clock(at + wake - 1L)
  self.once("idle") |> ignore
  self.clock(at + wake)
}

///|
async test "a steer away from a stalled direction claims and judges by the new direction" {
  for stalls in 0..<=2 {
    trial(t => {
      let at = t.steered(stalls)
      t.reply({
        "fact": "sample build queued",
        "next": "test sample",
        "status": "waiting",
        "unchanged": true,
        "wake_seconds": 10,
      })
      t.once("unchanged") |> ignore
      t.due(at, 10000L)
      t.reply({
        "fact": "sample passes",
        "next": "repeat later",
        "status": "waiting",
        "check": 1,
        "validation": "test",
        "reference": "sample",
        "wake_seconds": 3600,
      })
      t.once("waiting") |> ignore
      assert_true(@fs.read_text(t.db + ".prompt").contains("local sample"))
      let shown = invoke(t.exe, t.db, ["show", "index"])
      assert_true(
        shown is { "mandate": { "evidence": [_], .. }, .. },
        msg=shown.stringify(),
      )
      t.due(at + 10000L, 3600000L)
      t.reply({
        "fact": "sample repeats",
        "next": "done",
        "check": 2,
        "reference": "sample",
        "validation": "test",
        "status": "ready",
        "finish": true,
      })
      t.once("verified") |> ignore
    })
  }
}
