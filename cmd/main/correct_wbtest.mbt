///|
/// A waiting report that gives `after` alone, as installed 0.1.5 saw.
let after_alone : Json = {
  "fact": "timed the cold read",
  "next": "compare with the old build",
  "status": "waiting",
  "after": "2.5",
}

///|
async test "a report with after alone gets one precise correction in the same conversation" {
  trial(t => {
    t.enroll("index")
    t.reply(after_alone)
    let refused = t.once("rejected")
    assert_true(
      refused is { "refused": String(why), .. } && why.contains("both timings"),
      msg=refused.stringify(),
    )
    let state = t.runner(["status"])
    assert_true(
      state
      is { "plans": [{ "phase": "correct", "due_ms": "1000000", .. }], .. },
      msg=state.stringify(),
    )
    t.reply({
      "fact": "timed the cold read: 3.1 s before, 2.5 s after",
      "next": "compare with the old build",
      "status": "waiting",
      "before": "3.1",
      "after": "2.5",
      "reference": "cold read",
    })
    t.once("waiting") |> ignore
    let delta = @fs.read_text(t.db + ".prompt")
    assert_true(delta.contains("both timings"), msg=delta)
    assert_true(delta.contains("\"refused\""), msg=delta)
    // Both in the conversation that created it.
    assert_eq(t.queued("thread-main").length(), 2)
    assert_true(
      invoke(t.exe, t.db, ["show", "index"])
      is { "mandate": { "findings": { "before_seconds": 3.1, .. }, .. }, .. },
    )
    // Told once: the next turn's delta carries no correction.
    t.clock(1060000L)
    t.once("idle") |> ignore
    assert_eq(t.calls(), 2)
  })
}

///|
async test "a correction refused again waits visibly until a later signal resumes it" {
  trial(t => {
    t.enroll("index")
    t.reply(after_alone)
    t.once("rejected") |> ignore
    t.once("rejected") |> ignore
    t.clock(1000000L + 2L * 86400000L)
    t.once("idle") |> ignore
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "plans": [
          {
            "due_reason": String(why),
            "wakes_on": String(how),
            "phase": "correct",
            ..
          },
        ],
        ..
      } &&
      why.contains("refused too") &&
      why.contains("both timings") &&
      how.contains("report or steer"),
      msg=state.stringify(),
    )
    assert_false(state.stringify().contains("due_ms"), msg=state.stringify())
    // The owner's own report wakes it, with no repair of the store.
    invoke(t.exe, t.db, [
      "report", "index", "--key", "owner", "--revision", "1", "--fact", "the old build is gone",
      "--next", "time the new build alone", "--status", "ready",
    ])
    |> ignore
    t.reply({ "fact": "timed alone", "next": "verify", "status": "ready" })
    t.once("progress") |> ignore
    assert_eq(t.calls(), 3)
  })
}

///|
async test "a waiting report that asks to finish is told why and finishes when ready" {
  trial(t => {
    t.enroll("index")
    t.reply({
      "fact": "sample verified",
      "next": "done",
      "status": "waiting",
      "check": 1,
      "validation": "test",
      "reference": "sample",
      "finish": true,
    })
    t.once("waiting") |> ignore
    assert_true(
      invoke(t.exe, t.db, ["show", "index"])
      is { "mandate": { "status": "waiting", "evidence": [_], .. }, .. },
    )
    t.reply(checked)
    t.once("verified") |> ignore
    let delta = @fs.read_text(t.db + ".prompt")
    assert_true(delta.contains("finish was refused"), msg=delta)
    assert_true(
      invoke(t.exe, t.db, ["show", "index"])
      is { "mandate": { "status": "completed", .. }, .. },
    )
    assert_eq(t.calls(), 2)
  })
}
