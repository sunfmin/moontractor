///|
let conflicting : Json = {
  "failed": "failed on sample",
  "fact": "same check failed",
  "check": 1,
  "validation": "test",
  "reference": "fixture",
  "status": "ready",
  "next": "repeat sample",
  "finish": true,
}

///|
async test "failure defeats an agent attestation until a later successful check" {
  trial(t => {
    t.enroll("index", options=["--criterion", "Inspect fixture"])
    t.reply(conflicting)
    t.once("unchanged") |> ignore
    let state = invoke(t.exe, t.db, ["show", "index"])
    assert_true(
      state
      is {
        "mandate": {
          "status": "ready",
          "rounds": 0,
          "evidence": [],
          "findings": { "failed": "failed on sample", .. },
          ..
        },
        ..
      },
      msg=state.stringify(),
    )
    t.once("idle") |> ignore
    t.clock(1120000L)
    t.reply({
      "fact": "inspected fixture",
      "check": 2,
      "validation": "observation",
      "reference": "fixture",
      "next": "rerun",
      "status": "ready",
      "finish": true,
    })
    t.once("progress") |> ignore
    assert_true(
      invoke(t.exe, t.db, ["show", "index"])
      is { "mandate": { "missing": ["Verify"], .. }, .. },
    )
    t.reply(checked)
    t.once("verified") |> ignore
    assert_true(
      invoke(t.exe, t.db, ["show", "index"])
      is { "mandate": { "status": "completed", "rounds": 1, .. }, .. },
    )
  })
}

///|
async test "a failed recheck retires earlier evidence and repeated failures require review" {
  trial(t => {
    t.enroll("index")
    t.reply({
      "fact": "first sample passed",
      "next": "repeat",
      "status": "ready",
      "check": 1,
      "validation": "test",
      "reference": "first",
    })
    t.once("progress") |> ignore
    t.reply(conflicting)
    t.once("unchanged") |> ignore
    t.clock(1120000L)
    t.once("unchanged") |> ignore
    assert_true(
      t.runner(["status"])
      is {
        "plans": [{ "phase": "review", "brief": { "evidence": [], .. }, .. }],
        ..
      },
    )
    t.clock(1360000L)
    t.once("rejected") |> ignore
    t.clock(2360000L)
    t.once("idle") |> ignore
  })
}
