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
/// The file of a new store, migrated, made once per test run: each of the
/// migrations is a transaction synced to disk, and all of them, for every
/// trial, would hold up every other test of the process.
let new_store : @async.Lazy[Bytes] = @async.Lazy(() => {
  @scratch.with_dir("new-store", async fn(root) {
    let db = "\{root}/moontractor.db"
    // Closed, its last connection leaves it whole in the one file.
    hold_clock(db, 1000000L)
    @fs.read_binary(db)
  })
})

///|
async fn trial(body : async (Trial) -> Unit) -> Unit {
  with_store(db => {
    @fs.write_binary(db, new_store.wait())
    let here = @env.current_dir().unwrap()
    let t : Trial = {
      db,
      exe: binary(),
      path: here + "/tests/standins:" + here + "/tests/tripwires:/bin:/usr/bin",
    }
    body(t)
    // No engine, headless or not, is ever started but a reviewer in Rex
    // (docs/adr/0015): the tripwires and the codex stand-in keep each.
    let launches = t.db + ".launches"
    assert_false(
      @fs.exists(launches),
      msg=if @fs.exists(launches) { @fs.read_text(launches) } else { "" },
    )
  })
}

///|
/// A trial of its own for each of `cases`, up to four at once, so a test of
/// several long simulations does not take their sum.
async fn[C] trials(cases : Array[C], body : async (Trial, C) -> Unit) -> Unit {
  @async.all(
    cases.map(case => () => trial(t => body(t, case))),
    max_concurrency=4,
  )
  |> ignore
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
    extra_env=outside_rex({ "PATH": self.path, "TRIAL": self.db }),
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
  // Made by the conversation every wake of it goes to (docs/adr/0015).
  self.conversation("block:main", "thread-main")
  self.from(
    self.in_rex("block:main", "thread-main"),
    [
      "mandate", "create", id, "--key", "open", "--words", "Review", "--outcome",
      "Validated", "--scope", "Samples", "--criterion", "Verify", "--next", "Start",
      ..options,
    ],
  )
  |> ignore
  self.runner(["enable", id]) |> ignore
}

///|
/// Mandate `id`, created outside Rex, with no origin, and enrolled.
async fn Trial::enroll_outside(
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
/// The report the conversation sends for each turn delivered to it, and a
/// reviewer for each review, until another is set.
async fn Trial::reply(self : Trial, json : Json) -> Unit {
  @fs.write_text(self.db + ".reply", json.stringify())
  @fs.write_text(self.db + ".review-reply", json.stringify())
}

///|
/// A turn a model took, a line each in `.effects`: one answered in its
/// origin, or a reviewer's.
async fn Trial::effect(self : Trial) -> Unit {
  @fs.write_text(self.db + ".effects", "effect\n", append=true)
}

///|
/// The environment of the conversation bound to mandate `id`.
async fn Trial::origin_env(self : Trial, id : String) -> Map[String, String] {
  guard self.runner(["status"]) is { "origins": Array(origins), .. } else {
    fail("no origins")
  }
  for o in origins {
    if o
      is {
        "id": String(i),
        "state": "bound",
        "block": String(block),
        "conversation": String(thread),
        "engine": String(engine),
        ..
      } &&
      i == id {
      return self.in_rex(
        block.to_string(),
        thread.to_string(),
        engine=engine.to_string(),
      )
    }
  }
  fail("no origin of \{id}")
}

///|
/// Answer turn `turn` of mandate `id`, delivered to its origin, there, with
/// the report `reply` set, as its conversation would: it reads the turn's
/// details, kept with the message in `.prompt`, and sends its report. The
/// next pass applies it.
async fn Trial::answer_turn(self : Trial, id : String, turn : Int32) -> Unit {
  let env = self.origin_env(id)
  let details = self.from(env, [
    "runner",
    "turn",
    id,
    "--turn",
    turn.to_string(),
    "--issues",
  ])
  let thread = [
      "CODEX_THREAD_ID", "CLAUDE_CODE_SESSION_ID", "ANTIGRAVITY_CONVERSATION_ID",
    ]
    .iter()
    .filter_map(name => env.get(name).filter(v => v != ""))
    .head()
    .unwrap()
  @fs.write_text(
    self.db + ".prompt",
    self.queued(thread).last().unwrap() + "\n" + details.stringify(),
  )
  self.from(env, [
    "runner",
    "answer",
    id,
    "--turn",
    turn.to_string(),
    "--report",
    @fs.read_text(self.db + ".reply"),
  ])
  |> ignore
  self.effect()
}

///|
/// Deliver mandate `id`'s due turn and answer it there with `reply`: the
/// next pass applies it.
async fn Trial::answer_due(self : Trial, id : String) -> Unit {
  guard self.pass() is { "runner": "delivered", "turn": Number(n, ..), .. } else {
    fail("nothing delivered")
  }
  self.answer_turn(id, n.to_int())
}

///|
/// One pass that ends as `outcome`. A turn delivered to an origin is
/// answered there with the report `reply` set, as its conversation would,
/// and a review's reviewer answers in its Rex terminal; the pass after
/// applies it. What each read is kept in `.prompt`. Asked for `delivered`
/// or `reviewing`, the pass as it answers.
async fn Trial::once(self : Trial, outcome : String) -> Json {
  let mut response = self.pass()
  let replied = self.db + ".reply"
  if outcome != "delivered" && outcome != "reviewing" {
    match response {
      { "runner": "delivered", "turn": Number(n, ..), "id": String(id), .. } if @fs.exists(
          replied,
        ) => {
        self.answer_turn(id.to_string(), n.to_int())
        response = self.pass()
      }
      { "runner": "reviewing", .. } => {
        self.effect()
        let prompts = @fs.read_text(self.db + ".review-prompts")
          .split("\n-- reviewed --\n")
          .filter(p => p != "")
          .map(p => p.to_owned())
          .collect()
        if prompts.last() is Some(p) {
          @fs.write_text(self.db + ".prompt", p)
        }
        response = self.pass()
      }
      _ => ()
    }
  }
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
async test "a blocked branch yields to independent verification" {
  trial(t => {
    t.enroll("independent")
    t.enroll("blocked", options=["--priority", "urgent"])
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
    // Not exploring, as every enrollment from before (docs/adr/0020).
    t.runner(["explore", "index", "--off"]) |> ignore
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
/// A pass of mandate `index` held in its delivery: the queue call to its
/// conversation not yet returned. Answers the pass's job.
async fn Trial::held(self : Trial) -> String {
  self.enroll("index")
  self.reply(checked)
  @fs.write_text(self.db + ".deliver-hang", "")
  let id = queued_id(self.runner(["once"]))
  @async.with_timeout(10000, () => {
    while !@fs.exists(self.db + ".deliver-calls") {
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
    // Its message reaches the conversation after the runner is gone.
    @fs.remove(t.db + ".deliver-hang")
    @async.with_timeout(10000, () => {
      while t.queued("thread-main").is_empty() {
        @async.sleep(10)
      }
    })
    t.clock(1020000L)
    t.once("idle") |> ignore
    let state = t.runner(["status"])
    assert_true(
      state is { "attempts": [{ "outcome": "uncertain", .. }], .. },
      msg=state.stringify(),
    )
    assert_eq(t.queued("thread-main").length(), 1)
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
    @fs.remove(t.db + ".deliver-hang")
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
    t.enroll("index")
    @async.with_timeout(10000, () => {
      while t.queued("thread-main").is_empty() {
        @async.sleep(100)
      }
    })
    t.reply_to(
      t.origin_env("index"),
      "index",
      t.queued("thread-main")[0],
      checked,
    )
    |> ignore
    t.effect()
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
async test "a deadline and a spent budget prevent dispatch" {
  trial(t => {
    t.enroll("index", options=["--deadline", "1600"])
    t.clock(1600000L)
    t.once("idle") |> ignore
    assert_false(@fs.exists(t.db + ".effects"))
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
        "totals": [{ "verified": 1, "wait_ms": 76, "end_to_end_ms": 76, .. }],
        ..
      },
      msg=answer.stringify(),
    )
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

///|
/// The runner of job `id` in the store at `db`, once it runs it: its pid.
async fn runner_pid(db : String, id : String) -> Int32 {
  let pid = Ref(0)
  until(
    "job \{id} run by a runner",
    async fn() {
      let store = jobs_store(db)
      defer store.close()
      pid.val = store.read(tx => {
        tx.query("SELECT coalesce(runner, 0) FROM jobs WHERE id = ?", [Text(id)])[0].int(
          0,
        )
      })
      pid.val > 1
    },
    async fn() { @async.sleep(20) },
  )
  pid.val
}

///|
/// Whether the process `pid` is there to signal.
async fn alive(pid : Int32) -> Bool {
  @process.run("kill", ["-0", pid.to_string()], stderr=Discard, accepted_exit_code=_ => {
    true
  }).exit_code ==
  0
}

///|
async test "a runner started by a caller that kills its own process group outlives it, in a session of its own, until stopped" {
  trial(t => {
    // An agent's tool command (issue #48): `runner start` run in a process
    // group of its own, which is killed whole as the command ends.
    let out = t.db + ".start"
    @process.run(
      "perl",
      [
        "-e",
        "setpgrp(0, 0); open STDOUT, '>', shift; system(@ARGV); kill 'KILL', -$$",
        out,
        t.exe,
        "--db",
        t.db,
        "runner",
        "start",
      ],
      extra_env=outside_rex({ "PATH": t.path, "TRIAL": t.db }),
      stdin=Empty,
      stdout=Discard,
      stderr=Discard,
      accepted_exit_code=_ => true,
    )
    |> ignore
    let job = queued_id(@json.parse(@fs.read_text(out)))
    let pid = runner_pid(t.db, job)
    // Its runner leads a session of its own, with no terminal: the group's
    // kill missed it, and no terminal's hangup reaches it.
    let ps = @process.run(
      "ps",
      ["-o", "pgid=,tty=", "-p", pid.to_string()],
      stdout=Collect,
      accepted_exit_code=_ => true,
    )
    let fields = ps
      .stdout_text()
      .trim()
      .split(" ")
      .filter(f => f != "")
      .to_array()
    assert_true(
      fields is [group, "?" | "??"] && group == pid.to_string(),
      msg="runner \{pid}: \{ps.stdout_text()}",
    )
    assert_eq(status(t.db, job), "running")
    // Stopped, it ends, and nothing of it is left.
    t.runner(["stop"]) |> ignore
    until("runner \{pid} gone", async fn() { !alive(pid) }, async fn() {
      @async.sleep(20)
    })
    assert_eq(status(t.db, job), "canceled")
  })
}
