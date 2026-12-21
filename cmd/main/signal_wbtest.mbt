///|
/// The conditions status shows for mandate `id`, of `kind`.
async fn Trial::signals(
  self : Trial,
  id : String,
  kind : String,
) -> Array[Json] {
  guard self.plan(id) is { "signals": Array(rows), .. } else { return [] }
  rows.filter(r => r is { "kind": String(k), .. } && k == kind)
}

///|
/// The Rex calls made since the last call of this, a line each.
async fn Trial::rex_lines(self : Trial) -> Array[String] {
  let path = self.db + ".rex-calls"
  guard @fs.exists(path) else { return [] }
  let lines = @fs.read_text(path)
    .split("\n")
    .filter(l => l != "")
    .map(l => l.to_owned())
    .collect()
  @fs.remove(path)
  lines
}

///|
/// Passes of mandate `id`, Rex already slow, until one delivers, at most
/// `most`: the turn it delivered.
async fn Trial::slowed_until_delivered(
  self : Trial,
  id : String,
  most : Int32,
) -> Double {
  let mut passes = 1
  let mut out = self.pass()
  while out is { "runner": "idle", .. } {
    passes += 1
    if passes > most {
      fail(self.plan(id).stringify())
    }
    out = self.pass()
  }
  guard out is { "runner": "delivered", "turn": Number(turn, ..), .. } else {
    fail(out.stringify())
  }
  turn
}

///|
/// `n` idle passes at clock `at` ms, the watch's Rex call taking `slow`
/// seconds (none when empty).
async fn Trial::inspecting(
  self : Trial,
  n : Int32,
  at : Int64,
  slow~ : String = "",
) -> Unit {
  if slow == "" {
    if @fs.exists(self.db + ".rex-slow") {
      @fs.remove(self.db + ".rex-slow")
    }
  } else {
    @fs.write_text(self.db + ".rex-slow", slow)
  }
  self.clock(at)
  for _ in 0..<n {
    let out = self.pass()
    if !(out is { "runner": "idle", .. }) {
      fail(out.stringify())
    }
  }
}

///|
async test "a sustained Rex slowdown against its baseline gives one measured lead an episode, none for one slow call, and again after recovery" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("slow")
    // First runs, then one slow outlier: a baseline, nothing due.
    t.inspecting(5, 1000000L)
    t.inspecting(1, 1000000L, slow="0.6")
    t.inspecting(1, 1000000L)
    assert_true(
      t
      .signals("slow", "latency")
      .iter()
      .any(s => {
        s is { "key": String(k), "baseline_ms": Number(_, ..), .. } &&
        k.has_prefix("rex do")
      }),
      msg=t.plan("slow").stringify(),
    )
    assert_false(t.plan("slow").stringify().contains("due_ms"))
    // Five slow in a row: one lead, delivered by the first pass that sees
    // it, ahead of any cadence, its await kept armed (docs/adr/0027).
    @fs.write_text(t.db + ".rex-slow", "0.6")
    t.reply(merged(nothing, { "fact": "Rex was swapping: no tool fault" }))
    let turn = t.slowed_until_delivered("slow", 5)
    assert_true(
      t.plan("slow") is { "await_named": "installed:tool>1.0.0", .. },
      msg=t.plan("slow").stringify(),
    )
    t.answer_turn("slow", turn.to_int())
    t.once("unchanged") |> ignore
    let told = t.queued("thread-a")[1]
    assert_true(
      told.contains("a lead the runner measured") &&
      told.contains("`rex do`") &&
      told.contains("5 times in a row"),
      msg=told,
    )
    // The same slowness, again and after restarts: told once.
    t.inspecting(3, 1900000L + 4L * 3600000L, slow="0.6")
    t.quiet_until(1900000L + 4L * 3600000L, 1900000L + 8L * 3600000L)
    assert_eq(t.messages(), 2)
    // Recovered, then slow again: a new episode, told once more.
    // Its cadence long past, it is due in the very pass that sees it.
    t.inspecting(3, 1900000L + 8L * 3600000L)
    t.inspecting(4, 1900000L + 8L * 3600000L, slow="0.6")
    t.reply(merged(nothing, { "fact": "the host was loaded again" }))
    t.once("unchanged") |> ignore
    assert_eq(t.naming("a lead the runner measured"), 2)
    assert_true(
      t
      .signals("slow", "latency")
      .iter()
      .any(s => s is { "episodes": Number(2.0, ..), "told": true, .. }),
      msg=t.plan("slow").stringify(),
    )
  })
}

///|
async test "a lead deferred while its block is busy asks its program status once a pass, and the deferrals measure nothing" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("busy", lead="the store's size", state="working")
    t.rex_lines() |> ignore
    let mut at = 1900000L
    for _ in 0..<4 {
      t.clock(at)
      t.once("deferred") |> ignore
      let asked = t.rex_lines().filter(l => l.contains("program_status"))
      assert_eq(asked.length(), 1, msg=asked.join("\n"))
      at = at + 300000L
    }
    assert_eq(t.signals("busy", "repeated"), [])
    assert_eq(t.messages(), 1)
  })
}

///|
/// The exploring mandate that follows the stand-in issue waits for its evidence; each of
/// `n` people's comments on it wakes a turn whose answer moves nothing.
async fn Trial::woken_in_vain(
  self : Trial,
  n : Int32,
  from~ : Int32 = 1,
) -> Unit {
  for k in from..<(from + n) {
    self.issue(k, comments=[("owner", "is the release out yet? \{k}")])
    self.briefing(["tick"]) |> ignore
    self.reply(merged(nothing, { "await": "linked" }))
    self.once("unchanged") |> ignore
  }
}

///|
async test "turns woken by evidence three times in a row with no progress give one measured lead; two do not, and progress ends it" {
  trial(t => {
    t.explorer("stuck")
    t.reply(merged(nothing, { "await": "linked" }))
    t.once("unchanged") |> ignore
    let before = t.messages()
    // Two in vain: nothing more than the wakes themselves.
    t.woken_in_vain(2)
    assert_eq(t.messages(), before + 2)
    assert_false(t.plan("stuck").stringify().contains("a lead the runner"))
    // A third: a lead, due on the next pass, said once (docs/adr/0027).
    t.woken_in_vain(1, from=3)
    assert_true(
      t.plan("stuck")
      is { "due_reason": String(why), "due_ms": String(due), .. } &&
      why.contains("a lead the runner measured: stalled") &&
      due == "1000000",
      msg=t.plan("stuck").stringify(),
    )
    t.reply(merged(nothing, { "await": "linked" }))
    t.once("unchanged") |> ignore
    assert_eq(t.naming("moved nothing"), 1)
    // Further in vain: no replay.
    t.woken_in_vain(3, from=4)
    t.quiet_until(1900000L, 1900000L + 4L * 3600000L)
    assert_eq(t.naming("a lead the runner measured"), 1)
    // Progress ends the episode: three more in vain are a new one.
    t.issue(7, comments=[("owner", "it is out now")])
    t.briefing(["tick"]) |> ignore
    t.reply({
      "fact": "client B passes the cross-client check",
      "check": 1,
      "validation": "test",
      "reference": "cross-client run",
      "next": "watch for a regression",
      "status": "waiting",
      "await": "linked",
    })
    t.once("waiting") |> ignore
    assert_true(
      t.signals("stuck", "stalled").iter().all(s => s is { "open": false, .. }),
      msg=t.plan("stuck").stringify(),
    )
  })
}

///|
/// Whether mandate `id` keeps a latency sample of the operation `op`, and
/// the baselines of those it keeps.
async fn Trial::latencies(
  self : Trial,
  id : String,
  op : String,
) -> Array[Json] {
  self
  .signals(id, "latency")
  .filter(s => s is { "key": String(k), .. } && k.has_prefix(op))
}

///|
async test "a lone origin's Rex whoami and its version probe are measured for its mandate at the time they took; origins sharing a server bill whoami to none" {
  trial(t => {
    let t = t.with_tool()
    // A Rex with no `do`: the watch asks whoami as before.
    @fs.write_text(t.db + ".rex-do", "fail")
    t.installed_waiter("solo")
    t.inspecting(5, 1000000L)
    assert_true(
      t.latencies("solo", "rex whoami").length() == 1,
      msg=t.plan("solo").stringify(),
    )
    // The probe took milliseconds, not the clock's worth of them.
    assert_true(
      t
      .latencies("solo", "tool ~")
      .iter()
      .any(s => s is { "baseline_ms": Number(ms, ..), .. } && ms < 60000.0),
      msg=t.plan("solo").stringify(),
    )
  })
  trial(t => {
    let t = t.with_tool()
    @fs.write_text(t.db + ".rex-do", "fail")
    t.installed_waiter("first")
    t.conversation("block:b", "thread-b")
    // A second live origin on the same Rex server: whoami is asked once
    // for both, so it adds no sample to the first mandate's.
    let alone = t.latencies("first", "rex whoami")
    t.create_in(t.in_rex("block:b", "thread-b"), "second") |> ignore
    t.clock(1000000L)
    for _ in 0..<5 {
      t.pass() |> ignore
    }
    assert_true(
      t.latencies("first", "rex block inspect").length() == 1,
      msg=t.plan("first").stringify(),
    )
    assert_eq(
      t.latencies("first", "rex whoami"),
      alone,
      msg=t.plan("first").stringify(),
    )
  })
}

///|
async test "a Rex without do, its watch failing once a pass before asking as before, gives one measured lead after ten passes with the failed calls apart from the useful ones; told once, quiet once do is back" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("fell")
    t.rex_lines() |> ignore
    @fs.write_text(t.db + ".rex-do", "fail")
    t.inspecting(9, 1000000L)
    let calls = t.rex_lines()
    let failed = calls.filter(l => l.has_prefix("do ") || l.contains(" do "))
    assert_eq(failed.length(), 9, msg=calls.join("\n"))
    assert_eq(
      t.signals("fell", "fallback").length(),
      1,
      msg=t.plan("fell").stringify(),
    )
    assert_false(t.plan("fell").stringify().contains("due_ms"))
    // The tenth: one lead, delivered by the pass that sees it.
    t.reply(
      merged(nothing, { "fact": "this Rex has no do: the watch falls back" }),
    )
    let turn = t.slowed_until_delivered("fell", 2)
    t.answer_turn("fell", turn.to_int())
    t.once("unchanged") |> ignore
    let told = t.queued("thread-a")[1]
    assert_true(
      told.contains("a lead the runner measured") &&
      told.contains("`rex do` failed 10 time(s)") &&
      told.contains("the useful baseline") &&
      !told.contains("rex.call"),
      msg=told,
    )
    // Still failing, and across restarts: told once.
    t.inspecting(12, 1900000L)
    assert_eq(t.naming("a lead the runner measured"), 1)
    // `do` back: the episode ends, and nothing more is said.
    @fs.remove(t.db + ".rex-do")
    t.inspecting(5, 1900000L)
    assert_true(
      t.signals("fell", "fallback").iter().all(s => s is { "open": false, .. }),
      msg=t.plan("fell").stringify(),
    )
    t.quiet_until(1900000L, 1900000L + 4L * 3600000L)
    assert_eq(t.naming("a lead the runner measured"), 1)
  })
}
