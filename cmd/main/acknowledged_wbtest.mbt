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
    let mut minute = 0L
    // The next minute, with `version` installed, its checks counted afresh.
    let next_minute = async fn(version : String) {
      minute += 1L
      @fs.write_text(t.db + ".checked", "")
      t.probed(minute, version)
    }
    for
      i, version in [
        "1.1.0", "1.1.0", "1.1.0", "1.2.0", "1.2.0", "1.3.0", "1.3.0",
      ] {
      // Every other check is a newly started runner's first.
      let started = i % 2 == 0
      if started && i > 0 {
        t.runner(["stop"]) |> ignore
      }
      next_minute(version)
      if started {
        start()
      }
      let expected = [1, 1, 1, 2, 2, 3, 3][i]
      let news = [0, 3, 5].contains(i)
      // A version new to them is told both, which then await nothing until
      // they answer; one they acknowledged is checked again for both.
      let settled = async fn() {
        if news {
          let mut told = true
          for m in echoing {
            told = told && t.told_versions(m.1).length() >= expected
          }
          told
        } else {
          checked() >= 2
        }
      }
      // A check the program answered too late (5 s, on a loaded host) is
      // made again a minute on, which this held clock reaches only if moved.
      let mut since = @async.now()
      until("both awaits checked against \{version}", settled, () => {
        if @async.now() - since > 10000L {
          next_minute(version)
          since = @async.now()
        }
        @async.sleep(20)
      })
      for m in echoing {
        let (id, thread, _) = m
        assert_eq(t.told_versions(thread).length(), expected)
        if news {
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

///|
/// Turn `turn` as a build before `installed` was kept with its details
/// (0.1.53) left it: what it told is only in why it was due and in the wake
/// its enrollment still holds.
async fn Trial::told_by_legacy(self : Trial, turn : Int32) -> Unit {
  let left = self.rows(
    "UPDATE attempts SET context=json_remove(context,'$.installed') WHERE turn=\{turn} AND json_extract(context,'$.installed.seen') IS NOT NULL; SELECT changes();",
  )
  assert_eq(left.trim(), "1")
}

///|
/// The turn that tells mandate m, waiting for `wait`, that 1.1.0 is here,
/// delivered at minute 1.
async fn Trial::notice_out(self : Trial, wait : String) -> Int32 {
  self.awaiting("m", "tool", "a", wait~)
  self.probed(1L, "1.1.0")
  guard self.once("delivered") is { "turn": Number(turn, ..), .. } else {
    fail("nothing delivered")
  }
  turn.to_int()
}

///|
async test "a notice an older build delivered, answered before the upgrade or after it, is acknowledged as this build's own is: each release told once, one receipt each" {
  let cases = []
  for wait in ["installed:tool>1.0.0", "installed:tool>=1.1.0"] {
    for left in ["delivered", "answered", "fresh"] {
      for upgraded in [false, true] {
        cases.push((wait, left, upgraded))
      }
    }
  }
  trials(cases, (t, case) => {
    let (wait, left, upgraded) = case
    let t = t.with_tool()
    let turn = t.notice_out(wait)
    if left == "delivered" {
      t.told_by_legacy(turn)
    }
    // A release that comes before the reply is later than what was told.
    if upgraded {
      t.probed(2L, "1.2.0")
      t.once("idle") |> ignore
    }
    t.answer_turn("m", turn)
    if left == "answered" {
      t.told_by_legacy(turn)
    }
    t.once("unchanged") |> ignore
    if !upgraded {
      t.check_version(2L, "1.1.0", told=false)
    }
    t.check_version(3L, "1.2.0", told=true)
    t.check_version(4L, "1.2.0", told=false)
    t.check_version(5L, "1.3.0", told=true)
    t.check_version(6L, "1.3.0", told=false)
    assert_eq(t.told_versions("thread-a"), ["1.1.0", "1.2.0", "1.3.0"])
    // Its creation, its first report, and one receipt a notice.
    assert_eq(t.rows("SELECT COUNT(*) FROM history WHERE id='m'").trim(), "5")
    assert_true(t.plan("m") is { "await_named": String(w), .. } && w == wait)
  })
}

///|
async test "an older build's notice acknowledges nothing its own turn does not prove: told once more, then quiet" {
  let wait = "installed:tool>1.0.0"
  let cases = [
    // The enrollment holds another version, condition or kind of wake than
    // the one the turn was due for, or the turn was due for something else.
    ("UPDATE enrollment SET awaited='tool 1.1.1'", wait),
    ("UPDATE enrollment SET wake_ref='installed:tool>1.0.1'", wait),
    ("UPDATE enrollment SET wake_kind=NULL,wake_ref=NULL", wait),
    (
      "UPDATE attempts SET wake='new linked evidence' WHERE outcome='answered'",
      wait,
    ),
    ("UPDATE attempts SET wake=NULL WHERE outcome='answered'", wait),
    // Nothing amiss, but the report waits for another condition.
    ("SELECT 1", "installed:tool>=1.1.0"),
  ]
  trials(cases, (t, case) => {
    let (change, named) = case
    let t = t.with_tool()
    let turn = t.notice_out(wait)
    t.told_by_legacy(turn)
    let first = @json.parse(@fs.read_text(t.db + ".reply"))
    t.reply(merged(first, { "await": Json::string(named) }))
    t.answer_turn("m", turn)
    t.rows(change) |> ignore
    t.once("unchanged") |> ignore
    t.check_version(2L, "1.1.0", told=true)
    t.check_version(3L, "1.1.0", told=false)
    assert_eq(t.told_versions("thread-a"), ["1.1.0", "1.1.0"])
  })
}

///|
async test "an older build's refused answer is acknowledged by its correction, its undelivered notice by the retry, and a wait it completed is told once more" {
  trials(["refused", "undelivered", "completed"], (t, left) => {
    let t = t.with_tool()
    let again = match left {
      "refused" => {
        let turn = t.notice_out("installed:tool>1.0.0")
        t.told_by_legacy(turn)
        let echoed = @json.parse(@fs.read_text(t.db + ".reply"))
        t.reply(merged(echoed, { "await": "nonsense" }))
        t.answer_turn("m", turn)
        t.once("rejected") |> ignore
        t.reply(echoed)
        t.once("unchanged") |> ignore
        true
      }
      "undelivered" => {
        t.awaiting("m", "tool", "a")
        @fs.write_text(t.db + ".deliver-fail", "")
        t.probed(1L, "1.1.0")
        guard t.once("undelivered") is { "turn": Number(turn, ..), .. } else {
          fail("nothing refused")
        }
        t.told_by_legacy(turn.to_int())
        @fs.remove(t.db + ".deliver-fail")
        t.check_version(2L, "1.1.0", told=true)
        false
      }
      _ => {
        let turn = t.notice_out("installed:tool>1.0.0")
        t.answer_turn("m", turn)
        t.once("unchanged") |> ignore
        t.told_by_legacy(turn)
        t.rows("UPDATE enrollment SET acknowledged=NULL") |> ignore
        t.check_version(2L, "1.1.0", told=true)
        true
      }
    }
    t.check_version(3L, "1.1.0", told=false)
    assert_eq(
      t.told_versions("thread-a"),
      if again {
        ["1.1.0", "1.1.0"]
      } else {
        ["1.1.0"]
      },
    )
  })
}
