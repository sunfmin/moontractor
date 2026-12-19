///|
/// An exploring mandate `id`, as installed: its check waits for the tool
/// past 1.0.0, which is at 1.0.0, its block `state` (working or idle). Its
/// first turn's report, unchanged, names `lead` unless it is empty, and is
/// answered at 1000000 ms. It explores under `policy`.
async fn Trial::installed_waiter(
  self : Trial,
  id : String,
  lead~ : String = "",
  state~ : String = "idle",
  policy~ : String = "evidence",
) -> Unit {
  self.explorer(id, follow=false, policy~)
  @fs.write_text(self.db + ".rex-state.block:a", state)
  @fs.write_text(self.db + ".tool-version", "1.0.0")
  let first = merged(nothing, { "await": "installed:tool>1.0.0" })
  self.reply(
    if lead == "" {
      first
    } else {
      merged(first, { "lead": Json::string(lead) })
    },
  )
  self.once("unchanged") |> ignore
}

///|
/// The messages typed into block:a's conversation that name `text`.
async fn Trial::naming(self : Trial, text : String) -> Int32 {
  self.queued("thread-a").filter(m => m.contains(text)).length()
}

///|
/// Passes every 15 minutes from `from` ms to `to` ms, each idle: anything
/// due meanwhile would run at the next.
async fn Trial::quiet_until(self : Trial, from : Int64, to : Int64) -> Unit {
  let mut at = from
  while at <= to {
    self.clock(at)
    self.once("idle") |> ignore
    at = at + 900000L
  }
}

///|
/// The turn due at `at` ms verifies the tool that came: it is told the
/// version once, and passes replayed then and for 4 hours after repeat
/// nothing and spin nothing.
async fn Trial::told_once(self : Trial, at : Int64) -> Unit {
  self.clock(at)
  self.reply({
    "fact": "tool 1.1.0 verified: the fix holds",
    "next": "watch for a regression",
    "status": "waiting",
  })
  self.once("waiting") |> ignore
  assert_eq(self.naming("This host now has tool 1.1.0"), 1)
  let told = self.messages()
  for _ in 0..<3 {
    self.once("idle") |> ignore
  }
  self.quiet_until(at + 300000L, at + 4L * 3600000L)
  assert_eq(self.messages(), told)
  assert_eq(self.naming("tool 1.1.0"), 1)
  assert_eq(self.reviewers(), 0)
}

///|
async test "four hours with no lead deliver nothing and call no model, in a working block and in an idle one" {
  for state in ["working", "idle"] {
    trial(t => {
      let t = t.with_tool()
      t.installed_waiter("quiet", state~)
      t.quiet_until(1300000L, 1000000L + 4L * 3600000L)
      assert_eq(t.messages(), 1)
      assert_eq(t.reviewers(), 0)
      assert_false(@fs.exists(t.db + ".launches"))
      assert_true(
        t.plan("quiet")
        is { "awaits": String(what), "await_named": "installed:tool>1.0.0", .. } &&
        what.contains("last seen: tool 1.0.0") &&
        !t.plan("quiet").stringify().contains("due_ms"),
        msg=t.plan("quiet").stringify(),
      )
    })
  }
}

///|
async test "a lead the agent names runs once, waits while its block is busy, and says what and why" {
  trial(t => {
    let t = t.with_tool()
    let lead = "whether a cold start is as slow, since only a warm one was timed"
    t.installed_waiter("lead", lead~, state="working")
    assert_eq(t.due_at("lead"), 1900000L)
    // Busy with other work: nothing typed, and it looks again later.
    t.clock(1900000L)
    let out = t.once("deferred")
    assert_true(
      out is { "deferred": "its block is busy", .. },
      msg=out.stringify(),
    )
    assert_eq(t.messages(), 1)
    assert_eq(t.due_at("lead"), 2200000L)
    // Free: the lead, as the agent named it, once.
    @fs.write_text(t.db + ".rex-state.block:a", "idle")
    t.clock(2200000L)
    t.reply(merged(nothing, { "fact": "a cold start is as fast" }))
    t.once("unchanged") |> ignore
    assert_eq(t.naming("the lead you named"), 1)
    assert_eq(t.naming("cold start is as slow"), 1)
    // Its check kept its await; no lead named: nothing more.
    t.quiet_until(2500000L, 2200000L + 4L * 3600000L)
    assert_eq(t.messages(), 2)
    assert_true(
      t.plan("lead") is { "await_named": "installed:tool>1.0.0", .. },
      msg=t.plan("lead").stringify(),
    )
  })
}

///|
/// The answer to the exploration outstanding when the tool came: unchanged,
/// waiting, and, with `restated`, naming its await again.
fn unchanged_answer(restated : Bool) -> Json {
  if restated {
    merged(nothing, { "await": "installed:tool>1.0.0" })
  } else {
    nothing
  }
}

///|
async test "an installation seen while an exploration awaits its answer is told once when the origin is free, whether or not the answer names the await again" {
  for restated in [false, true] {
    trial(t => {
      let t = t.with_tool()
      t.installed_waiter("came", lead="the store's size")
      t.clock(1900000L)
      let out = t.once("delivered")
      guard out is { "turn": Number(turn, ..), .. } else {
        fail(out.stringify())
      }
      // Seen while the exploration is out: nothing typed meanwhile.
      @fs.write_text(t.db + ".tool-version", "1.1.0")
      t.clock(1960000L)
      t.once("idle") |> ignore
      t.clock(1961000L)
      t.once("idle") |> ignore
      assert_eq(t.messages(), 2)
      // Answered after a restart, unchanged: the wake is kept, due now.
      t.reply(unchanged_answer(restated))
      t.answer_turn("came", turn.to_int())
      t.clock(2025000L)
      t.once("unchanged") |> ignore
      assert_true(
        t.plan("came")
        is {
          "phase": "unblock",
          "due_ms": String(due),
          "due_reason": String(why),
          ..
        } &&
        due == "2025000" &&
        why.contains("tool 1.1.0"),
        msg=t.plan("came").stringify(),
      )
      // The next turn names the version, once.
      t.told_once(2025000L)
      assert_eq(t.messages(), 3)
    })
  }
}

///|
async test "an installation before an exploration, at its very instant, or after its answer is told once, ahead of it" {
  // (when the tool comes, whether the exploration is answered first)
  for case in [(1800000L, false), (1900000L, false), (2000000L, true)] {
    let (came, after) = case
    trial(t => {
      let t = t.with_tool()
      t.installed_waiter("when", lead="the store's size")
      if after {
        t.clock(1900000L)
        t.reply(nothing)
        t.once("unchanged") |> ignore
        assert_eq(t.naming("the lead you named"), 1)
      }
      @fs.write_text(t.db + ".tool-version", "1.1.0")
      if after {
        t.told_once(came)
        assert_eq(t.messages(), 3)
      } else {
        // The lead it named, unused, stays queued and comes 15 minutes
        // after, once (docs/adr/0027).
        t.clock(came)
        t.reply({
          "fact": "tool 1.1.0 verified: the fix holds",
          "next": "watch for a regression",
          "status": "waiting",
        })
        t.once("waiting") |> ignore
        assert_eq(t.naming("This host now has tool 1.1.0"), 1)
        t.reply(nothing)
        t.clock(came + 900000L - 1L)
        t.once("idle") |> ignore
        t.clock(came + 900000L)
        t.once("unchanged") |> ignore
        assert_eq(t.naming("the lead you named"), 1)
        t.quiet_until(came + 1200000L, came + 4L * 3600000L)
        assert_eq(t.messages(), 3)
        assert_eq(t.naming("tool 1.1.0"), 1)
      }
    })
  }
}

///|
async test "an installation seen while an exploration awaits its answer waits for the agent's not-before, not the origin alone" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("later", lead="the store's size")
    t.clock(1900000L)
    let out = t.once("delivered")
    guard out is { "turn": Number(turn, ..), .. } else { fail(out.stringify()) }
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.clock(1960000L)
    t.once("idle") |> ignore
    // Answered with a not-before of ten minutes: the wake is kept, at it.
    t.reply(merged(nothing, { "wake_seconds": 600, "not_before": true }))
    t.answer_turn("later", turn.to_int())
    t.clock(2025000L)
    t.once("unchanged") |> ignore
    assert_eq(t.due_at("later"), 2025000L + 600000L)
    t.clock(2025000L + 300000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    // At the not-before, the turn names the version that came.
    t.clock(2025000L + 600000L)
    t.once("delivered") |> ignore
    assert_eq(t.naming("This host now has tool 1.1.0"), 1)
  })
}

///|
/// Mandate `id`, made in block:main's conversation, not exploring: its
/// first turn's report awaits the tool past 1.0.0, which is at 1.0.0, with
/// a fallback check in ten minutes, answered at 1000000 ms.
async fn Trial::fallback_waiter(self : Trial, id : String) -> Unit {
  self.enroll(id)
  @fs.write_text(self.db + ".tool-version", "1.0.0")
  self.reply({
    "fact": "tool 1.0.0 lacks the fix",
    "next": "verify once tool 1.1 is installed",
    "status": "waiting",
    "await": "installed:tool>1.0.0",
    "wake_seconds": 600,
  })
  self.once("waiting") |> ignore
}

///|
async test "an installation seen while a turn that finishes is out keeps no wake after it" {
  trial(t => {
    let t = t.with_tool()
    t.fallback_waiter("fin")
    t.clock(1600000L)
    let out = t.once("delivered")
    guard out is { "turn": Number(turn, ..), .. } else { fail(out.stringify()) }
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.clock(1660000L)
    t.once("idle") |> ignore
    t.reply(checked)
    t.answer_turn("fin", turn.to_int())
    t.clock(1700000L)
    t.once("verified") |> ignore
    assert_eq(t.shown("fin"), "completed")
    let plan = t.plan("fin")
    assert_false(plan.stringify().contains("tool 1.1.0"), msg=plan.stringify())
    assert_false(plan is { "phase": "unblock", .. }, msg=plan.stringify())
  })
}

///|
async test "a turn that names its installation wait again starts what it saw of it afresh" {
  trial(t => {
    let t = t.with_tool()
    t.fallback_waiter("again")
    // Seen at 1.0.0 meanwhile.
    t.clock(1060000L)
    t.once("idle") |> ignore
    assert_eq(t.tool_calls().get("tool"), Some(1))
    t.clock(1600000L)
    t.reply({
      "fact": "tool 1.0.0 still lacks the fix",
      "next": "verify once tool 1.1 is installed",
      "status": "waiting",
      "await": "installed:tool>1.0.0",
    })
    t.once("unchanged") |> ignore
    assert_true(
      t.plan("again") is { "awaits": String(what), .. } &&
      what.contains("last seen: not yet checked"),
      msg=t.plan("again").stringify(),
    )
  })
}
