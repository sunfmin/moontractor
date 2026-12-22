///|
/// This trial with programs `names` on its PATH whose `--version` prints
/// what `.<name>-version`, or else `.tool-version`, holds: the installed
/// build a wait awaits. Each run
/// adds its name to `.tool-calls`; while `.tool-hold` names it, a run makes
/// `.tool-held` and waits for that to go before it answers.
async fn Trial::with_tool(
  self : Trial,
  names~ : Array[String] = ["tool"],
) -> Trial {
  let bin = self.db + ".bin"
  @fs.mkdir(bin)
  for name in names {
    @fs.write_text(
      bin + "/" + name,
      (
        #|#!/bin/sh
        #|basename "$0" >> "$TRIAL.tool-calls"
        #|if [ "$(cat "$TRIAL.tool-hold" 2>/dev/null)" = "$(basename "$0")" ]; then
        #|  : > "$TRIAL.tool-held"
        #|  while [ -e "$TRIAL.tool-hold" ]; do sleep 0.02; done
        #|fi
        #|own="$TRIAL.$(basename "$0")-version"
        #|[ -e "$own" ] || own="$TRIAL.tool-version"
        #|[ -e "$own" ] || exit 127
        #|echo "tool $(cat "$own")"
      ),
    )
    @process.run("chmod", ["+x", bin + "/" + name]) |> ignore
  }
  { ..self, path: bin + ":" + self.path, }
}

///|
/// The programs run with `--version` since the last call, by name.
async fn Trial::tool_calls(self : Trial) -> Map[String, Int32] {
  let path = self.db + ".tool-calls"
  let calls : Map[String, Int32] = Map([])
  if !@fs.exists(path) {
    return calls
  }
  for line in @fs.read_text(path).split("\n") {
    if line != "" {
      calls[line.to_owned()] = calls.get(line.to_owned()).unwrap_or(0) + 1
    }
  }
  @fs.remove(path)
  calls
}

///|
/// App#1 as the tracker shows it, changed at event `n`: its status, its
/// comments (`[by, text]`) and the waits it declared (`[on, met]`).
async fn Trial::issue(
  self : Trial,
  n : Int32,
  status~ : String = "working",
  comments~ : Array[(String, String)] = [],
  waits~ : Array[(String, String?)] = [],
) -> Unit {
  let issue : Json = {
    "checkout": "app",
    "number": 1,
    "status": Json::string(status),
    "reason": Json::null(),
    "comments": Json::array(
      comments.map(c => {
        "by": Json::string(c.0),
        "text": Json::string(c.1),
        "at": 1,
      }),
    ),
    "waits": Json::array(
      waits.map(w => {
        "on": Json::string(w.0),
        "why": "declared",
        "met": match w.1 {
          Some(m) => Json::string(m)
          None => Json::null()
        },
      }),
    ),
  }
  @fs.write_text(self.db + ".issue", issue.stringify())
  @fs.write_text(
    self.db + ".events",
    "{\"changes\":[{\"kind\":\"issue\",\"checkout\":\"app\",\"number\":1}],\"cursor\":\"c\{n}\"}",
  )
}

///|
/// The messages queued for thread-a so far.
async fn Trial::messages(self : Trial) -> Int32 {
  self.queued("thread-a").length()
}

///|
/// Mandate `id`, made in block:a's conversation, following the stand-in
/// tracker's one issue from a read baseline.
async fn Trial::bound_waiter(self : Trial, id : String) -> Map[String, String] {
  self.issue(0)
  self.conversation("block:a", "thread-a")
  let here = self.in_rex("block:a", "thread-a")
  self.create_in(here, id) |> ignore
  self.briefing(["follow", id, "--source", "app#1", "--revision", "1"])
  |> ignore
  self.briefing(["tick"]) |> ignore
  here
}

///|
async test "a release wait calls no one through noise and wakes once for a blocker and once for the installation" {
  trial(t => {
    let t = t.with_tool()
    let here = t.bound_waiter("ship")
    // A tracker of 30 issues, and a grant to write it.
    for n in 1..<=30 {
      t.seed(n, "Earlier work number \{n}", status="closed")
    }
    t.runner(["grant", "ship", "--checkout", "fixes", "--revision", "1"])
    |> ignore
    t.once("delivered") |> ignore
    let first = t.queued("thread-a")[0]
    assert_true(@utf8.encode(first).length() <= 2048, msg=first)
    assert_true(
      first.contains("You may now ask for one write to fixes"),
      msg=first,
    )
    assert_false(first.contains("Earlier work"), msg=first)
    t.reply_to(here, "ship", first, {
      "fact": "tool 1.1 is installed and lacks the fix",
      "next": "verify once 1.2 is installed",
      "status": "waiting",
      "await": "installed:tool>=1.2",
    })
    |> ignore
    t.once("waiting") |> ignore
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    // Noise: six minutes and two days of nothing, factorium's log, a
    // worker's progress note, the echo of a write of ours, and status
    // churn while the work is under way. Each pass is a new process.
    for at in [1060000L, 1180000L, 1360000L, 1000000L + 2L * 86400000L] {
      t.clock(at)
      t.once("idle") |> ignore
    }
    let noise = [
      [("factorium", "review-growth: 16.2 lines over the allowance")],
      [
        ("factorium", "review-growth: 16.2 lines over the allowance"),
        ("worker w1", "Reproduced; working on it"),
      ],
      [
        ("factorium", "review-growth: 16.2 lines over the allowance"),
        ("worker w1", "Reproduced; working on it"),
        ("owner", "Evidence from the moontractor runner, moontractor-action: 1"),
      ],
    ]
    for i, comments in noise {
      t.issue(i + 1, status="working", comments~)
      t.once("idle") |> ignore
    }
    t.issue(4, status="landing", comments=noise[2])
    t.once("idle") |> ignore
    t.issue(5, status="working", comments=noise[2])
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    assert_false(@fs.exists(t.db + ".effects"))
    let state = t.runner(["status"])
    assert_true(
      state is { "plans": [{ "awaits": String(what), .. }], .. } &&
      !state.stringify().contains("due_ms") &&
      what.contains("tool>=1.2") &&
      what.contains("tool 1.1.0"),
      msg=state.stringify(),
    )
    // A real blocker wakes it once; its repair is filed.
    t.issue(6, status="ready", comments=noise[2], waits=[("api#2", None)])
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    let second = t.queued("thread-a")[1]
    assert_true(@utf8.encode(second).length() <= 1024, msg=second)
    assert_true(second.contains("app#1"), msg=second)
    // The same grant as the last turn's: no tracker notice again.
    assert_false(second.contains("tracker grant"), msg=second)
    assert_false(second.contains("ask for one write"), msg=second)
    t.reply_to(here, "ship", second, {
      "fact": "app#1 now waits on api#2, which ships the cursor fix",
      "next": "verify once 1.2 is installed",
      "status": "waiting",
      "await": "installed:tool>=1.2",
      "tracker": "open",
      "tracker_title": "Ship the cursor fix in tool 1.2",
      "tracker_seen": "tool --version printed tool 1.1.0; app#1 waits on api#2",
      "tracker_do": "release tool 1.2 with the cursor fix",
      "tracker_check": "tool --version prints 1.2 and the replay passes",
      "tracker_why": "the mandate verifies only on 1.2",
    })
    |> ignore
    assert_true(
      t.once("unchanged") is { "tracker": { "status": "done", .. }, .. },
    )
    assert_eq(t.effects(), "added 31\n")
    t.clock(1000000L + 2L * 86400000L + 360000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    // The installation, checked on this host: one wake, then verified.
    @fs.write_text(t.db + ".tool-version", "1.2.0")
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 3)
    let third = t.queued("thread-a")[2]
    assert_true(third.contains("This host now has tool 1.2.0"), msg=third)
    let (_, out, _) = run(["changes", "--db", t.db], exe=t.exe)
    let answer : @core.Answer = @json.from_json(@json.parse(out))
    guard answer is Changes(changes~, ..) else { fail(out) }
    let awaited = changes
      .iter()
      .filter(c => c.contains("\"kind\":\"await\""))
      .count()
    assert_eq(awaited, 1, msg=out)
    t.reply_to(here, "ship", third, checked) |> ignore
    t.once("verified") |> ignore
    assert_eq(t.shown("ship"), "completed")
    t.once("idle") |> ignore
    assert_eq(t.messages(), 3)
    assert_false(@fs.exists(t.db + ".effects"))
  })
}

///|
async test "an appointment still calls at its time, an owner's update wakes once and an owner's wait does not" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "explore") |> ignore
    t.once("delivered") |> ignore
    t.reply_to(here, "explore", t.queued("thread-a")[0], {
      "fact": "a second path needs a look later",
      "next": "explore it",
      "status": "waiting",
      "wake_seconds": 900,
    })
    |> ignore
    t.once("waiting") |> ignore
    // An appointment pending is what it waits for: it awaits nothing else.
    let state = t.runner(["status"])
    assert_false(
      state is { "plans": [{ "awaits": _, .. }], .. },
      msg=state.stringify(),
    )
    t.clock(1899999L)
    t.once("idle") |> ignore
    t.clock(1900000L)
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    t.reply_to(here, "explore", t.queued("thread-a")[1], {
      "fact": "explored",
      "next": "await the owner",
      "status": "waiting",
      "await": "owner",
    })
    |> ignore
    t.once("waiting") |> ignore
    let report = (status : String, key : String) => {
      invoke(t.exe, t.db, [
        "report",
        "explore",
        "--revision",
        t.revision("explore"),
        "--key",
        key,
        "--fact",
        "owner note",
        "--next",
        "go on",
        "--status",
        status,
      ])
    }
    // The owner's own wait: as the agent's, it calls no one.
    report("waiting", "w") |> ignore
    t.once("idle") |> ignore
    t.clock(1900000L + 86400000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    // The owner's update: one message.
    report("ready", "r") |> ignore
    t.once("delivered") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), 3)
    assert_true(
      t.queued("thread-a")[2].contains("The owner reports “owner note”"),
    )
  })
}

///|
async test "an await nothing could show is refused, and corrected once" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "lone") |> ignore
    t.once("delivered") |> ignore
    t.reply_to(here, "lone", t.queued("thread-a")[0], {
      "fact": "f",
      "next": "n",
      "status": "waiting",
      "await": "linked",
    })
    |> ignore
    assert_true(
      t.once("rejected") is { "refused": String(why), .. } &&
      why.contains("needs a followed source"),
    )
    t.once("delivered") |> ignore
    assert_true(
      t.queued("thread-a")[1].contains("Your last report was not accepted"),
    )
  })
}

///|
async test "an origin that cannot be shown defers a linked wake a minute at a time, keeps it, and delivers it once" {
  trial(t => {
    let here = t.bound_waiter("hold")
    t.once("delivered") |> ignore
    t.reply_to(here, "hold", t.queued("thread-a")[0], {
      "fact": "waiting for the build",
      "next": "verify the build",
      "status": "waiting",
    })
    |> ignore
    t.once("waiting") |> ignore
    // Codex in the block shows another thread: nothing can be queued.
    t.shows("block:a", "thread-other")
    t.issue(1, comments=[("owner", "build R17 published")])
    t.once("deferred") |> ignore
    // What a delivery asks of the block, apart from the closure check
    // each pass makes.
    let probes = () => {
      @fs.read_text(t.db + ".rex-calls").split("program_status").count()
    }
    let before = probes()
    // The same evidence, the same clock: no attempt, no delivery probe, no
    // model, pass after pass, each a new process as after a restart.
    for _ in 0..<5 {
      t.once("idle") |> ignore
    }
    assert_eq(probes(), before)
    t.clock(1059999L)
    t.once("idle") |> ignore
    t.clock(1060000L)
    t.once("deferred") |> ignore
    let state = t.runner(["status"])
    assert_true(
      state is { "attempts": attempts, .. } &&
      attempts.stringify().split("\"deferred\"").count() - 1 == 2,
      msg=state.stringify(),
    )
    // Shown again: the kept evidence is delivered once.
    t.shows("block:a", "thread-a")
    t.clock(1120000L)
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    assert_true(
      t.queued("thread-a")[1].contains("build R17 published"),
      msg=t.queued("thread-a")[1],
    )
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    assert_false(@fs.exists(t.db + ".effects"))
  })
}

///|
async test "a burst of evidence while a turn is out wakes the next turn once" {
  trial(t => {
    let here = t.bound_waiter("burst")
    t.once("delivered") |> ignore
    let first = t.queued("thread-a")[0]
    for n in 1..<=3 {
      t.issue(n, comments=[("owner", "note \{n}")])
      t.once("idle") |> ignore
    }
    t.reply_to(here, "burst", first, {
      "fact": "f",
      "next": "n",
      "status": "waiting",
    })
    |> ignore
    t.once("waiting") |> ignore
    t.once("delivered") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    assert_true(t.queued("thread-a")[1].contains("note 3"))
  })
}

///|
/// Mandate `id` waiting with its first turn out, `comments` appended to its
/// issue one tick each (`apart`) or all before one tick, then answered: the
/// message that wakes it and its turn's details, after which a replay and a
/// restart deliver nothing more.
async fn Trial::comments_while_out(
  self : Trial,
  id : String,
  comments : Array[(String, String)],
  apart~ : Bool,
) -> (String, String) {
  let here = self.bound_waiter(id)
  self.once("delivered") |> ignore
  let first = self.queued("thread-a")[0]
  for i in 1..<=comments.length() {
    if apart || i == comments.length() {
      self.issue(i, comments=comments[:i].to_owned())
      self.once("idle") |> ignore
    }
  }
  assert_eq(self.messages(), 1)
  self.reply_to(here, id, first, {
    "fact": "f",
    "next": "n",
    "status": "waiting",
  })
  |> ignore
  self.once("waiting") |> ignore
  self.once("delivered") |> ignore
  for _ in 0..<2 {
    self.once("idle") |> ignore
  }
  assert_eq(self.messages(), 2)
  let woke = self.queued("thread-a")[1]
  let details = self
    .from(here, ["runner", "turn", id, "--turn", named(woke)])
    .stringify()
  (woke, details)
}

///|
async test "every comment a turn missed reaches the next one in order, by its author, once" {
  let said = [
    ("owner", "Please measure cold start"),
    ("owner", "and read peak memory"),
  ]
  for apart in [true, false] {
    trial(t => {
      let (woke, details) = t.comments_while_out("both", said, apart~)
      let cold = woke.find("Please measure cold start")
      let peak = woke.find("and read peak memory")
      assert_true(
        cold is Some(c) && peak is Some(p) && c < p,
        msg="apart=\{apart}: \{woke}",
      )
      assert_eq(woke.split("the owner wrote").count() - 1, 1, msg=woke)
      assert_true(details.contains("Please measure cold start"), msg=details)
      assert_true(details.contains("and read peak memory"), msg=details)
    })
  }
}

///|
async test "one comment alone is told once, routine notes wake no one, and comments past the bound are counted with how to read them" {
  trial(t => {
    let (woke, _) = t.comments_while_out(
      "one",
      [("owner", "Please measure cold start")],
      apart=true,
    )
    assert_true(
      woke.contains("the owner wrote on app#1: “Please measure cold start”"),
      msg=woke,
    )
    assert_false(woke.contains("earlier"), msg=woke)
  })
  trial(t => {
    let here = t.bound_waiter("routine")
    t.once("delivered") |> ignore
    t.reply_to(here, "routine", t.queued("thread-a")[0], {
      "fact": "f",
      "next": "n",
      "status": "waiting",
    })
    |> ignore
    t.once("waiting") |> ignore
    t.issue(1, comments=[
      ("factorium", "review-growth: 16.2 lines over the allowance"),
      ("worker w1", "Reproduced; working on it"),
    ])
    for _ in 0..<3 {
      t.once("idle") |> ignore
    }
    assert_eq(t.messages(), 1)
  })
  trial(t => {
    let said = (1)
      .until(6, inclusive=true)
      .map(n => ("owner", "request \{n}"))
      .collect()
    let (woke, details) = t.comments_while_out("many", said, apart=false)
    for n in 4..<=6 {
      assert_true(woke.contains("request \{n}"), msg=woke)
    }
    assert_false(woke.contains("request 1”"), msg=woke)
    assert_true(
      woke.contains(
        "3 earlier comments there not shown here (`factorium issue show app 1`)",
      ),
      msg=woke,
    )
    assert_true(details.contains("#4 owner: request 4"), msg=details)
  })
}

///|
async test "a comment cut in the turn's details points to where it is whole, and nothing else does" {
  let pointer = "(`factorium issue show app 1`)"
  let tail = "MEASURE-P95"
  // One long comment: its tail lost from the details, the pointer given,
  // and the pointed issue holds it.
  trial(t => {
    let long = "Please run the suite. ".repeat(30) + tail
    let (woke, details) = t.comments_while_out(
      "long",
      [("owner", long)],
      apart=true,
    )
    assert_false(details.contains(tail), msg=details)
    assert_true(
      woke.contains("the end of the last cut off here \{pointer}"),
      msg=woke,
    )
    assert_true(@fs.read_text(t.db + ".issue").contains(tail))
  })
  // A whole short comment ending in its own ellipsis: no cut is told.
  trial(t => {
    let (woke, details) = t.comments_while_out(
      "dots",
      [("owner", "Then we wait…")],
      apart=true,
    )
    assert_true(woke.contains("“Then we wait…”"), msg=woke)
    assert_false(woke.contains("cut off"), msg=woke)
    assert_false(details.contains("[cut]"), msg=details)
  })
  // Cut for the message only: the details hold it whole, no pointer.
  trial(t => {
    let mid = "Please run the suite. ".repeat(12) + tail
    let (woke, details) = t.comments_while_out(
      "mid",
      [("owner", mid)],
      apart=true,
    )
    assert_true(details.contains(tail), msg=details)
    assert_false(woke.contains(tail), msg=woke)
    assert_false(woke.contains("issue show"), msg=woke)
  })
  // Earlier whole comments dropped and the newest cut: one pointer for both.
  trial(t => {
    let said = [
      ("owner", "request 1"),
      ("owner", "request 2"),
      ("owner", "Please run the suite. ".repeat(30) + tail),
    ]
    let (woke, details) = t.comments_while_out("both", said, apart=false)
    assert_false(details.contains(tail), msg=details)
    assert_true(
      woke.contains(
        "2 earlier comments there not shown here and the end of the last cut off here \{pointer}",
      ),
      msg=woke,
    )
    assert_eq(woke.split("issue show").count() - 1, 1, msg=woke)
  })
}

///|
/// Mandate `id` whose first turn showed one owner comment, kept as 0.1.16
/// kept it, without its place, when `unnumbered`; then `new` short
/// comments in one tick while it is out, and its answer: the message that
/// wakes it and its turn's details, after which a replay and a restart
/// deliver nothing more.
async fn Trial::after_one(
  self : Trial,
  id : String,
  new : Int32,
  unnumbered~ : Bool,
) -> (String, String) {
  let here = self.bound_waiter(id)
  let said = [("owner", "zero")]
  self.issue(1, comments=said)
  self.once("delivered") |> ignore
  let first = self.queued("thread-a")[0]
  assert_true(first.contains("“zero”"), msg=first)
  if unnumbered {
    self.sql(
      "UPDATE attempts SET context=replace(context,'#1 owner:','owner:')",
    )
  }
  for n in 1..<=new {
    said.push(("owner", "r\{n}"))
  }
  self.issue(2, comments=said)
  self.once("idle") |> ignore
  self.reply_to(here, id, first, {
    "fact": "f",
    "next": "n",
    "status": "waiting",
  })
  |> ignore
  self.once("waiting") |> ignore
  self.once("delivered") |> ignore
  for _ in 0..<2 {
    self.once("idle") |> ignore
  }
  assert_eq(self.messages(), 2)
  let woke = self.queued("thread-a")[1]
  let details = self
    .from(here, ["runner", "turn", id, "--turn", named(woke)])
    .stringify()
  (woke, details)
}

///|
async test "a conversation last shown an unnumbered comment is told every new one kept, and where to read the rest when it cannot tell" {
  for unnumbered in [false, true] {
    for new in [2, 3, 4] {
      trial(t => {
        let (woke, details) = t.after_one("m", new, unnumbered~)
        let say = "unnumbered=\{unnumbered} new=\{new}: \{woke}"
        let told = (1)
          .until(new, inclusive=true)
          .filter(n => woke.contains("“r\{n}”"))
          .collect()
        let kept = (1).until(new, inclusive=true).filter(n => n > new - 3)
        assert_eq(told, kept.collect(), msg=say)
        assert_false(woke.contains("“zero”"), msg=say)
        assert_eq(woke.split("the owner wrote").count() - 1, 1, msg=say)
        for n in kept {
          assert_true(details.contains("owner: r\{n}"), msg=details)
        }
        let pointer = "(`factorium issue show app 1`)"
        match (new, unnumbered) {
          (4, false) =>
            assert_true(
              woke.contains("1 earlier comment there not shown here \{pointer}"),
              msg=say,
            )
          (4, true) =>
            assert_true(
              woke.contains(
                "earlier comments there may not be shown here \{pointer}",
              ),
              msg=say,
            )
          _ => assert_false(woke.contains("earlier"), msg=say)
        }
      })
    }
  }
}

///|
/// Mandate `id`, made in block `b`'s conversation (with `options`), that
/// waits for `program` past 1.0.0, or as `wait` names it, once its first
/// turn is answered.
async fn Trial::awaiting(
  self : Trial,
  id : String,
  program : String,
  b : String,
  options~ : Array[String] = [],
  wait~ : String = "installed:\{program}>1.0.0",
) -> Unit {
  self.reply({
    "fact": "1.0.0 lacks the fix",
    "next": "verify once the release is installed",
    "status": "waiting",
    "await": Json::string(wait),
  })
  self.conversation("block:" + b, "thread-" + b)
  self.from(
    self.in_rex("block:" + b, "thread-" + b),
    [
      "mandate", "create", id, "--key", "open", "--words", "Review", "--outcome",
      "Validated", "--scope", "Samples", "--criterion", "Verify", "--next", "Start",
      ..options,
    ],
  )
  |> ignore
  self.runner(["enable", id]) |> ignore
  self.settle()
}

///|
/// The `await` changes the store holds, each as its id and what was seen.
async fn Trial::awaited(self : Trial) -> Array[String] {
  let (_, out, _) = run(["changes", "--db", self.db], exe=self.exe)
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Changes(changes~, ..) else { fail(out) }
  changes.iter().filter(c => c.contains("\"kind\":\"await\"")).to_array()
}

///|
async test "installation waits of stopped, origin-closed, completed and expired mandates run no program, and a waiting peer is woken once by its installation" {
  trial(t => {
    let t = t.with_tool(names=["tool", "tool-s", "tool-o", "tool-c", "tool-x"])
    @fs.write_text(t.db + ".tool-version", "1.0.0")
    t.awaiting("p", "tool", "a")
    t.awaiting("s", "tool-s", "b")
    t.awaiting("o", "tool-o", "c")
    t.awaiting("c", "tool-c", "d")
    t.awaiting("x", "tool-x", "e", options=["--deadline", "2000"])
    t.tool_calls() |> ignore
    let every : Map[String, Int32] = {
      "tool": 1,
      "tool-s": 1,
      "tool-o": 1,
      "tool-c": 1,
      "tool-x": 1,
    }
    t.once("idle") |> ignore
    assert_eq(t.tool_calls(), every)
    // Stopped by the owner, its origin closed, completed with its evidence,
    // and past its deadline.
    let end = (verb : String, id : String) => {
      invoke(t.exe, t.db, [
        verb,
        id,
        "--revision",
        t.revision(id),
        "--key",
        verb,
      ])
      |> ignore
    }
    end("stop", "s")
    t.close_block("block:c")
    invoke(t.exe, t.db, [
      "report",
      "c",
      "--key",
      "evidence",
      "--revision",
      t.revision("c"),
      "--fact",
      "checked by hand",
      "--check",
      "1",
      "--validation",
      "test",
      "--reference",
      "run.csv:1",
      "--next",
      "finish",
      "--status",
      "ready",
    ])
    |> ignore
    end("finish", "c")
    t.once("idle") |> ignore
    t.clock(2000000L)
    for id in ["s", "o", "c", "x"] {
      assert_true(
        t.shown(id) is ("stopped" | "completed" | "expired"),
        msg=id + " " + t.shown(id),
      )
    }
    t.tool_calls() |> ignore
    // Each pass, a new runner, asks only the peer's program.
    for i in 1..<=3 {
      t.clock(2000000L + i.to_int64() * 60000L)
      t.once("idle") |> ignore
      assert_eq(t.tool_calls(), { "tool": 1 })
    }
    // The releases come: only the peer is woken, once, across passes.
    let delivered = @fs.read_text(t.db + ".deliver-calls")
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.clock(2300000L)
    assert_true(t.pass() is { "runner": "delivered", "id": "p", .. })
    assert_eq(t.tool_calls(), { "tool": 1 })
    for i in 1..<=2 {
      t.clock(2300000L + i.to_int64() * 60000L)
      t.once("idle") |> ignore
    }
    assert_eq(t.tool_calls(), {})
    assert_eq(t.awaited().length(), 1, msg=t.awaited().join("\n"))
    assert_true(t.awaited()[0].contains("\"id\":\"p\""), msg=t.awaited()[0])
    let sent = @fs.read_text(t.db + ".deliver-calls")
    assert_eq(
      sent.split("\n").filter(l => l != "").count(),
      delivered.split("\n").filter(l => l != "").count() + 1,
      msg=sent,
    )
    for id in ["s", "o", "c", "x"] {
      assert_true(t.shown(id) is ("stopped" | "completed" | "expired"))
    }
  })
}

///|
/// Run one pass while `program`'s check is held; `end` runs while it is,
/// then the check answers.
async fn Trial::pass_holding(
  self : Trial,
  program : String,
  end : async () -> Unit,
) -> Unit {
  @fs.write_text(self.db + ".tool-hold", program)
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      let ran = self.pass()
      assert_true(ran is { "runner": "idle", .. }, msg=ran.stringify())
    })
    until(
      "\{program} held",
      async fn() { @fs.exists(self.db + ".tool-held") },
      async fn() { @async.sleep(20) },
    )
    end()
    @fs.remove(self.db + ".tool-held")
    @fs.remove(self.db + ".tool-hold")
  })
}

///|
async test "a mandate that stops or expires while a check is held is not checked after it, and one whose own check is held applies nothing it saw" {
  trial(t => {
    let t = t.with_tool(names=["tool-a", "tool-s", "tool-t", "tool-x", "tool-y"])
    // The clock moves past deadlines while a pass runs, not past its lease.
    let store = jobs_store(t.db)
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE store_config SET value = ? WHERE key = 'job_lease_ms'",
        [Int64(HELD_LEASE)],
      )
    })
    |> ignore
    store.close()
    @fs.write_text(t.db + ".tool-version", "1.0.0")
    t.awaiting("a", "tool-a", "a")
    t.awaiting("s", "tool-s", "b")
    t.awaiting("t", "tool-t", "c")
    t.awaiting("x", "tool-x", "d", options=["--deadline", "2000"])
    t.awaiting("y", "tool-y", "e", options=["--deadline", "3000"])
    t.once("idle") |> ignore
    let stop = (id : String) => {
      invoke(t.exe, t.db, [
        "stop",
        id,
        "--revision",
        t.revision(id),
        "--key",
        "end",
      ])
      |> ignore
    }
    // Queued behind the peer's held check, s is stopped and x expires:
    // neither program runs.
    t.tool_calls() |> ignore
    t.pass_holding("tool-a", async fn() {
      stop("s")
      t.clock(2000000L)
    })
    assert_eq(t.tool_calls(), { "tool-a": 1, "tool-t": 1, "tool-y": 1 })
    // Each release comes, but its check is held until its mandate ended.
    @fs.write_text(t.db + ".tool-t-version", "1.1.0")
    t.pass_holding("tool-t", async fn() { stop("t") })
    @fs.write_text(t.db + ".tool-y-version", "1.1.0")
    t.pass_holding("tool-y", async fn() { t.clock(3000000L) })
    for id in ["s", "t"] {
      assert_eq(t.shown(id), "stopped")
    }
    for id in ["x", "y"] {
      assert_eq(t.shown(id), "expired")
    }
    // Nothing they saw was kept, no wake was set, and no pass delivers.
    assert_eq(t.awaited(), [])
    let after = t.runner(["status"]).stringify()
    assert_false(after.contains("1.1.0"), msg=after)
    assert_false(after.contains("unblock"), msg=after)
    let delivered = @fs.read_text(t.db + ".deliver-calls")
    t.tool_calls() |> ignore
    for i in 1..<=2 {
      t.clock(3000000L + i.to_int64() * 60000L)
      t.once("idle") |> ignore
    }
    assert_eq(t.tool_calls(), { "tool-a": 2 })
    assert_eq(@fs.read_text(t.db + ".deliver-calls"), delivered)
    // The peer's release still wakes it, once.
    @fs.write_text(t.db + ".tool-a-version", "1.1.0")
    assert_true(t.pass() is { "runner": "delivered", "id": "a", .. })
    assert_eq(t.awaited().length(), 1)
  })
}
