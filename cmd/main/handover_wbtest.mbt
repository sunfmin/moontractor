///|
/// Exploring mandate `id`'s first turn delivered to block:a's idle
/// conversation at 1000000 ms, its check waiting for the tool past 1.0.0,
/// then a runner job started that an older build drives, as one installed
/// before this binary goes on driving it (docs/adr/0019): its turn number.
async fn Trial::out_under_older(self : Trial, id : String) -> Int32 {
  let t = self
  t.explorer(id, follow=false)
  @fs.write_text(t.db + ".rex-state.block:a", "idle")
  @fs.write_text(t.db + ".tool-version", "1.0.0")
  guard t.once("delivered") is { "turn": Number(turn, ..), .. } else {
    fail("nothing delivered")
  }
  let job = queued_id(t.runner(["start"]))
  until(
    "the runner's build recorded",
    () => {
      t.runner(["status"])
      is { "jobs": [{ "job": String(j), "build": String(_), .. }], .. } &&
      j == job
    },
    () => @async.sleep(20),
  )
  t.sql("UPDATE runner_builds SET build='0.1.19' WHERE job=\{job}")
  turn.to_int()
}

///|
/// Answer turn `turn` of `id` from its origin with `report`: what the
/// answering binary said.
async fn Trial::answer_with(
  self : Trial,
  id : String,
  turn : Int32,
  report : Json,
  exit~ : Int32 = 0,
) -> Json {
  self.from(
    self.origin_env(id),
    [
      "runner",
      "answer",
      id,
      "--turn",
      turn.to_string(),
      "--report",
      report.stringify(),
    ],
    exit~,
  )
}

///|
/// The outcome status shows for turn `turn`.
async fn Trial::outcome(self : Trial, turn : Int32) -> String {
  guard self.runner(["status"]) is { "attempts": Array(rows), .. } else {
    fail("no attempts")
  }
  for r in rows {
    if r is { "turn": Number(n, ..), "outcome": String(o), .. } &&
      n.to_int() == turn {
      return o
    }
  }
  fail("no turn \{turn}")
}

///|
/// The answer to turn `turn`, given while an older build's runner drives
/// the job: kept, unapplied, the owner's restart named, until this build
/// drives it; then applied once by the first pass.
async fn Trial::held_then_applied(
  self : Trial,
  id : String,
  turn : Int32,
  report : Json,
) -> Unit {
  let t = self
  let said = t.answer_with(id, turn, report)
  assert_true(
    said is { "runner": "held", "next": String(next), .. } &&
    next.contains("0.1.19") &&
    next.contains("runner stop, then moontractor runner start"),
    msg=said.stringify(),
  )
  // The older build's runner never applies it.
  @async.sleep(300)
  assert_eq(t.outcome(turn), "held")
  let state = t.runner(["status"])
  assert_true(
    state is { "upgrade": { "why": String(why), .. }, .. } &&
    why.contains("the answer to turn \{turn} of `\{id}` waits for it"),
    msg=state.stringify(),
  )
  // Received once.
  t.answer_with(id, turn, report, exit=20) |> ignore
  // The owner's restart: this build drives it, and applies it once.
  t.runner(["stop"]) |> ignore
  t.once("unchanged") |> ignore
  assert_true(t.outcome(turn) != "held")
  let history = invoke(t.exe, t.db, ["history", id]).stringify()
  assert_eq(history.split(nothing_fact).count(), 2, msg=history)
}

///|
let nothing_fact : String = "disk I/O of a status read: nothing wasted"

///|
async test "an answer naming a lead, taken while an older build drives the runner, is applied once after the restart: the lead waits for a busy block, then is named once, and the installation wakes once" {
  trial(t => {
    let t = t.with_tool()
    let lead = "whether a cold start is as slow, since only a warm one was timed"
    let turn = t.out_under_older("held")
    let report = merged(nothing, {
      "await": "installed:tool>1.0.0",
      "lead": Json::string(lead),
    })
    t.held_then_applied("held", turn, report)
    assert_eq(t.due_at("held"), 1900000L)
    assert_true(
      t.plan("held")
      is {
        "await_named": "installed:tool>1.0.0",
        "due_reason": String(why),
        ..
      } &&
      why.contains(lead),
      msg=t.plan("held").stringify(),
    )
    // Busy: nothing speculative is typed.
    @fs.write_text(t.db + ".rex-state.block:a", "working")
    t.clock(1900000L)
    t.once("deferred") |> ignore
    assert_eq(t.messages(), 1)
    // Idle: the lead, once.
    @fs.write_text(t.db + ".rex-state.block:a", "idle")
    t.clock(2200000L)
    t.reply(merged(nothing, { "fact": "a cold start is as fast" }))
    t.once("unchanged") |> ignore
    assert_eq(t.naming("the lead you named"), 1)
    assert_eq(t.naming("cold start is as slow"), 1)
    assert_eq(t.messages(), 2)
    // The installation, once.
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.told_once(2260000L)
    assert_eq(t.messages(), 3)
  })
}

///|
async test "an answer naming no lead, taken while an older build drives the runner, is applied once after the restart and types nothing until the installation, once" {
  for state in ["working", "idle"] {
    trial(t => {
      let t = t.with_tool()
      let turn = t.out_under_older("quiet")
      t.held_then_applied(
        "quiet",
        turn,
        merged(nothing, { "await": "installed:tool>1.0.0" }),
      )
      @fs.write_text(t.db + ".rex-state.block:a", state)
      t.quiet_until(1300000L, 1000000L + 2L * 3600000L)
      assert_eq(t.messages(), 1)
      assert_eq(t.reviewers(), 0)
      @fs.write_text(t.db + ".rex-state.block:a", "idle")
      @fs.write_text(t.db + ".tool-version", "1.1.0")
      t.told_once(1000000L + 2L * 3600000L + 60000L)
      assert_eq(t.messages(), 2)
    })
  }
}
