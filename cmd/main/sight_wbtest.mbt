///|
/// The calls of a pass, each as its last word that says what it asks: the
/// watch's `do`, a question's own `do`, or a call asked as before.
async fn Trial::rex_steps(self : Trial) -> Array[String] {
  self
  .rex_lines()
  .map(l => {
    if l.contains("-e LUA:program_status ") {
      "sight"
    } else if l.has_prefix("do ") {
      "watch"
    } else if l.has_prefix("block inspect") {
      "inspect"
    } else if l.contains(" program_status ") {
      "status"
    } else if l.contains(" title ") {
      "title"
    } else {
      l.split(" ").next().unwrap().to_owned()
    }
  })
}

///|
/// What a question's decision asks when its own `do` gives no verdict.
let four : Array[String] = ["whoami", "inspect", "status", "title"]

///|
/// A change between the watch of a pass and the decision to type its due
/// question: `change`, a shell script of the stand-in's trial, on a block
/// `state` when watched; then what the pass came to, the start of why it
/// deferred, the calls after the watch's one, and the wait to the next try.
priv struct Change {
  name : String
  state : String
  change : String
  outcome : String
  why : String
  calls : Array[String]
  wait : Int64
}

///|
let changes : Array[Change] = {
  let sight = ["sight"]
  let row = (name, state, change, outcome, why, calls, wait) => {
    let c : Change = { name, state, change, outcome, why, calls, wait, }
    c
  }
  let busy = "its block is busy"
  let other = "its block's Codex does not name"
  let program = "its block does not show codex now"
  [
    row("still busy", "working", "", "deferred", busy, sight, 300000L),
    row(
      "becomes busy", "idle", "echo working > $TRIAL.rex-state.block:a", "deferred",
      busy, sight, 300000L,
    ),
    row(
      "becomes free", "working", "echo idle > $TRIAL.rex-state.block:a", "delivered",
      "", sight, 0L,
    ),
    row(
      "another conversation", "idle", "echo thread-b > $TRIAL.rex-thread.block:a",
      "deferred", other, sight, 60000L,
    ),
    row(
      "another process set the title", "idle", "echo 999 > $TRIAL.rex-titled.block:a",
      "deferred", other, sight, 60000L,
    ),
    row(
      "another app", "working", "echo claude > $TRIAL.rex-app.block:a", "deferred",
      program, sight, 60000L,
    ),
    row(
      "a shell", "idle", "echo none > $TRIAL.rex-app.block:a", "deferred", program,
      sight, 60000L,
    ),
    row(
      "moved to another session",
      "idle",
      "echo session:other > $TRIAL.rex-session.block:a",
      "deferred",
      other,
      ["sight", ..four],
      60000L,
    ),
    row(
      "another host",
      "idle",
      "echo host-other > $TRIAL.rex-host",
      "deferred",
      "another Rex server",
      ["sight", "whoami"],
      60000L,
    ),
    row(
      "disconnected",
      "idle",
      ": > $TRIAL.rex-down",
      "deferred",
      "its Rex server did not answer",
      ["sight", "whoami"],
      60000L,
    ),
    row(
      "refused, busy",
      "working",
      "echo fail > $TRIAL.rex-do",
      "deferred",
      busy,
      ["sight", ..four],
      300000L,
    ),
    row(
      "failed after a whole answer, busy",
      "working",
      "echo late > $TRIAL.rex-do",
      "deferred",
      busy,
      ["sight", ..four],
      300000L,
    ),
    row(
      "no JSON, busy",
      "working",
      "echo garbage > $TRIAL.rex-do",
      "deferred",
      busy,
      ["sight", ..four],
      300000L,
    ),
    row(
      "part of an answer, free",
      "idle",
      "echo partial > $TRIAL.rex-do",
      "delivered",
      "",
      ["sight", ..four],
      0L,
    ),
  ]
}

///|
async test "a due question is decided by one fresh Rex call after the watch's, whatever changed between; no verdict is asked as before, and it is typed once when its block shows it free" {
  trials(changes, (t, c) => {
    let t = t.with_tool()
    t.installed_waiter("app", lead="the store's size", state=c.state)
    @fs.write_text(t.db + ".rex-after-do", c.change)
    t.rex_lines() |> ignore
    t.clock(1900000L)
    let out = t.once(c.outcome)
    let calls = t.rex_steps()
    assert_eq(calls, ["watch", ..c.calls], msg=c.name)
    if c.outcome == "deferred" {
      assert_true(
        out is { "deferred": String(why), .. } && why.has_prefix(c.why),
        msg="\{c.name}: \{out.stringify()}",
      )
      assert_eq(t.messages(), 1, msg=c.name)
      assert_eq(t.due_at("app"), 1900000L + c.wait, msg=c.name)
      // As it was, its conversation free: typed at the next try, once.
      for
        left in [
          "do", "down", "host", "app.block:a", "titled.block:a", "session.block:a",
        ] {
        if @fs.exists("\{t.db}.rex-\{left}") {
          @fs.remove("\{t.db}.rex-\{left}")
        }
      }
      t.shows("block:a", "thread-a")
      @fs.write_text(t.db + ".rex-state.block:a", "idle")
      t.clock(1900000L + c.wait - 1L)
      t.once("idle") |> ignore
      t.clock(1900000L + c.wait)
      t.rex_lines() |> ignore
      t.once("delivered") |> ignore
      assert_eq(t.rex_steps(), ["watch", "sight"], msg=c.name)
    }
    assert_eq(t.naming("the store's size"), 1, msg=c.name)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2, msg=c.name)
  })
}

///|
async test "a block closed between the watch and a due question's decision stops its mandate only by the verified host's unscoped inspect, nothing typed" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("app", lead="the store's size")
    @fs.write_text(t.db + ".rex-after-do", ": > $TRIAL.rex-blocks")
    t.rex_lines() |> ignore
    t.clock(1900000L)
    t.once("superseded") |> ignore
    assert_eq(t.rex_steps(), ["watch", "sight", "whoami", "inspect"])
    assert_eq(t.shown("app"), "stopped")
    assert_eq(t.messages(), 1)
  })
}

///|
async test "a server that refuses `rex do` is not asked it again for a due question, in the refused pass or a skipped one; answering again, it is" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("app", lead="the store's size", state="working")
    @fs.write_text(t.db + ".rex-do", "fail")
    t.rex_lines() |> ignore
    let before = ["whoami", "inspect", "title"]
    for i, watch in [["watch", ..before], before] {
      t.clock(1900000L + i.to_int64() * 300000L)
      t.once("deferred") |> ignore
      assert_eq(t.rex_steps(), [..watch, ..four])
    }
    @fs.remove(t.db + ".rex-do")
    t.clock(2500000L)
    t.once("deferred") |> ignore
    assert_eq(t.rex_steps(), ["watch", "sight"])
  })
}

///|
async test "work that is no question is typed into a busy block as before, by whoami, inspect, program status and title" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "app") |> ignore
    @fs.write_text(t.db + ".rex-state.block:a", "working")
    t.rex_lines() |> ignore
    t.once("delivered") |> ignore
    assert_eq(t.rex_steps(), ["watch", ..four])
  })
}
