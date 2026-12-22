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
    // Their answers are a few bytes longer, in the same size class.
    @fs.write_text(t.db + ".rex-slow", "0.6")
    @fs.write_text(t.db + ".rex-titled.block:a", "100" + " ".repeat(9))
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
      told.contains("5 times in a row") &&
      told.contains("64 to 127 bytes"),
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
async test "a Rex without do, its probe backed off (docs/adr/0037), fails on too few passes in a row for a fallback lead: the pattern the controlled trace measures is gone" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("fell")
    t.rex_lines() |> ignore
    @fs.write_text(t.db + ".rex-do", "fail")
    t.inspecting(20, 1000000L)
    let calls = t.rex_lines()
    let failed = calls.filter(l => l.has_prefix("do "))
    // Probed at passes 1, 3, 6, 11: never ten stages in a row.
    assert_true(failed.length() < 10, msg=calls.join("\n"))
    assert_true(
      t.signals("fell", "fallback").iter().all(s => s is { "open": false, .. }),
      msg=t.plan("fell").stringify(),
    )
    t.quiet_until(1900000L, 1900000L + 4L * 3600000L)
    assert_eq(t.naming("a lead the runner measured"), 0)
  })
}

///|
/// A proactive mandate waiting for a tool, whose last slowdown was told and
/// recovered, then slow three times: one more slow call grounds a question.
/// The watch's answer is padded into the size class of the delivery's check.
async fn Trial::nearly_slow(self : Trial, id : String) -> Unit {
  self.installed_waiter(id, policy="proactive")
  @fs.write_text(self.db + ".rex-titled.block:a", "100" + " ".repeat(33))
  self.sql(
    "INSERT OR REPLACE INTO signals(id,kind,key,samples,base,episodes,observed) VALUES('\{id}','latency','rex do ~2^8B','[690,691,692,693,38,34,33,686,693,694]',36,1,'{\"told_ms\":1,\"since_told\":6}')",
  )
  // Asked already of what else its evidence grounds, it has nothing chosen.
  self.sql(
    "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,told,turn,product) SELECT '\{id}','runner','q','','runner:unevidenced:'||value,'no evidence','',1,1,'tried',0,0,0,0 FROM json_each('[1,2]')",
  )
  self.sql(
    "UPDATE enrollment SET due=NULL,hold=0,chosen=NULL,wake_kind=NULL,wake_ref=NULL,looked=1000000,why='the agent awaits '||awaits WHERE id='\{id}'",
  )
  self.clock(1000000L + HOUR)
}

///|
/// The episodes, the samples of the last one and its baseline that status
/// shows of the `rex do` calls `Trial::nearly_slow` slowed.
async fn Trial::episodes(self : Trial, id : String) -> (Double, Int32) {
  guard self
    .signals(id, "latency")
    .iter()
    .find_first(s => s is { "key": String("rex do ~2^8B"), .. })
    is Some({ "episodes": Number(n, ..), "observed": observed, .. }) else {
    fail(self.plan(id).stringify())
  }
  match observed {
    { "samples_ms": Array(five), "baseline_ms": Number(36.0, ..), .. } =>
      (n, five.length())
    _ => (n, 0)
  }
}

///|
async test "a routine question about four slow calls is the one prompt, whether its own delivery is slow or fast, across restarts, its await kept; five more after recovery are told once; refused, the alert is typed" {
  for delivery in ["slow", "fast", "refused"] {
    trial(t => {
      let t = t.with_tool()
      t.nearly_slow("m")
      let before = t.messages()
      @fs.write_text(t.db + ".rex-slow", "0.65")
      if delivery == "fast" {
        // Once the watch has answered, before the delivery's check.
        @fs.write_text(t.db + ".rex-after-do", "rm -f \"$TRIAL.rex-slow\"")
      }
      if delivery == "refused" {
        @fs.write_text(t.db + ".deliver-fail", "")
        t.once("undelivered") |> ignore
        @fs.remove(t.db + ".deliver-fail")
        t.clock(1000000L + HOUR + 60000L)
        t.reply(nothing)
        t.once("unchanged") |> ignore
        assert_eq(t.naming("a lead the runner measured"), 1)
        assert_eq(t.naming("takes a median"), 0)
        return
      }
      t.reply(nothing)
      t.once("unchanged") |> ignore
      // The clock stays within the next question's pace: only what the calls
      // themselves show may be told. One more slow check, each pass its own process.
      t.inspecting(1, 1000000L + HOUR, slow="0.65")
      t.inspecting(1, 1000000L + HOUR)
      assert_eq(t.messages(), before + 1)
      assert_eq(t.naming("takes a median"), 1)
      assert_eq(
        t.episodes("m"),
        if delivery == "slow" {
          (2, 5)
        } else {
          (1, 0)
        },
      )
      assert_true(
        t.plan("m") is { "await_named": "installed:tool>1.0.0", .. },
        msg=t.plan("m").stringify(),
      )
      if delivery == "slow" {
        // Recovered, then slow again: one new investigation.
        t.inspecting(3, 1000000L + HOUR)
        t.inspecting(4, 1000000L + HOUR, slow="0.65")
        t.reply(nothing)
        t.once("unchanged") |> ignore
        assert_eq(t.messages(), before + 2)
        assert_eq(t.naming("a lead the runner measured"), 1)
      }
      // The wait outlived them: the installation is told once.
      if @fs.exists(t.db + ".rex-slow") {
        @fs.remove(t.db + ".rex-slow")
      }
      @fs.write_text(t.db + ".tool-version", "1.1.0")
      t.reply(nothing)
      t.once("unchanged") |> ignore
      t.inspecting(2, 1000000L + HOUR)
      assert_eq(t.naming("This host now has tool 1.1.0"), 1)
    })
  }
}

///|
/// The slow-operation questions typed so far about answers of `sizes`.
async fn Trial::asked_slow_at(self : Trial, sizes : String) -> Int32 {
  self
  .queued("thread-a")
  .filter(m => m.contains("takes a median") && m.contains("\{sizes} bytes"))
  .length()
}

///|
/// The watch's next Rex calls are slow, answered in the size class of
/// 2^(`class`-1) bytes and up, and four of that class were slow before, never
/// five in a row; the delivery's own check is fast.
async fn Trial::slow_at(self : Trial, class : Int32, at : Int64) -> Unit {
  let pad = match class {
    8 => 33
    9 => 200
    _ => 500
  }
  @fs.write_text(self.db + ".rex-titled.block:a", "100" + " ".repeat(pad))
  self.sql(
    "INSERT OR REPLACE INTO signals(id,kind,key,samples,base,episodes) VALUES('m','latency','rex do ~2^\{class}B','[690,691,692,693,38,34,33,686,693,694]',36,0)",
  )
  @fs.write_text(self.db + ".rex-slow", "0.65")
  @fs.write_text(self.db + ".rex-after-do", "rm -f \"$TRIAL.rex-slow\"")
  self.clock(at)
  self.reply(nothing)
}

///|
/// The store as 0.1.65 left it before docs/adr/0080's step, which runs again
/// at the next pass.
fn Trial::before_sizes(self : Trial) -> Unit raise {
  for undo in before_open_access {
    self.sql(undo)
  }
  let step = @core.migrations
    .search_by(m => m.contains("'runner:slow:*'"))
    .unwrap()
  self.sql("PRAGMA user_version = \{step}")
}

///|
async test "slow calls at two sizes of answer are each asked about once, in either order, across restarts and an upgrade that knew no size, the await kept and its installation told once" {
  trials([(8, 9), (9, 8)], (t, order) => {
    let t = t.with_tool()
    t.nearly_slow("m")
    let said = (class : Int32) => {
      if class == 8 {
        "128 to 255"
      } else {
        "256 to 511"
      }
    }
    let (first, second) = order
    t.sql("DELETE FROM signals WHERE kind='latency'")
    t.slow_at(first, 1000000L + HOUR)
    t.once("unchanged") |> ignore
    assert_eq(t.asked_slow_at(said(first)), 1)
    t.slow_at(second, 1000000L + 9L * HOUR)
    t.once("unchanged") |> ignore
    assert_eq(t.asked_slow_at(said(second)), 1)
    // Slow again at both sizes: asked already.
    for k, class in [first, second] {
      t.slow_at(class, 1000000L + (17L + 8L * k.to_int64()) * HOUR)
      t.once("idle") |> ignore
    }
    // As 0.1.65 left it: one question told, no size named, the other skipped.
    t.sql(
      "DELETE FROM backlog WHERE problem LIKE 'runner:slow:%' AND serial=(SELECT MAX(serial) FROM backlog WHERE problem LIKE 'runner:slow:%')",
    )
    t.sql(
      "UPDATE backlog SET evidence=substr(evidence,1,instr(evidence,' ms')+2) WHERE problem LIKE 'runner:slow:%'",
    )
    // A size sampled once, as a delivery's own check does, was never asked of.
    t.sql(
      "INSERT INTO signals(id,kind,key,samples,episodes) VALUES('m','latency','rex do ~2^10B','[30]',0)",
    )
    t.before_sizes()
    for k, class in [first, second] {
      t.slow_at(class, 1000000L + (33L + 8L * k.to_int64()) * HOUR)
      t.once("idle") |> ignore
    }
    assert_eq(t.naming("takes a median"), 2)
    // That size, slow since, is asked about.
    t.slow_at(10, 1000000L + 49L * HOUR)
    t.once("unchanged") |> ignore
    assert_eq(t.asked_slow_at("512 to 1023"), 1)
    assert_eq(t.naming("a lead the runner measured"), 0)
    assert_true(
      t.plan("m") is { "await_named": "installed:tool>1.0.0", .. },
      msg=t.plan("m").stringify(),
    )
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.told_once(1000000L + 60L * HOUR)
  })
}

///|
async test "a slow-operation question chosen and not yet typed at the upgrade is typed once, and not again for its size" {
  // 0.1.65 kept the condition it is about; 0.1.64 did not.
  trials([true, false], (t, kept) => {
    let t = t.with_tool()
    t.nearly_slow("m")
    t.slow_at(8, 1000000L + HOUR)
    @fs.write_text(t.db + ".rex-state.block:a", "working")
    t.once("deferred") |> ignore
    t.sql(
      "UPDATE enrollment SET chosen=json_set(chosen,'$.evidence',substr(json_extract(chosen,'$.evidence'),1,7))",
    )
    if !kept {
      t.sql(
        "UPDATE enrollment SET chosen=json_remove(chosen,'$.said.asked_of')",
      )
    }
    t.before_sizes()
    @fs.write_text(t.db + ".rex-state.block:a", "idle")
    t.clock(1000000L + 2L * HOUR)
    t.once("unchanged") |> ignore
    assert_eq(t.naming("takes a median"), 1)
    t.slow_at(8, 1000000L + 12L * HOUR)
    t.once("idle") |> ignore
    assert_eq(t.naming("takes a median"), 1)
    assert_true(
      t
      .rows("SELECT evidence FROM backlog WHERE problem LIKE 'runner:slow:%'")
      .contains("2^10 ms ~2^8B"),
    )
  })
}
