///|
/// The tool's next check, a minute on, with `version` installed.
async fn Trial::probed(self : Trial, minute : Int64, version : String) -> Unit {
  @fs.write_text(self.db + ".tool-version", version)
  self.clock(1000000L + minute * 60000L)
}

///|
/// The versions the messages typed to `thread` said are now installed.
async fn Trial::told_versions(self : Trial, thread : String) -> Array[String] {
  let said = []
  for m in self.queued(thread) {
    if m.split_once("This host now has tool ") is Some((_, rest)) &&
      rest.split_once(":") is Some((version, _)) {
      said.push(version.to_owned())
    }
  }
  said
}

///|
/// One pass a minute on that checks `version`: `told`, the conversation
/// answers with the report set; else nobody is called.
async fn Trial::check_version(
  self : Trial,
  minute : Int64,
  version : String,
  told~ : Bool,
) -> Unit {
  self.probed(minute, version)
  self.once(if told { "unchanged" } else { "idle" }) |> ignore
}

///|
async test "a started runner whose agent echoes the met await tells each installed version once, across checks and restarts, one applied receipt a notice" {
  trial(t => {
    let t = t.with_tool()
    let echoing = [
      ("past", "thread-a", "installed:tool>1.0.0"),
      ("least", "thread-b", "installed:tool>=1.1.0"),
    ]
    let reports = Map([])
    for m in echoing {
      t.awaiting(m.0, "tool", m.1.replace(old="thread-", new=""), wait=m.2)
      reports[m.0] = @json.parse(@fs.read_text(t.db + ".reply"))
    }
    // Each check is kept, by the version it read, once it has read it: the
    // next is installed only then.
    @fs.write_text(
      t.db + ".bin/tool",
      (
        #|#!/bin/sh
        #|v=$(cat "$TRIAL.tool-version")
        #|echo "$v" >> "$TRIAL.checked"
        #|echo "tool $v"
      ),
    )
    let checked = async fn() {
      let path = t.db + ".checked"
      if @fs.exists(path) {
        @fs.read_text(path).split("\n").filter(v => v != "").count()
      } else {
        0
      }
    }
    let start = () => queued_id(t.runner(["start"])) |> ignore
    for
      i, version in [
        "1.1.0", "1.1.0", "1.1.0", "1.2.0", "1.2.0", "1.3.0", "1.3.0",
      ] {
      // Every other check is a newly started runner's first.
      let started = i % 2 == 0
      if started && i > 0 {
        t.runner(["stop"]) |> ignore
      }
      t.probed(i.to_int64() + 1L, version)
      if started {
        start()
      }
      until(
        "both awaits checked against \{version}",
        () => checked() >= 2 * (i + 1),
        () => @async.sleep(20),
      )
      let expected = [1, 1, 1, 2, 2, 3, 3][i]
      for m in echoing {
        let (id, thread, _) = m
        until(
          "\{id} told \{version}",
          () => t.told_versions(thread).length() >= expected,
          () => @async.sleep(20),
        )
        if [0, 3, 5].contains(i) {
          let turn = @string.parse_int(named(t.queued(thread).last().unwrap()))
          t.reply(reports[id])
          t.answer_turn(id, turn)
          until("turn \{turn} applied", () => t.outcome(turn) == "unchanged", () => {
            @async.sleep(20)
          })
        }
      }
    }
    t.runner(["stop"]) |> ignore
    // The last check's, had it told anyone.
    t.once("idle") |> ignore
    for m in echoing {
      let (id, thread, _) = m
      assert_eq(t.told_versions(thread), ["1.1.0", "1.2.0", "1.3.0"])
      // Its creation, its first report, and one receipt a notice.
      assert_eq(
        t.rows("SELECT COUNT(*) FROM history WHERE id='\{id}'").trim(),
        "5",
      )
    }
  })
}

///|
async test "an acknowledged version stays told through an unmet or unreadable check, and a mandate that newly names the await is told at once" {
  trial(t => {
    let t = t.with_tool()
    t.awaiting("first", "tool", "a")
    t.check_version(1L, "1.0.0", told=false)
    t.check_version(2L, "1.1.0", told=true)
    t.check_version(3L, "1.0.0", told=false)
    t.check_version(4L, "1.1.0", told=false)
    t.check_version(5L, "unknown", told=false)
    t.check_version(6L, "1.1.0", told=false)
    let plan = t.plan("first")
    assert_true(
      plan is { "awaits": String(what), .. } &&
      what.contains("last seen: tool 1.1.0; told of tool 1.1.0"),
      msg=plan.stringify(),
    )
    // Another mandate's same await is its own.
    t.awaiting("second", "tool", "b")
    assert_eq(t.told_versions("thread-b"), ["1.1.0"])
    assert_eq(t.told_versions("thread-a"), ["1.1.0"])
    t.probed(7L, "1.2.0")
    t.settle()
    assert_eq(t.told_versions("thread-a"), ["1.1.0", "1.2.0"])
    assert_eq(t.told_versions("thread-b"), ["1.1.0", "1.2.0"])
  })
}

///|
async test "an upgrade while the notice awaits its reply is told next, and a condition named afresh is met at once" {
  trial(t => {
    let t = t.with_tool()
    t.awaiting("m", "tool", "a")
    t.probed(1L, "1.1.0")
    guard t.once("delivered") is { "turn": Number(turn, ..), .. } else {
      fail("nothing delivered")
    }
    t.probed(2L, "1.2.0")
    t.once("idle") |> ignore
    // The reply acknowledges what it was told, 1.1.0, not what is here.
    t.answer_turn("m", turn.to_int())
    t.once("unchanged") |> ignore
    t.clock(1180000L)
    // Told 1.2.0, it names another condition, which 1.2.0 meets already.
    let first = @json.parse(@fs.read_text(t.db + ".reply"))
    t.reply(merged(first, { "await": "installed:tool>=1.2.0" }))
    t.once("unchanged") |> ignore
    assert_eq(t.told_versions("thread-a"), ["1.1.0", "1.2.0"])
    // Told that, it drops its installation wait, then names the first anew.
    t.reply({
      "fact": "1.2.0 holds",
      "next": "ask the owner",
      "status": "waiting",
      "await": "owner",
      "wake_seconds": 60,
    })
    t.clock(1240000L)
    t.once("waiting") |> ignore
    t.reply(first)
    t.clock(1300000L)
    t.once("waiting") |> ignore
    t.clock(1360000L)
    t.once("unchanged") |> ignore
    assert_eq(t.told_versions("thread-a"), ["1.1.0", "1.2.0", "1.2.0", "1.2.0"])
    t.clock(1420000L)
    t.once("idle") |> ignore
  })
}

///|
async test "a notice refused by its block is told on the retry, and one whose report was refused is acknowledged by the correction" {
  trial(t => {
    let t = t.with_tool()
    t.awaiting("m", "tool", "a")
    @fs.write_text(t.db + ".deliver-fail", "")
    t.probed(1L, "1.1.0")
    t.once("undelivered") |> ignore
    assert_eq(t.told_versions("thread-a"), [])
    @fs.remove(t.db + ".deliver-fail")
    t.check_version(2L, "1.1.0", told=true)
    t.check_version(3L, "1.1.0", told=false)
    let echoed = @json.parse(@fs.read_text(t.db + ".reply"))
    t.reply(merged(echoed, { "await": "nonsense" }))
    t.probed(4L, "1.2.0")
    t.once("rejected") |> ignore
    t.reply(echoed)
    t.once("unchanged") |> ignore
    let told = t.told_versions("thread-a")
    t.check_version(5L, "1.2.0", told=false)
    assert_eq(t.told_versions("thread-a"), told)
    assert_eq(told, ["1.1.0", "1.2.0", "1.2.0"])
  })
}
