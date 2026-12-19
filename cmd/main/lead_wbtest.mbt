///|
/// An exploring mandate `id`, as installed: its check waits for the tool
/// past 1.0.0, which is at 1.0.0, its block `state` (working or idle). Its
/// first turn's report, `first`, is answered at 1000000 ms.
async fn Trial::installed_waiter(
  self : Trial,
  id : String,
  first : Json,
  state~ : String = "idle",
) -> Unit {
  self.explorer(id, follow=false)
  @fs.write_text(self.db + ".rex-state.block:a", state)
  @fs.write_text(self.db + ".tool-version", "1.0.0")
  self.reply(merged(first, { "await": "installed:tool>1.0.0" }))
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
async test "four hours with no lead deliver nothing and call no model, in a working block and in an idle one" {
  for state in ["working", "idle"] {
    trial(t => {
      let t = t.with_tool()
      t.installed_waiter("quiet", nothing, state~)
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
    t.installed_waiter("lead", with_lead(nothing, lead), state="working")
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
      t.installed_waiter("came", with_lead(nothing, "the store's size"))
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
      // The next turn names the version, once; replayed passes and hours
      // after repeat nothing and spin nothing.
      t.reply({
        "fact": "tool 1.1.0 verified: the fix holds",
        "next": "watch for a regression",
        "status": "waiting",
      })
      t.once("waiting") |> ignore
      assert_eq(t.messages(), 3)
      assert_eq(t.naming("This host now has tool 1.1.0"), 1)
      for _ in 0..<3 {
        t.once("idle") |> ignore
      }
      t.quiet_until(2325000L, 2025000L + 4L * 3600000L)
      assert_eq(t.messages(), 3)
      assert_eq(t.naming("tool 1.1.0"), 1)
      assert_eq(t.reviewers(), 0)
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
      t.installed_waiter("when", with_lead(nothing, "the store's size"))
      if after {
        t.clock(1900000L)
        t.reply(nothing)
        t.once("unchanged") |> ignore
        assert_eq(t.naming("the lead you named"), 1)
      }
      @fs.write_text(t.db + ".tool-version", "1.1.0")
      t.clock(came)
      t.reply({
        "fact": "tool 1.1.0 verified: the fix holds",
        "next": "watch for a regression",
        "status": "waiting",
      })
      t.once("waiting") |> ignore
      assert_eq(t.naming("This host now has tool 1.1.0"), 1)
      for _ in 0..<3 {
        t.once("idle") |> ignore
      }
      t.quiet_until(came + 300000L, came + 4L * 3600000L)
      assert_eq(t.messages(), if after { 3 } else { 2 })
      assert_eq(t.naming("tool 1.1.0"), 1)
    })
  }
}
