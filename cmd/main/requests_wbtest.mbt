///|
/// Mandate `ship`, following a goal of seven working issues of `fixes`, 6
/// and 7 with an owner's long comment from before, its first turn answered
/// waiting for tool 1.2 while 1.1.0 is installed.
async fn Trial::seven_followed(self : Trial) -> Trial {
  let t = self.with_tool()
  @fs.write_text(t.db + ".tool-version", "1.1.0")
  let members = []
  for n in 1..<=7 {
    t.seed(n, "Work number \{n}", status="working")
    if n > 5 {
      t.owner_says(n, "OLD0\{n} " + String::make(550, 'o'))
    }
    members.push(("fixes#\{n}", "under_way"))
  }
  t.goal_of(0, members)
  t.conversation("block:a", "thread-a")
  t.create_in(t.in_rex("block:a", "thread-a"), "ship") |> ignore
  t.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
  |> ignore
  t.briefing(["tick"]) |> ignore
  t.answers_waiting({})
  t.once("waiting") |> ignore
  t
}

///|
/// The conversation answers each turn from now on that it still waits for
/// tool 1.2, with `more` beside.
async fn Trial::answers_waiting(self : Trial, more : Map[String, Json]) -> Unit {
  self.reply(
    merged(
      {
        "fact": "tool 1.1 is installed and lacks the fix",
        "next": "verify once 1.2 is installed",
        "status": "waiting",
        "await": "installed:tool>=1.2",
      },
      more,
    ),
  )
}

///|
/// The owner comments `text` on issue `n` of `fixes`; the stream says so
/// with the next event.
async fn Trial::owner_says(self : Trial, n : Int32, text : String) -> Unit {
  @fs.write_text(
    "\{self.db}.fixes.\{n}.comments",
    said("owner", text).stringify() + "\n",
    append=true,
  )
}

///|
/// The owner asks `REQ0N` and `filler` more characters on each of `issues`
/// at once, read by one tick.
async fn Trial::owner_asks(
  self : Trial,
  issues : Array[Int32],
  filler : Int32,
  cursor : String,
) -> Unit {
  for n in issues {
    self.owner_says(n, "REQ0\{n} " + String::make(filler, 'r'))
  }
  self.repair_moves(1, "working", cursor)
  self.briefing(["tick"]) |> ignore
}

///|
/// The open requests of mandate `ship`, each its issue and text, read with
/// no tracker to reach.
async fn Trial::open_requests(self : Trial) -> Array[(String, String)] {
  let ran = @process.run(
    self.exe,
    ["--db", self.db, "runner", "requests", "ship"],
    extra_env=outside_rex({ "PATH": "/nonexistent" }),
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  let out = ran.stdout_text()
  assert_eq(ran.exit_code, 0, msg=out + ran.stderr_text())
  guard @json.parse(out) is { "requests": Array(rows), .. } else { fail(out) }
  rows.map(r => {
    guard r is { "issue": String(issue), "text": String(text), .. } else {
      fail(r.stringify())
    }
    (issue.to_string(), text.to_string())
  })
}

///|
/// The last message typed to the conversation.
async fn Trial::last_message(self : Trial) -> String {
  self.queued("thread-a").last().unwrap()
}

///|
async test "after a partial answer only the requests it was not shown stay open, whole and offline, told once more with the installation, and go once handled" {
  @async.with_task_group(group => {
    for more in [false, true] {
      group.spawn_bg(() => {
        trial(t => {
          let t = t.seven_followed()
          let asked = if more { [1, 2, 3, 4, 5, 6, 7] } else { [1, 2, 3, 4, 5] }
          t.owner_asks(asked, 550, "r1")
          assert_eq(
            t.open_requests().map(r => r.0),
            asked.map(n => "fixes#\{n}"),
          )
          // The turn shows the first five, and says where the rest are.
          t.once("unchanged") |> ignore
          let first = t.last_message()
          assert_eq(first.contains("fixes#6"), more, msg=first)
          assert_eq(first.contains("fixes#7"), more, msg=first)
          assert_true(first.contains("runner requests ship"), msg=first)
          assert_false(first.contains("REQ06"), msg=first)
          assert_true(t.last_evidence().iter().count() < 3600)
          // Each command is a process of its own: all below is after a
          // restart. No reminder of its own follows.
          let left = if more { ["fixes#6", "fixes#7"] } else { [] }
          assert_eq(t.open_requests().map(r => r.0), left)
          for r in t.open_requests() {
            assert_true(r.1.has_prefix("REQ0"), msg=r.1)
            assert_eq(r.1.length(), 6 + 550)
          }
          let told = t.messages()
          t.clock(5000000L)
          t.once("idle") |> ignore
          assert_eq(t.messages(), told)
          // The installation comes once, and names what is still open.
          @fs.write_text(t.db + ".tool-version", "1.2.0")
          t.clock(5100000L)
          t.answers_waiting({ "await": "linked" })
          t.once("unchanged") |> ignore
          assert_eq(t.messages(), told + 1)
          let installed = t.last_message()
          assert_true(installed.contains("tool 1.2"), msg=installed)
          assert_eq(installed.contains("fixes#6, fixes#7"), more, msg=installed)
          assert_eq(t.open_requests().map(r => r.0), left)
          // A later request wakes once; those told twice are named no more.
          t.answers_waiting({ "await": "linked", "handled": ["fixes#6"] })
          t.owner_asks([1], 550, "r2")
          t.once("unchanged") |> ignore
          assert_eq(t.messages(), told + 2)
          let later = t.last_message()
          assert_true(later.contains("REQ01 rrr"), msg=later)
          assert_false(later.contains("fixes#6"), msg=later)
          // Handled names exactly what goes.
          assert_eq(
            t.open_requests().map(r => r.0),
            if more {
              ["fixes#7", "fixes#1"]
            } else {
              ["fixes#1"]
            },
          )
          t.answers_waiting({
            "await": "linked",
            "handled": ["fixes#1", "fixes#7", "fixes#2"],
          })
          t.owner_asks([2], 550, "r3")
          t.once("unchanged") |> ignore
          assert_eq(t.open_requests(), [])
          t.clock(9000000L)
          t.once("idle") |> ignore
          assert_eq(t.messages(), told + 3)
        })
      })
    }
  })
}

///|
async test "seven short requests are all shown, and a full answer leaves none open" {
  trial(t => {
    let t = t.seven_followed()
    t.owner_asks([1, 2, 3, 4, 5], 20, "s1")
    t.owner_asks([6, 7], 20, "s2")
    assert_eq(t.open_requests().length(), 7)
    t.once("unchanged") |> ignore
    let told = t.last_message()
    for n in 1..<=7 {
      assert_true(told.contains("fixes#\{n}"), msg=told)
    }
    assert_eq(t.open_requests(), [])
  })
}

///|
async test "a request stays open when its turn is given up, its report refused or its tracker gone, and is settled by the corrected report" {
  trial(t => {
    let t = t.seven_followed()
    t.owner_asks([1], 20, "g1")
    guard t.once("delivered") is { "turn": Number(n, ..), .. } else {
      fail("nothing delivered")
    }
    t.runner(["resolve", n.to_int().to_string()]) |> ignore
    assert_eq(t.open_requests().length(), 1)
    // The tracker fails, then answers again: nothing is lost or repeated.
    let goal = @fs.read_text(t.db + ".goal")
    @fs.write_text(t.db + ".goal", "{}")
    t.owner_asks([2], 20, "g2")
    assert_eq(t.open_requests().length(), 1)
    @fs.write_text(t.db + ".goal", goal)
    t.briefing(["tick"]) |> ignore
    t.briefing(["tick"]) |> ignore
    assert_eq(t.open_requests().map(r => r.0), ["fixes#1", "fixes#2"])
    // A list that names no issue is refused, and settles nothing.
    t.answers_waiting({ "handled": ["the second"] })
    t.once("rejected") |> ignore
    assert_true(t.last_message().contains("fixes#1"), msg=t.last_message())
    assert_eq(t.open_requests().length(), 2)
    // The correction, with no list, settles what the refused turn showed.
    t.answers_waiting({})
    t.once("unchanged") |> ignore
    assert_eq(t.open_requests().map(r => r.0), ["fixes#1"])
    // Status names it; the mandate's end takes it.
    guard t.runner(["status"]) is { "requests": Array([open]), .. } else {
      fail("no requests in status")
    }
    assert_true(
      open is { "id": "ship", "count": 1, "issues": ["fixes#1"], .. },
      msg=open.stringify(),
    )
    t.briefing(["forget", "ship", "--revision", t.revision("ship")]) |> ignore
    assert_eq(t.open_requests(), [])
  })
}

///|
async test "handled settles nothing a person wrote after its turn was prepared" {
  trial(t => {
    let t = t.seven_followed()
    t.owner_asks([1], 20, "h1")
    guard t.once("delivered") is { "turn": Number(n, ..), .. } else {
      fail("nothing delivered")
    }
    t.owner_says(1, "and one more")
    t.repair_moves(1, "working", "h2")
    t.briefing(["tick"]) |> ignore
    assert_eq(t.open_requests().length(), 2)
    t.answers_waiting({ "handled": ["fixes#1"] })
    t.answer_turn("ship", n.to_int())
    t.pass() |> ignore
    assert_eq(t.open_requests(), [("fixes#1", "and one more")])
  })
}

///|
async test "an issue told by its state alone still has its open request named" {
  trial(t => {
    let t = t.seven_followed()
    t.owner_asks([1], 20, "n1")
    guard t.once("delivered") is { "turn": Number(n, ..), .. } else {
      fail("nothing delivered")
    }
    t.runner(["resolve", n.to_int().to_string()]) |> ignore
    // It lands, no news while the installation is awaited.
    t.repair_moves(1, "closed", "n2", reason="landed as c0ffee1")
    t.once("idle") |> ignore
    @fs.write_text(t.db + ".tool-version", "1.2.0")
    t.clock(5100000L)
    t.once("delivered") |> ignore
    let told = t.last_message()
    assert_true(told.contains("fixes#1 "), msg=told)
    assert_true(told.contains("still open on fixes#1;"), msg=told)
  })
}

///|
/// How long a comment that just fills the line of an issue of `ship` in a
/// turn's linked evidence is.
let fits : Int32 = 600 - "ship fixes#4 working — #1 owner: ".length()

///|
/// `n` characters whose last say what to do.
fn ending(n : Int32, action : String) -> String {
  String::make(n - action.length(), 'r') + action
}

///|
async test "without handled a report leaves open just the requests its evidence cut, a cut mark their author wrote being no cut" {
  trial(t => {
    let t = t.seven_followed()
    let over = ending(fits + 1, "ACT4")
    let long = ending(1223, "ACT5")
    for
      asked in [
        (1, "short"),
        (1, "I saw …[cut]"),
        (2, ending(300, "ACT2")),
        (3, ending(fits, "ACT3")),
        (4, over),
        (5, long),
      ] {
      t.owner_says(asked.0, asked.1)
    }
    t.repair_moves(1, "working", "c1")
    t.briefing(["tick"]) |> ignore
    assert_eq(t.open_requests().length(), 6)
    t.once("unchanged") |> ignore
    let shown = t.last_evidence()
    assert_true(shown.contains("ACT3"), msg=shown)
    assert_false(shown.contains("ACT4"), msg=shown)
    assert_eq(t.open_requests(), [("fixes#4", over), ("fixes#5", long)])
  })
}

///|
async test "a cut request alone is named with the command that reads it, waits for the installation's message, and goes only once handled" {
  trial(t => {
    let t = t.seven_followed()
    let long = ending(1223, "ACT1")
    t.owner_says(1, long)
    t.owner_says(2, "short")
    t.repair_moves(1, "working", "a1")
    t.briefing(["tick"]) |> ignore
    t.once("unchanged") |> ignore
    let named = "still open on fixes#1; `"
    let first = t.last_message()
    assert_true(first.contains(named), msg=first)
    assert_true(first.contains("runner requests ship"), msg=first)
    assert_eq(t.open_requests(), [("fixes#1", long)])
    // The tracker read again tells nothing twice, and nothing wakes for it.
    let told = t.messages()
    t.briefing(["tick"]) |> ignore
    t.clock(5000000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), told)
    @fs.write_text(t.db + ".tool-version", "1.2.0")
    t.clock(5100000L)
    t.answers_waiting({ "await": "linked", "handled": [] })
    t.once("unchanged") |> ignore
    assert_eq(t.messages(), told + 1)
    assert_true(t.last_message().contains(named), msg=t.last_message())
    assert_eq(t.open_requests(), [("fixes#1", long)])
    t.answers_waiting({ "await": "linked", "handled": ["fixes#1"] })
    t.owner_asks([2], 20, "a2")
    t.once("unchanged") |> ignore
    assert_false(t.last_message().contains(named), msg=t.last_message())
    assert_eq(t.open_requests().map(r => r.0), ["fixes#2"])
  })
}

///|
async test "a report without handled leaves an older request on the same issue open, named with the next one and the installation" {
  trial(t => {
    let t = t.seven_followed()
    t.answers_waiting({ "handled": [] })
    t.owner_asks([1], 20, "o1")
    t.once("unchanged") |> ignore
    let kept = t.open_requests()
    assert_eq(kept.length(), 1)
    // The older one is on the line again beside the new one, as context.
    t.answers_waiting({})
    t.owner_says(1, "and a second")
    t.repair_moves(1, "working", "o2")
    t.briefing(["tick"]) |> ignore
    t.once("unchanged") |> ignore
    assert_true(t.last_evidence().contains(kept[0].1), msg=t.last_evidence())
    let named = "still open on fixes#1; `"
    assert_true(t.last_message().contains(named), msg=t.last_message())
    assert_eq(t.open_requests(), kept)
    let told = t.messages()
    @fs.write_text(t.db + ".tool-version", "1.2.0")
    t.clock(5100000L)
    t.answers_waiting({ "await": "linked" })
    t.once("unchanged") |> ignore
    assert_eq(t.messages(), told + 1)
    assert_true(t.last_message().contains(named), msg=t.last_message())
    assert_eq(t.open_requests(), kept)
    // Told twice, it is named no more, however many come after it.
    // An empty list keeps it and the new one.
    t.answers_waiting({ "await": "linked", "handled": [] })
    t.owner_says(1, "and a third")
    t.repair_moves(1, "working", "o3")
    t.briefing(["tick"]) |> ignore
    t.once("unchanged") |> ignore
    assert_false(t.last_message().contains(named), msg=t.last_message())
    assert_eq(t.open_requests(), [kept[0], ("fixes#1", "and a third")])
  })
}

///|
async test "a correction told a newer request on the same issue settles both, and calls neither still open" {
  trial(t => {
    let t = t.seven_followed()
    t.owner_asks([1], 20, "c1")
    guard t.once("delivered") is { "turn": Number(n, ..), .. } else {
      fail("nothing delivered")
    }
    t.owner_says(1, "and a second")
    t.repair_moves(1, "working", "c2")
    t.briefing(["tick"]) |> ignore
    t.answers_waiting({ "handled": ["the first"] })
    t.answer_turn("ship", n.to_int())
    t.pass() |> ignore
    assert_eq(t.open_requests().length(), 2)
    t.answers_waiting({})
    t.once("unchanged") |> ignore
    let corrected = t.last_message()
    assert_true(corrected.contains("and a second"), msg=corrected)
    assert_false(corrected.contains("still open on"), msg=corrected)
    assert_eq(t.open_requests(), [])
  })
}

///|
/// The store as 0.1.54 left it with turn `turn` delivered: it kept every
/// request the turn's evidence gave whole on `issue` as that turn's, an
/// older one too. This build opens it next.
async fn Trial::shown_by_0_1_54(
  self : Trial,
  turn : Int32,
  issue : String,
) -> Unit {
  let step = @core.migrations
    .search_by(m => m.contains("UPDATE requests SET turn=NULL"))
    .unwrap_or(@core.migrations.length())
  self.sql("UPDATE requests SET turn=\{turn} WHERE topic='\{issue}'")
  for undo in before_landings_stay {
    self.sql(undo)
  }
  self.sql("PRAGMA user_version = \{step}")
}

///|
async test "a turn 0.1.54 delivered, answered after the upgrade, leaves the older request on its issue open, named with the installation" {
  @async.with_task_group(group => {
    let none : Map[String, Json] = Map([])
    // What the answer says it handled, and which of the two it leaves: the
    // first on the issue the second is on, or on one of its own.
    for
      c in [
        (none, 1, [0]),
        ({ "handled": [] }, 1, [0, 1]),
        ({ "handled": ["fixes#1"] }, 1, []),
        (none, 2, [0]),
      ] {
      let (handled, second, left) = c
      group.spawn_bg(() => {
        trial(t => {
          let t = t.seven_followed()
          t.answers_waiting({ "handled": [] })
          t.owner_asks([1], 20, "u1")
          t.once("unchanged") |> ignore
          t.owner_says(second, "and a second")
          t.repair_moves(second, "working", "u2")
          t.briefing(["tick"]) |> ignore
          guard t.once("delivered") is { "turn": Number(n, ..), .. } else {
            fail("nothing delivered")
          }
          let both = t.open_requests()
          assert_eq(both.length(), 2)
          let told = t.messages()
          t.shown_by_0_1_54(n.to_int(), "fixes#\{second}")
          t.answers_waiting(handled)
          t.answer_turn("ship", n.to_int())
          t.once("unchanged") |> ignore
          let left = left.map(i => both[i])
          assert_eq(t.open_requests(), left)
          t.once("idle") |> ignore
          assert_eq(t.messages(), told)
          @fs.write_text(t.db + ".tool-version", "1.2.0")
          t.clock(5100000L)
          t.answers_waiting({ "await": "linked", "handled": [] })
          t.once("unchanged") |> ignore
          let installed = t.last_message()
          assert_eq(
            installed.contains("still open on fixes#1"),
            !left.is_empty(),
            msg=installed,
          )
          t.once("idle") |> ignore
          assert_eq(t.messages(), told + 1)
          assert_eq(t.open_requests(), left)
        })
      })
    }
  })
}

///|
async test "a correction of a turn 0.1.54 delivered settles after the upgrade what that turn was first to show, and leaves the older request" {
  trial(t => {
    let t = t.seven_followed()
    t.answers_waiting({ "handled": [] })
    t.owner_asks([1], 20, "v1")
    t.once("unchanged") |> ignore
    let older = t.open_requests()
    t.owner_says(1, "and a second")
    t.repair_moves(1, "working", "v2")
    t.briefing(["tick"]) |> ignore
    t.answers_waiting({ "handled": ["the second"] })
    t.once("rejected") |> ignore
    guard t.once("delivered") is { "turn": Number(n, ..), .. } else {
      fail("no correction delivered")
    }
    t.shown_by_0_1_54(n.to_int(), "fixes#1")
    t.answers_waiting({})
    t.answer_turn("ship", n.to_int())
    t.once("unchanged") |> ignore
    assert_eq(t.open_requests(), older)
  })
}
