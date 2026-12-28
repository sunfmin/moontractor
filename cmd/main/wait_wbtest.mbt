///|
async test "a proactive mandate's manual wait tells its reporter only the owner can wake it and how to go on" {
  crew_trial(t => {
    t.enroll("index", options=["--mode", "ongoing", "--criterion", "Measure X"])
    let here = t.in_rex("block:main", "thread-main")
    let report = [
      "mandate", "report", "index", "--key", "sample", "--revision", "1", "--check",
      "2", "--validation", "observation", "--reference", "https://example.org/result",
      "--status", "waiting", "--fact", "observed X", "--next", "the next direction: measure X",
      "--json",
    ]
    assert_true(
      t.from(here, [..report, "--dry-run"])
      is { "wake": { "preview": true, "fix": String(_), .. }, .. },
    )
    assert_eq(t.revision("index"), "1")
    let answer = t.from(here, report)
    let plan = t.plan("index")
    guard plan
      is {
        "brief": { "revision": 2, "status": "waiting", .. },
        "explore": true,
        "exploration": { "policy": "proactive", .. },
        "awaits": String(what),
        "due_reason": String(why),
        "wakes_on": String(how),
        ..
      } &&
      what.contains("nothing it follows can end this wait") &&
      !(plan is { "due_ms": _, .. }) else {
      fail(plan.stringify())
    }
    assert_true(
      answer
      is {
        "changed": true,
        "stale": false,
        "wake": {
          "preview": false,
          "awaits": String(awaits),
          "due_reason": String(reason),
          "wakes_on": String(wakes),
          "fix": String(fix),
          ..
        },
        ..
      } &&
      awaits == what &&
      reason == why &&
      wakes == how &&
      fix.contains("--status ready") &&
      fix.contains("--revision 2"),
      msg=answer.stringify(),
    )
    let again = t.from(here, report)
    assert_true(
      again is { "changed": false, "wake": { "fix": String(_), .. }, .. } &&
      !(again is { "undo": _, .. }) &&
      !(again is { "irreversible": _, .. }),
      msg=again.stringify(),
    )
    t.clock(1000000L + 3L * 3600000L)
    t.once("idle") |> ignore
    let ready = t.from(here, [
      "mandate", "report", "index", "--key", "resume", "--revision", "2", "--status",
      "ready", "--fact", "sample available", "--next", "measure X",
    ])
    assert_false(ready is { "wake": _, .. })
    assert_false(t.from(here, report) is { "wake": _, .. })
    let stale = invoke(t.exe, t.db, [
      "report", "index", "--revision", "2", "--key", "old", "--status", "waiting",
      "--fact", "no sample", "--next", "observe",
    ])
    assert_true(stale is { "stale": true, .. } && !(stale is { "wake": _, .. }))
    t.once("delivered") |> ignore
    // Ready work waits for nothing.
    let going = t.reply_to(here, "index", t.queued("thread-main")[0], {
      "fact": "measured X",
      "next": "measure Y",
      "status": "ready",
    })
    assert_true(
      going is { "runner": "answered", .. } && !(going is { "wake": _, .. }),
      msg=going.stringify(),
    )
  })
}

///|
/// The receipt comes before the pass that applies the answer. Compare it
/// with that pass's plan at the same simulated time.
async fn Trial::answer_wait(self : Trial, more : Map[String, Json]) -> Json {
  self.once("delivered") |> ignore
  let here = self.in_rex("block:main", "thread-main")
  let report = merged(
    { "status": "blocked", "fact": "missing sample", "next": "verify it" },
    more,
  )
  let message = self.queued("thread-main")[0]
  let answer = self.reply_to(here, "index", message, report)
  guard answer is { "runner": "answered", "wake": Object(wake), .. } &&
    wake.get("preview") is Some(True) else {
    fail(answer.stringify())
  }
  assert_eq(self.revision("index"), "1")
  assert_eq(self.rows("SELECT outcome FROM attempts"), "answered\n")
  self.once("waiting") |> ignore
  assert_eq(self.revision("index"), "2")
  guard self.plan("index") is Object(plan) else { fail("missing plan") }
  for
    key in [
      "due_reason", "due_ms", "gathered_ms", "awaits", "wakes_on", "hold", "fix",
    ] {
    assert_eq(wake.get(key), plan.get(key), msg=answer.stringify())
  }
  Json::object(wake)
}

///|
async test "runner answer previews a deliberate wait for the owner and the option to go on" {
  crew_trial(t => {
    t.enroll("index")
    let wake = t.answer_wait({ "await": "owner" })
    assert_true(
      wake is { "awaits": String(what), "fix": String(fix), .. } &&
      what.contains("nothing it follows can end this wait") &&
      fix.contains("--status ready"),
      msg=wake.stringify(),
    )
    t.clock(1000000L + 24L * HOUR)
    t.once("idle") |> ignore
  })
}

///|
async test "both reports name the crew that can end an owner wait" {
  crew_trial(t => {
    t.enroll("index")
    t.briefing([
      "follow", "index", "--source", "crew:Test crew", "--revision", "1",
    ])
    |> ignore
    let wake = t.answer_wait({ "await": "owner" })
    let answer = invoke(t.exe, t.db, [
      "report", "index", "--revision", "2", "--key", "blocked", "--status", "blocked",
      "--fact", "still waiting", "--next", "verify",
    ])
    guard answer is { "wake": manual, .. } else { fail(answer.stringify()) }
    for w in [wake, manual] {
      assert_true(
        w is { "awaits": String(what), .. } &&
        what.contains("report from crew:Test crew") &&
        !(w is { "fix": _, .. }),
        msg=w.stringify(),
      )
    }
    t.crew_change("c1", "Test crew")
    t.crew("done", "sample uploaded")
    t.once("delivered") |> ignore
  })
}

///|
async test "runner answer shows the effective timer beside an awaited owner" {
  crew_trial(t => {
    t.enroll("index", options=["--mode", "ongoing"])
    let wake = t.answer_wait({
      "await": "owner",
      "wake_seconds": 900,
      "not_before": true,
    })
    assert_true(
      wake is { "due_ms": "1900000", "hold": true, .. } &&
      !(wake is { "fix": _, .. }) &&
      !wake.stringify().contains("nothing it follows"),
      msg=wake.stringify(),
    )
    t.clock(1899999L)
    t.once("idle") |> ignore
    t.clock(1900000L)
    t.once("delivered") |> ignore
  })
}

///|
async test "an installation still wakes a wait with no followed source after a manual report" {
  crew_trial(t => {
    t.enroll("index")
    let wake = t.answer_wait({ "await": "installed:tool>=1.2" })
    let answer = invoke(t.exe, t.db, measured(revision=2))
    guard answer is { "wake": manual, .. } else { fail(answer.stringify()) }
    for w in [wake, manual] {
      assert_true(
        w is { "awaits": String(what), .. } &&
        what.contains("tool>=1.2") &&
        !(w is { "fix": _, .. }) &&
        !w.stringify().contains("no evidence can wake it"),
        msg=w.stringify(),
      )
    }
  })
}

///|
async test "runner answer accounts for a grounded question while the check waits for the owner" {
  crew_trial(t => {
    t.enroll("index", options=["--mode", "ongoing"])
    let wake = t.answer_wait({ "await": "owner" })
    assert_true(
      wake is { "due_ms": "2800000", "due_reason": String(why), .. } &&
      why.contains("a question") &&
      !(wake is { "fix": _, .. }),
      msg=wake.stringify(),
    )
  })
}

///|
async test "an unenrolled, notify-only, paused or stopped mandate gets no owner-only warning" {
  crew_trial(t => {
    t.conversation("block:a", "thread-a")
    t.from(t.in_rex("block:a", "thread-a"), research("index")) |> ignore
    assert_false(invoke(t.exe, t.db, measured()) is { "wake": _, .. })
    t.runner(["enable", "index"]) |> ignore
    invoke(t.exe, t.db, [
      "steer", "index", "--revision", "2", "--key", "manual", "--notify-only", "--words",
      "read", "--scope", "here", "--outcome", "inform", "--criterion", "measure",
      "--next", "observe",
    ])
    |> ignore
    let report = [
      "report", "index", "--revision", "3", "--key", "observe", "--status", "waiting",
      "--fact", "no sample", "--next", "observe",
    ]
    assert_false(
      invoke(t.exe, t.db, report) is { "wake": { "fix": _, .. }, .. },
    )
    for i, next in ["pause", "stop"] {
      invoke(t.exe, t.db, action(next, 4 + i, next)) |> ignore
      let answer = invoke(t.exe, t.db, report)
      assert_false(answer is { "wake": { "fix": _, .. }, .. })
    }
  })
}
