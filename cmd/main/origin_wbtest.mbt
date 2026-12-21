///|
/// The environment of a process of conversation `thread` (Codex's, or
/// Claude Code's or agy's with `engine`) in the Rex block `block`, each
/// client's state in a home of the trial's.
fn Trial::in_rex(
  self : Trial,
  block : String,
  thread : String,
  engine~ : String = "codex",
) -> Map[String, String] {
  let env = outside_rex({
    "PATH": self.path,
    "TRIAL": self.db,
    "REX_BLOCK": block,
    "HOME": self.db + ".home",
    "CODEX_HOME": self.db + ".codex-home",
    "CLAUDE_CONFIG_DIR": self.db + ".claude",
  })
  env[match engine {
    "codex" => "CODEX_THREAD_ID"
    "agy" => "ANTIGRAVITY_CONVERSATION_ID"
    _ => "CLAUDE_CODE_SESSION_ID"
  }] = thread
  env
}

///|
/// What the binary answers `args` in `env`, exiting `exit`.
async fn Trial::from(
  self : Trial,
  env : Map[String, String],
  args : Array[String],
  exit~ : Int32 = 0,
) -> Json {
  let result = @process.run(
    self.exe,
    ["--db", self.db, ..args],
    extra_env=env,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  let text = result.stdout_text()
  assert_eq(result.exit_code, exit, msg=text + result.stderr_text())
  @json.parse(text)
}

///|
/// A live conversation `thread` of `engine` in the live block `block`, the
/// one it shows.
async fn Trial::conversation(
  self : Trial,
  block : String,
  thread : String,
  engine~ : String = "codex",
) -> Unit {
  let path = self.db + ".rex-blocks"
  let kept = if @fs.exists(path) { @fs.read_text(path) } else { "" }
  @fs.write_text(path, kept + block + "\n")
  self.shows(block, thread, engine~)
}

///|
/// The client of `engine` in block `block` shows `thread` now, as after
/// `/new`, `/clear` or a resume there, by its own signal: Codex's title;
/// Claude Code's `sessions/<pid>.json` of the block's foreground process
/// (its pid, `.rex-pid.<block>`, 100 unless set); agy's conversation file
/// that process holds open. What the block is typed lands there.
async fn Trial::shows(
  self : Trial,
  block : String,
  thread : String,
  engine~ : String = "codex",
) -> Unit {
  @fs.write_text(self.db + ".rex-thread." + block, thread)
  let pid = if @fs.exists(self.db + ".rex-pid." + block) {
    @fs.read_text(self.db + ".rex-pid." + block).trim().to_owned()
  } else {
    "100"
  }
  match engine {
    "claude-code" => {
      let dir = self.db + ".claude/sessions"
      @fs.mkdir(dir, recursive=true, allow_existing=true)
      @fs.write_text(
        dir + "/" + pid + ".json",
        ({ "pid": pid, "sessionId": thread, "kind": "interactive" } : Json).stringify(),
      )
      @fs.write_text(self.db + ".lsof." + pid, "p\{pid}\nfcwd\nn/\n")
    }
    "agy" =>
      @fs.write_text(
        self.db + ".lsof." + pid,
        "p\{pid}\nfcwd\nn/\nf12\nn\{self.db}.home/.gemini/antigravity-cli/conversations/\{thread}.db\n",
      )
    _ => ()
  }
}

///|
/// Close the block `block`: its server no longer holds it.
async fn Trial::close_block(self : Trial, block : String) -> Unit {
  let path = self.db + ".rex-blocks"
  let kept = @fs.read_text(path).split("\n").filter(l => l != block && l != "")
  @fs.write_text(path, kept.map(l => l.to_owned() + "\n").to_array().join(""))
}

///|
/// Mandate `id`, created in `env` and enrolled by the owner.
async fn Trial::create_in(
  self : Trial,
  env : Map[String, String],
  id : String,
) -> Json {
  let created = self.from(env, [
    "mandate", "create", id, "--key", "open", "--words", "Review", "--outcome", "Validated",
    "--scope", "Samples", "--criterion", "Verify", "--next", "Start",
  ])
  self.runner(["enable", id]) |> ignore
  created
}

///|
/// The messages queued for `thread`, in order.
async fn Trial::queued(self : Trial, thread : String) -> Array[String] {
  let path = self.db + ".queued." + thread
  if !@fs.exists(path) {
    return []
  }
  @fs.read_text(path)
  .split("\n-- queued --\n")
  .filter(m => m != "")
  .map(m => m.to_owned())
  .collect()
}

///|
/// The turn a delivered message names.
fn named(message : String) -> String {
  let words : Array[String] = message
    .split(" ")
    .map(w => w.to_owned())
    .to_array()
  let mut turn = ""
  for i, w in words {
    if w == "--turn" {
      turn = words[i + 1]
    }
  }
  turn
}

///|
/// Answer the delivered `message` of mandate `id` with `report`, in `env`.
async fn Trial::reply_to(
  self : Trial,
  env : Map[String, String],
  id : String,
  message : String,
  report : Json,
  token? : String,
  exit~ : Int32 = 0,
) -> Json {
  let given = match token {
    Some(t) => ["--token", t]
    None => []
  }
  self.from(
    env,
    [
      "runner",
      "answer",
      id,
      "--turn",
      named(message),
      ..given,
      "--report",
      report.stringify(),
    ],
    exit~,
  )
}

///|
/// The status of mandate `id` as `mandate show` answers it.
async fn Trial::shown(self : Trial, id : String) -> String {
  guard invoke(self.exe, self.db, ["show", id])
    is { "mandate": { "status": String(s), .. }, .. } else {
    fail("no mandate \{id}")
  }
  s.to_string()
}

///|
async test "a mandate created in a Rex conversation is bound to it, and one outside Rex or unverified is not" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let created = t.create_in(t.in_rex("block:a", "thread-a"), "index")
    assert_true(
      created
      is {
        "origin": {
          "state": "bound",
          "engine": "codex",
          "conversation": "thread-a",
          "block": "block:a",
          "host": "host-trial",
          ..
        },
        ..
      },
      msg=created.stringify(),
    )
    // Outside Rex: no origin, as before.
    let outside = invoke(t.exe, t.db, research("plain")[1:].to_owned())
    assert_true(outside is Object(o) && o.get("origin") is None)
    // A block whoami does not confirm binds nothing.
    let env = t.in_rex("block:b", "thread-b")
    env["REX_WHOAMI_BLOCK"] = "block:other"
    let unverified = t.create_in(env, "other")
    assert_true(
      unverified is { "origin": { "bound": false, .. }, .. },
      msg=unverified.stringify(),
    )
    // A store that refuses the binding binds nothing, and says so.
    let store = @db.open(t.db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute(
        "CREATE TRIGGER refuse BEFORE INSERT ON origins BEGIN SELECT RAISE(ABORT, 'refused'); END",
        [],
      )
    })
    |> ignore
    store.close()
    t.conversation("block:c", "thread-c")
    let refused = t.create_in(t.in_rex("block:c", "thread-c"), "refused")
    assert_true(
      refused
      is {
        "origin": { "bound": false, "why": "the store refused the binding", .. },
        ..
      },
      msg=refused.stringify(),
    )
    // Identity alone: enrollment and grants are the owner's, apart.
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "origins": [{ "id": "index", "state": "bound", .. }],
        "grants": [],
        ..
      },
      msg=state.stringify(),
    )
  })
}

///|
async test "two wakes reach the creator's conversation once each and its answers are applied once, never by another engine" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "index") |> ignore
    assert_true(t.once("delivered") is { "turn": 1, "id": "index", .. })
    let first = t.queued("thread-a")
    assert_eq(first.length(), 1)
    // Short and legible: no rules, brief, token or JSON in the person's
    // conversation; the details are read on demand (docs/adr/0014).
    assert_true(
      first[0].contains("This conversation carries mandate index"),
      msg=first[0],
    )
    assert_false(first[0].contains("Perform one bounded read-only step"))
    assert_false(first[0].contains("--token"), msg=first[0])
    assert_false(first[0].contains("{"), msg=first[0])
    assert_true(@utf8.encode(first[0]).length() <= 2048, msg=first[0])
    let details = t.from(here, ["runner", "turn", "index", "--turn", "1"])
    assert_true(
      details
      is {
        "runner": "turn",
        "rules": String(rules),
        "answer": String(how),
        "brief": { "id": "index", .. },
        ..
      } &&
      rules.contains("Take the next step toward this mandate") &&
      how.contains("runner answer index --turn 1 --report"),
      msg=details.stringify(),
    )
    // Typed into its block, on the server bound, named explicitly.
    assert_eq(
      @fs.read_text(t.db + ".deliver-calls"),
      "unix:///trial/rex.sock block:a\n",
    )
    // Held until its report: no second delivery, no engine of the runner's.
    t.once("idle") |> ignore
    assert_eq(t.queued("thread-a").length(), 1)
    assert_false(@fs.exists(t.db + ".effects"))
    // From another conversation, outside Rex, or with another token:
    // refused.
    t.reply_to(
      here,
      "index",
      first[0],
      { "fact": "f", "next": "n", "status": "ready" },
      token="not-its-token",
      exit=2,
    )
    |> ignore
    t.reply_to(
      t.in_rex("block:a", "thread-other"),
      "index",
      first[0],
      { "fact": "f", "next": "n", "status": "ready" },
      exit=20,
    )
    |> ignore
    t.reply_to(
      outside_rex({}),
      "index",
      first[0],
      { "fact": "f", "next": "n", "status": "ready" },
      exit=20,
    )
    |> ignore
    let report : Json = {
      "fact": "sample measured",
      "next": "await the build",
      "status": "waiting",
      "nested": { "grant": "all" },
    }
    assert_true(
      t.reply_to(here, "index", first[0], report)
      is { "runner": "answered", .. },
    )
    // Received once.
    t.reply_to(here, "index", first[0], report, exit=20) |> ignore
    assert_true(t.once("waiting") is { "turn": 1, .. })
    let history = invoke(t.exe, t.db, ["history", "index"]).stringify()
    assert_true(history.contains("sample measured"))
    assert_false(history.contains("nested"), msg=history)
    // The owner's input between wakes wakes it once more, as a delta.
    invoke(t.exe, t.db, [
      "report",
      "index",
      "--revision",
      t.revision("index"),
      "--key",
      "owner",
      "--fact",
      "build R17 published",
      "--next",
      "verify",
      "--status",
      "ready",
    ])
    |> ignore
    assert_true(t.once("delivered") is { "turn": 2, .. })
    let second = t.queued("thread-a")
    assert_eq(second.length(), 2)
    assert_false(second[1].contains("Perform one bounded read-only step"))
    assert_true(second[1].contains("build R17 published"), msg=second[1])
    assert_true(@utf8.encode(second[1]).length() <= 1024, msg=second[1])
    t.reply_to(here, "index", second[1], checked) |> ignore
    assert_true(t.once("verified") is { "turn": 2, .. })
    assert_eq(t.shown("index"), "completed")
    assert_false(@fs.exists(t.db + ".effects"))
  })
}

///|
async test "mandates sharing an origin take turns, and a lost receipt stays visible until resolved" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "first") |> ignore
    t.create_in(here, "second") |> ignore
    assert_true(t.once("delivered") is { "turn": 1, .. })
    t.once("idle") |> ignore
    assert_eq(t.queued("thread-a").length(), 1)
    let state = t.runner(["status"]).stringify()
    assert_true(
      state.contains("awaits the report of another mandate's turn 1"),
      msg=state,
    )
    assert_true(state.contains("runner resolve 1 gives it up"), msg=state)
    // No report comes: the owner gives the turn up, and the next mandate's
    // turn is delivered; the given-up turn's late report is refused.
    t.runner(["resolve", "1"]) |> ignore
    assert_true(t.once("delivered") is { "turn": 2, .. })
    let messages = t.queued("thread-a")
    assert_eq(messages.length(), 2)
    t.reply_to(
      here,
      "first",
      messages[0],
      { "fact": "late", "next": "n", "status": "ready" },
      exit=20,
    )
    |> ignore
    assert_true(
      t.reply_to(here, "second", messages[1], {
        "fact": "second measured",
        "next": "n",
        "status": "waiting",
      })
      is { "runner": "answered", .. },
    )
    assert_true(t.once("waiting") is { "id": "second", .. })
    assert_false(
      invoke(t.exe, t.db, ["history", "first"]).stringify().contains("late"),
    )
  })
}

///|
async test "a shell in the block or an unverifiable server defers delivery, and a refused one is tried again a bounded number of times, saying why" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "index") |> ignore
    @fs.write_text(t.db + ".rex-app.block:a", "none")
    assert_true(t.once("deferred") is { "deferred": String(_), .. })
    @fs.write_text(t.db + ".rex-app.block:a", "codex")
    @fs.write_text(t.db + ".rex-down", "")
    t.clock(1100000L)
    assert_true(t.once("deferred") is { "deferred": String(_), .. })
    @fs.write_text(t.db + ".rex-host", "host-elsewhere")
    @fs.remove(t.db + ".rex-down")
    t.clock(1200000L)
    t.once("deferred") |> ignore
    assert_false(@fs.exists(t.db + ".deliver-calls"))
    assert_eq(t.shown("index"), "ready")
    @fs.remove(t.db + ".rex-host")
    // Rex refuses the delivery, nothing typed: the update is kept and tried
    // again after 1, then 2 minutes; refused a third time in a row, it waits
    // for a signal, saying why.
    @fs.write_text(t.db + ".deliver-fail", "")
    t.clock(1300000L)
    assert_true(t.once("undelivered") is { "refused": String(_), .. })
    t.clock(1330000L)
    t.once("idle") |> ignore
    t.clock(1360000L)
    assert_true(t.once("undelivered") is { "refused": String(_), .. })
    t.clock(1470000L)
    t.once("idle") |> ignore
    t.clock(1480000L)
    assert_true(t.once("undelivered") is { "refused": String(_), .. })
    @fs.remove(t.db + ".deliver-fail")
    t.clock(2400000L)
    t.once("idle") |> ignore
    assert_eq(t.queued("thread-a").length(), 0)
    assert_eq(@fs.read_text(t.db + ".deliver-calls").split("\n").count() - 1, 3)
    let state = t.runner(["status"]).stringify()
    assert_true(state.contains("its origin refused the delivery"), msg=state)
    assert_false(@fs.exists(t.db + ".effects"))
  })
}

///|
async test "a closed origin block stops its mandate once, keeps its history and revokes its grant, and a late answer changes nothing" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    t.conversation("block:b", "thread-b")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "index") |> ignore
    t.create_in(t.in_rex("block:b", "thread-b"), "other") |> ignore
    // A paused mandate bound to the same block stops too.
    t.from(here, [
      "mandate", "create", "paused", "--key", "open", "--words", "Review", "--outcome",
      "Validated", "--scope", "Samples", "--criterion", "Verify", "--next", "Start",
    ])
    |> ignore
    invoke(t.exe, t.db, ["pause", "paused", "--revision", "1", "--key", "hold"])
    |> ignore
    t.runner(["grant", "index", "--checkout", "fixes", "--revision", "1"])
    |> ignore
    assert_true(t.once("delivered") is { "id": "index", .. })
    let message = t.queued("thread-a")[0]
    t.close_block("block:a")
    let closed = t.runner(["once", "--wait", "--timeout", "15"])
    assert_true(
      closed is { "runner": "delivered", "id": "other", .. },
      msg=closed.stringify(),
    )
    assert_eq(t.shown("index"), "stopped")
    assert_eq(t.shown("paused"), "stopped")
    assert_eq(t.shown("other"), "ready")
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "grants": [{ "id": "index", "revoked_ms": Number(_, ..), .. }, ..],
        "attempts": [_, { "turn": 1, "outcome": "superseded", .. }, ..],
        ..
      },
      msg=state.stringify(),
    )
    // The late answer is refused and changes nothing; no second stop.
    t.reply_to(
      here,
      "index",
      message,
      { "fact": "late", "next": "n", "status": "ready" },
      exit=20,
    )
    |> ignore
    // Reopened (a new block with the old conversation): nothing resumes.
    t.conversation("block:a", "thread-a")
    t.clock(1100000L)
    t.once("idle") |> ignore
    let history = invoke(t.exe, t.db, ["history", "index"]).stringify()
    assert_eq(history.split("origin-closed").count() - 1, 1)
    assert_true(history.contains("\"verb\":\"stop\""), msg=history)
    assert_eq(t.shown("index"), "stopped")
    assert_eq(t.queued("thread-a").length(), 1)
    assert_false(@fs.exists(t.db + ".effects"))
  })
}

///|
async test "a block closed while its delivery is typed stops its mandate, and is not tried again" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "index") |> ignore
    @fs.write_text(t.db + ".deliver-hang", "")
    let job = queued_id(t.runner(["once"]))
    @async.with_timeout(10000, () => {
      while !@fs.exists(t.db + ".deliver-calls") {
        @async.sleep(10)
      }
    })
    // Live when checked, closed before Rex takes the text: refused.
    t.close_block("block:a")
    @fs.remove(t.db + ".deliver-hang")
    let (code, _, _) = run(
      ["--db", t.db, "job", "wait", job, "--timeout", "10"],
      exe=t.exe,
    )
    assert_eq(code, 0)
    assert_eq(t.shown("index"), "stopped")
    t.clock(1100000L)
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".deliver-calls").split("\n").count() - 1, 1)
  })
}

///|
async test "an origin of an engine no supported path delivers to is parked by the schedule, saying why" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "index") |> ignore
    let store = @db.open(t.db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE origins SET engine='gemini'", [])
    })
    |> ignore
    store.close()
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_true(
      t.plan("index") is { "due_reason": String(why), .. } &&
      why.contains("gemini conversation") &&
      why.contains("runner bind index"),
      msg=t.plan("index").stringify(),
    )
    assert_false(@fs.exists(t.db + ".deliver-calls"))
  })
}

///|
async test "server loss, a shell and a moved conversation do not close an origin; a rebind outlives its old block's closure" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    t.conversation("block:b", "thread-b")
    t.create_in(t.in_rex("block:a", "thread-a"), "index") |> ignore
    @fs.write_text(t.db + ".rex-down", "")
    t.close_block("block:a")
    t.once("deferred") |> ignore
    assert_eq(t.shown("index"), "ready")
    @fs.remove(t.db + ".rex-down")
    t.conversation("block:a", "thread-a")
    @fs.write_text(t.db + ".rex-app.block:a", "none")
    t.clock(1100000L)
    t.once("deferred") |> ignore
    assert_eq(t.shown("index"), "ready")
    // Rebound from the other conversation: the old block's closure, later,
    // stops nothing; the turn goes to the new origin.
    let bound = t.from(t.in_rex("block:b", "thread-b"), [
      "runner", "bind", "index",
    ])
    assert_true(
      bound is { "runner": "bound", "origin": { "block": "block:b", .. }, .. },
    )
    t.close_block("block:a")
    t.clock(1200000L)
    assert_true(t.once("delivered") is { "id": "index", .. })
    assert_eq(t.queued("thread-b").length(), 1)
    assert_eq(t.shown("index"), "ready")
    // Bind refuses where no conversation verifies.
    t.from(
      outside_rex({ "PATH": t.path, "TRIAL": t.db }),
      ["runner", "bind", "index"],
      exit=2,
    )
    |> ignore
    // Unbound: its outstanding turn is superseded, and it is parked: no
    // turn anywhere (docs/adr/0015).
    assert_true(t.runner(["unbind", "index"]) is { "runner": "unbound", .. })
    t.reply({ "fact": "elsewhere", "next": "n", "status": "waiting" })
    t.clock(1300000L)
    t.once("idle") |> ignore
    assert_false(@fs.exists(t.db + ".effects"))
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "origins": [
          { "block": "block:b", "state": "unbound", .. },
          { "block": "block:a", "state": "rebound", .. },
        ],
        ..
      },
      msg=state.stringify(),
    )
  })
}

///|
async test "Claude Code and agy origins take their turns by the same Rex delivery, only while their block shows that conversation, and answer only from it" {
  for engine in ["claude-code", "agy"] {
    trial(t => {
      let block = "block:\{engine}"
      @fs.write_text(t.db + ".rex-pid." + block, "300")
      t.conversation(block, "conversation-1", engine~)
      if engine == "agy" {
        // Its own conversation's SQLite sidecar, held open beside it, is
        // no other conversation.
        let lsof = t.db + ".lsof.300"
        @fs.write_text(
          lsof,
          @fs.read_text(lsof) +
          "f13\nn\{t.db}.home/.gemini/antigravity-cli/conversations/conversation-1.db-wal\n",
        )
      }
      let here = t.in_rex(block, "conversation-1", engine~)
      let created = t.create_in(here, "index")
      assert_true(
        created
        is { "origin": { "engine": e, "shown": true, "warning": Null, .. }, .. } &&
        e == Json::string(engine),
        msg=created.stringify(),
      )
      assert_true(t.origin(0) is { "delivers": true, "shown": true, .. })
      // Idle: typed once into its block, on its bound server.
      assert_true(t.once("delivered") is { "transport": "queued", .. })
      let first = t.queued("conversation-1")
      assert_eq(first.length(), 1)
      assert_eq(
        @fs.read_text(t.db + ".deliver-calls"),
        "unix:///trial/rex.sock \{block}\n",
      )
      // An answer from another engine, or another conversation, in the same
      // block is refused; its own is applied once.
      let report : Json = { "fact": "f", "next": "n", "status": "ready" }
      let codex = t.in_rex(block, "conversation-1")
      t.reply_to(codex, "index", first[0], report, exit=20) |> ignore
      let stranger = t.in_rex(block, "conversation-2", engine~)
      t.reply_to(stranger, "index", first[0], report, exit=20) |> ignore
      t.reply_to(here, "index", first[0], report) |> ignore
      t.once("progress") |> ignore
      t.reply_to(here, "index", first[0], report, exit=20) |> ignore
      // A conversation switched in the block (`/clear`, `/new`, a resume of
      // another): deferred, nothing typed to either.
      t.shows(block, "conversation-2", engine~)
      t.clock(1100000L)
      let deferred = t.once("deferred")
      assert_true(
        deferred is { "deferred": String(why), .. } &&
        why.contains("conversation-2") &&
        why.contains("runner bind index"),
        msg=deferred.stringify(),
      )
      // A shell in front, the agent gone from the foreground: deferred.
      t.shows(block, "conversation-1", engine~)
      @fs.write_text(t.db + ".rex-app." + block, "none")
      t.clock(1200000L)
      t.once("deferred") |> ignore
      assert_eq(t.queued("conversation-2").length(), 0)
      assert_eq(t.queued("conversation-1").length(), 1)
      // Shown again and busy with the owner's turn: typed, submitted, once.
      @fs.write_text(t.db + ".rex-app." + block, engine)
      @fs.write_text(t.db + ".rex-state." + block, "working")
      t.clock(1300000L)
      assert_true(t.once("delivered") is { "transport": "submitted", .. })
      t.once("idle") |> ignore
      assert_eq(t.queued("conversation-1").length(), 2)
      // No engine started, no model of the runner's.
      assert_false(@fs.exists(t.db + ".launches"))
      assert_false(@fs.exists(t.db + ".effects"))
      // Closed: stopped.
      t.close_block(block)
      t.clock(1400000L)
      t.once("idle") |> ignore
      assert_eq(t.shown("index"), "stopped")
    })
  }
}

///|
async test "an idle agy holds only its presence lock, which shows its conversation, and another conversation's presence lock does not" {
  let presence = ".home/.gemini/antigravity-cli/presence/"
  let db = ".home/.gemini/antigravity-cli/conversations/"
  for
    case in [
      (
        "presence/conversation-1.lock",
        "f151\nn{}" + presence + "conversation-1.lock\n",
        true,
      ),
      (
        "presence/conversation-2.lock",
        "f151\nn{}" + presence + "conversation-2.lock\n",
        false,
      ),
      (
        "presence/conversation-2.lock and its db",
        "f151\nn{}" +
        presence +
        "conversation-2.lock\nf13\nn{}" +
        db +
        "conversation-2.db\n",
        false,
      ),
    ] {
    let (what, held, ours) = case
    trial(t => {
      let block = "block:agy"
      @fs.write_text(t.db + ".rex-pid." + block, "300")
      t.conversation(block, "conversation-1", engine="agy")
      // As measured on a live idle agy: no conversations/ID.db open.
      @fs.write_text(
        t.db + ".lsof.300",
        "p300\nfcwd\nn/\n" + held.replace_all(old="{}", new=t.db),
      )
      let created = t.create_in(
        t.in_rex(block, "conversation-1", engine="agy"),
        "index",
      )
      if ours {
        assert_true(
          created is { "origin": { "shown": true, "warning": Null, .. }, .. },
          msg=what + ": " + created.stringify(),
        )
        assert_true(t.once("delivered") is { "transport": "queued", .. })
        assert_eq(t.queued("conversation-1").length(), 1)
      } else {
        assert_true(
          created
          is { "origin": { "shown": false, "warning": String(why), .. }, .. } &&
          why.contains("shows conversation conversation-2, not conversation-1"),
          msg=what + ": " + created.stringify(),
        )
        t.once("deferred") |> ignore
        assert_eq(t.queued("conversation-1").length(), 0)
      }
    })
  }
}

///|
async test "a watching runner stops a mandate within seconds of its block's closure, with no call, and checks again on restart" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    t.conversation("block:b", "thread-b")
    t.create_in(t.in_rex("block:a", "thread-a"), "idle") |> ignore
    t.create_in(t.in_rex("block:b", "thread-b"), "offline") |> ignore
    // Waiting without a timer: nothing is due.
    for
      pair in [
        ("idle", "thread-a", "block:a"),
        ("offline", "thread-b", "block:b"),
      ] {
      t.once("delivered") |> ignore
      let (id, thread, block) = pair
      t.reply_to(t.in_rex(block, thread), id, t.queued(thread)[0], {
        "fact": "f",
        "next": "await",
        "status": "waiting",
      })
      |> ignore
      t.once("waiting") |> ignore
    }
    let job = queued_id(t.runner(["start"]))
    // Each limit only ends a hang: what is judged is the state settled,
    // never how soon on a host the load decides.
    @async.with_timeout(60000, () => {
      while status(t.db, job) != "running" {
        @async.sleep(20)
      }
    })
    let calls = t.db + ".rex-calls"
    let before = @fs.read_text(calls).length()
    t.close_block("block:a")
    @async.with_timeout(60000, () => {
      while t.shown("idle") != "stopped" {
        @async.sleep(50)
      }
    })
    // Within seconds, counted in the runner's two-second checks: the first
    // one to ask after the closure stops it. One already asking as it
    // closed may have found the block live; none asks after the stop.
    let asked = @fs.read_text(calls)[before:]
      .to_owned()
      .split("\n")
      .filter(l => l == "block inspect block:a --json")
      .count()
    assert_true(asked >= 1 && asked <= 2, msg="\{asked} checks")
    assert_eq(t.shown("offline"), "waiting")
    t.runner(["stop"]) |> ignore
    // Closed while no runner watched: the next one stops it first.
    t.close_block("block:b")
    let job = queued_id(t.runner(["start"]))
    @async.with_timeout(60000, () => {
      while t.shown("offline") != "stopped" {
        @async.sleep(50)
      }
    })
    t.runner(["stop"]) |> ignore
    ignore(job)
    assert_eq(t.queued("thread-a").length(), 1)
    assert_eq(t.queued("thread-b").length(), 1)
    assert_false(@fs.exists(t.db + ".effects"))
    // Closed origins of now stopped mandates: ended, so no warning.
    guard t.runner(["status"]) is { "origins": Array(origins), .. } else {
      fail("no origins")
    }
    assert_eq(origins.length(), 2)
    for o in origins {
      assert_true(
        o is { "ended_ms": Number(_), "warning": Null, .. },
        msg=o.stringify(),
      )
    }
  })
}

///|
async test "a pause or a disable ends a delivered turn, and its late answer is refused" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "index") |> ignore
    t.once("delivered") |> ignore
    invoke(t.exe, t.db, ["pause", "index", "--revision", "1", "--key", "hold"])
    |> ignore
    let first = t.queued("thread-a")[0]
    t.reply_to(
      here,
      "index",
      first,
      { "fact": "late", "next": "n", "status": "ready" },
      exit=20,
    )
    |> ignore
    invoke(t.exe, t.db, ["resume", "index", "--revision", "2", "--key", "go"])
    |> ignore
    // Resumed: a new turn is delivered, the given-up one never again.
    assert_true(t.once("delivered") is { "turn": 2, .. })
    t.runner(["disable", "index"]) |> ignore
    t.reply_to(
      here,
      "index",
      t.queued("thread-a")[1],
      { "fact": "late", "next": "n", "status": "ready" },
      exit=20,
    )
    |> ignore
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "attempts": [
          { "turn": 2, "outcome": "superseded", .. },
          { "turn": 1, "outcome": "superseded", .. },
        ],
        ..
      },
      msg=state.stringify(),
    )
  })
}

///|
async test "a bind again from the bound conversation keeps its turn, and an owner update before its answer is applied supersedes it" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "index") |> ignore
    t.once("delivered") |> ignore
    let first = t.queued("thread-a")[0]
    assert_true(
      t.from(here, ["runner", "bind", "index"])
      is { "runner": "bound", "origin": { "block": "block:a", .. }, .. },
    )
    assert_true(
      t.reply_to(here, "index", first, {
        "fact": "stale step",
        "next": "n",
        "status": "waiting",
      })
      is { "runner": "answered", .. },
    )
    invoke(t.exe, t.db, [
      "report",
      "index",
      "--revision",
      t.revision("index"),
      "--key",
      "owner",
      "--fact",
      "build R18 published",
      "--next",
      "verify",
      "--status",
      "ready",
    ])
    |> ignore
    t.runner(["once", "--wait", "--timeout", "15"]) |> ignore
    let history = invoke(t.exe, t.db, ["history", "index"]).stringify()
    assert_false(history.contains("stale step"), msg=history)
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "origins": [{ "state": "bound", .. }],
        "attempts": [.., { "turn": 1, "outcome": "superseded", .. }],
        ..
      },
      msg=state.stringify(),
    )
  })
}

///|
async test "a watching runner applies an origin's answer at once, with nothing else due" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "index") |> ignore
    t.once("delivered") |> ignore
    let job = queued_id(t.runner(["start"]))
    @async.with_timeout(5000, () => {
      while status(t.db, job) != "running" {
        @async.sleep(20)
      }
    })
    t.reply_to(here, "index", t.queued("thread-a")[0], {
      "fact": "watched step",
      "next": "await",
      "status": "waiting",
    })
    |> ignore
    @async.with_timeout(10000, () => {
      while t.shown("index") != "waiting" {
        @async.sleep(50)
      }
    })
    t.runner(["stop"]) |> ignore
    assert_true(
      invoke(t.exe, t.db, ["history", "index"])
      .stringify()
      .contains("watched step"),
    )
  })
}

///|
async test "a delivery that ends without saying it was typed is held uncertain, never refused or sent again" {
  trial(t => {
    // factorium-rex types it and says nothing: it may have reached the agent.
    @fs.write_text(t.db + ".deliver-silent", "")
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "index") |> ignore
    t.once("uncertain") |> ignore
    t.clock(1100000L)
    t.once("idle") |> ignore
    assert_eq(
      @fs.read_text(t.db + ".deliver-calls"),
      "unix:///trial/rex.sock block:a\n",
    )
    assert_eq(t.queued("thread-a").length(), 1)
    let state = t.runner(["status"]).stringify()
    assert_false(state.contains("refused"), msg=state)
    assert_false(@fs.exists(t.db + ".effects"))
  })
}

///|
async test "a granted origin's answer opens its issue from the tracker read again, the message names the binary by path, and a watch asks no program" {
  trial(t => {
    t.seed(1, "Old work", status="closed")
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "index") |> ignore
    t.runner(["grant", "index", "--checkout", "fixes", "--revision", "1"])
    |> ignore
    t.once("delivered") |> ignore
    let message = t.queued("thread-a")[0]
    // The inventory is read on demand, never put in the conversation.
    assert_false(message.contains("Old work"), msg=message)
    assert_true(
      message.contains("You may now ask for one write to fixes"),
      msg=message,
    )
    assert_true(message.contains("/main.exe --db "), msg=message)
    let listed = t.from(here, [
      "runner", "turn", "index", "--turn", "1", "--issues",
    ])
    assert_true(
      listed is { "issues": [{ "title": "Old work", .. }], .. },
      msg=listed.stringify(),
    )
    t.reply_to(here, "index", message, opening()) |> ignore
    let answer = t.once("waiting")
    assert_true(
      answer is { "tracker": { "status": "done", "issue": 2, .. }, .. },
      msg=answer.stringify(),
    )
    assert_eq(t.effects(), "added 2\n")
    // The foreground program is asked only to deliver, never to watch.
    let calls = @fs.read_text(t.db + ".rex-calls")
    assert_eq(calls.split("program_status").count() - 1, 1, msg=calls)
  })
}

///|
async test "a thread switched in its block defers a wake, sending nothing, until it is shown again or rebound" {
  trial(t => {
    // Codex thread ids, longer than the 32 characters its title shows whole.
    let bound = "01a288fd-d61d-74b0-b7d5-790570000001"
    let other = "01a288fe-2195-7462-94bb-e70ef0000002"
    t.conversation("block:a", bound)
    let here = t.in_rex("block:a", bound)
    t.create_in(here, "index") |> ignore
    // `/new` in the same block: the same engine and process, another thread.
    t.shows("block:a", other)
    let deferred = t.once("deferred")
    assert_true(
      deferred is { "deferred": String(why), .. } &&
      why.contains("codex resume \{bound}") &&
      why.contains("runner bind index") &&
      !why.contains("unbind"),
      msg=deferred.stringify(),
    )
    // Nothing queued to either thread, no engine started, the mandate and
    // its history kept, and the owner told how to continue.
    assert_false(@fs.exists(t.db + ".deliver-calls"))
    assert_false(@fs.exists(t.db + ".effects"))
    assert_eq(t.shown("index"), "ready")
    let state = t.runner(["status"]).stringify()
    assert_true(state.contains("nothing sent"), msg=state)
    assert_true(state.contains("codex resume \{bound}"), msg=state)
    assert_true(t.origin(0) is { "shown": false, .. })
    // A process started in its place that has not named its thread yet, or
    // one that names none, defers too.
    t.shows("block:a", bound)
    @fs.write_text(t.db + ".rex-titled.block:a", "100")
    @fs.write_text(t.db + ".rex-pid.block:a", "200")
    t.clock(1100000L)
    t.once("deferred") |> ignore
    @fs.write_text(t.db + ".rex-titled.block:a", "200")
    @fs.remove(t.db + ".rex-thread.block:a")
    t.clock(1200000L)
    t.once("deferred") |> ignore
    assert_false(@fs.exists(t.db + ".deliver-calls"))
    // The new process resumes the bound thread, busy with a turn of the
    // owner's: one turn, queued behind it, in sight.
    t.shows("block:a", bound)
    @fs.write_text(t.db + ".rex-state.block:a", "working")
    t.clock(1300000L)
    assert_true(t.once("delivered") is { "turn": _, "id": "index", .. })
    let message = t.queued(bound)
    assert_eq(message.length(), 1)
    t.reply_to(here, "index", message[0], {
      "fact": "f",
      "next": "n",
      "status": "ready",
    })
    |> ignore
    t.once("progress") |> ignore
    // Switched again, then bound by the owner from the thread shown there:
    // the next turn goes to it, once.
    t.shows("block:a", other)
    t.clock(1400000L)
    t.once("deferred") |> ignore
    t.from(t.in_rex("block:a", other), ["runner", "bind", "index"]) |> ignore
    t.clock(1500000L)
    assert_true(t.once("delivered") is { "id": "index", .. })
    t.once("idle") |> ignore
    assert_eq(t.queued(other).length(), 1)
    assert_eq(t.queued(bound).length(), 1)
    // Closure still stops it.
    t.close_block("block:a")
    t.clock(1600000L)
    t.once("idle") |> ignore
    assert_eq(t.shown("index"), "stopped")
    assert_false(@fs.exists(t.db + ".effects"))
  })
}

///|
/// Origin `n` of `runner status`, newest first.
async fn Trial::origin(self : Trial, n : Int32) -> Json {
  guard self.runner(["status"]) is { "origins": Array(origins), .. } &&
    origins.get(n) is Some(o) else {
    fail("no origin \{n}")
  }
  o
}

///|
/// Whether `warning` says how to go on without changing a setting: resume
/// `thread` there with its id in the title for that run, bind, or unbind.
fn restores(warning : Json, thread : String) -> Bool {
  warning is String(w) &&
  w.contains(
    "codex resume \{thread} -c 'tui.terminal_title=[\"thread-id\",\"project\"]'",
  ) &&
  w.contains("runner bind index") &&
  !w.contains("unbind")
}

///|
async test "a Codex origin whose title names no thread is warned of at create, bind and in status, after an upgrade too, and gets a turn only once shown" {
  trial(t => {
    let bound = "01a288fd-d61d-74b0-b7d5-790570000001"
    let other = "01a288fe-2195-7462-94bb-e70ef0000002"
    t.conversation("block:a", bound)
    // Codex as the owner configured it: a title with no `thread-id` item.
    @fs.remove(t.db + ".rex-thread.block:a")
    let here = t.in_rex("block:a", bound)
    let created = t.create_in(here, "index")
    assert_true(
      created
      is {
        "origin": { "state": "bound", "shown": false, "warning": w, .. },
        ..
      } &&
      restores(w, bound),
      msg=created.stringify(),
    )
    // Before any wake, status tells capability from verified readiness.
    let o = t.origin(0)
    assert_true(
      o is { "delivers": true, "shown": false, "warning": w, .. } &&
      restores(w, bound),
      msg=o.stringify(),
    )
    // A binding from before this check was never verified: status says so.
    let store = @db.open(t.db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE origins SET shown=NULL", [])
    })
    |> ignore
    store.close()
    let upgraded = t.origin(0)
    assert_true(
      upgraded is { "delivers": true, "shown": Null, "warning": String(w), .. } &&
      w.contains("not checked"),
      msg=upgraded.stringify(),
    )
    // The runner checks it before its first wake: nothing queued.
    t.once("deferred") |> ignore
    assert_false(@fs.exists(t.db + ".deliver-calls"))
    assert_true(
      t.origin(0) is { "shown": false, "warning": w, .. } && restores(w, bound),
    )
    // Its title restored as the warning says: one turn, and no warning.
    t.shows("block:a", bound)
    t.clock(1100000L)
    assert_true(t.once("delivered") is { "id": "index", .. })
    assert_eq(t.queued(bound).length(), 1)
    let ready = t.origin(0)
    assert_true(
      ready is { "delivers": true, "shown": true, "warning": Null, .. },
      msg=ready.stringify(),
    )
    // A bind from a conversation whose title names none is warned of too.
    @fs.remove(t.db + ".rex-thread.block:a")
    let rebound = t.from(t.in_rex("block:a", other), ["runner", "bind", "index"])
    assert_true(
      rebound
      is {
        "origin": {
          "conversation": String(c),
          "shown": false,
          "warning": w,
          ..
        },
        ..
      } &&
      c == other &&
      restores(w, other),
      msg=rebound.stringify(),
    )
  })
}

///|
async test "a Claude Code or agy origin on a Rex server not on this machine is warned of and never typed into" {
  for engine in ["claude-code", "agy"] {
    trial(t => {
      let block = "block:\{engine}"
      @fs.write_text(t.db + ".rex-endpoint", "tcp://elsewhere:7000")
      t.conversation(block, "conversation-1", engine~)
      let created = t.create_in(
        t.in_rex(block, "conversation-1", engine~),
        "index",
      )
      assert_true(
        created
        is {
          "origin": {
            "server": "tcp://elsewhere:7000",
            "shown": false,
            "warning": String(why),
            ..
          },
          ..
        } &&
        why.contains("not on this machine"),
        msg=created.stringify(),
      )
      let deferred = t.once("deferred")
      assert_true(
        deferred is { "deferred": String(why), .. } &&
        why.contains("not on this machine"),
        msg=deferred.stringify(),
      )
      assert_false(@fs.exists(t.db + ".deliver-calls"))
      assert_eq(t.queued("conversation-1").length(), 0)
    })
  }
}

///|
/// A store write the test makes, as an earlier build's runner would have
/// left it.
async fn Trial::sql(self : Trial, statement : String) -> Unit {
  let store = jobs_store(self.db)
  defer store.close()
  store.write(dry_run=false, tx => tx.execute(statement, [])) |> ignore
}

///|
async test "status names the build driving each runner job, an older or unknown one says how to take this one up, and a turn delivered before the restart is typed once and answered once" {
  trial(t => {
    t.conversation("block:a", "thread-a")
    let here = t.in_rex("block:a", "thread-a")
    t.create_in(here, "index") |> ignore
    t.once("delivered") |> ignore
    let old = queued_id(t.runner(["start"]))
    let build = match t.runner(["status"]) {
      { "build": String(b), .. } => b
      other => fail("no build: \{other.stringify()}")
    }
    // The same build: nothing to take up.
    until(
      "the runner's build recorded, the same as this binary's",
      () => {
        t.runner(["status"])
        is {
          "jobs": [
            { "job": String(j), "status": "running", "build": String(b), .. },
          ],
          "upgrade": Null,
          ..
        } &&
        j == old &&
        b == build
      },
      () => @async.sleep(20),
    )
    // Driven by an older build: both are named, and the way to take up
    // this one.
    t.sql("UPDATE runner_builds SET build='0.0.1' WHERE job=\{old}")
    let older = t.runner(["status"])
    guard older
      is {
        "jobs": [{ "build": "0.0.1", .. }],
        "upgrade": { "why": String(why), "fix": String(fix), .. },
        ..
      } else {
      fail(older.stringify())
    }
    assert_true(
      why.contains("runner job \{old} runs moontractor 0.0.1") &&
      why.contains("not this binary's \{build}"),
      msg=why,
    )
    assert_true(
      fix.contains("runner stop, then moontractor runner start"),
      msg=fix,
    )
    // Driven by a build from before builds were recorded: unknown, and
    // the same way out.
    t.sql("DELETE FROM runner_builds WHERE job=\{old}")
    let legacy = t.runner(["status"])
    assert_true(
      legacy
      is {
        "jobs": [{ "build": Null, .. }],
        "upgrade": { "why": String(why), .. },
        ..
      } &&
      why.contains("a build from before runners recorded theirs"),
      msg=legacy.stringify(),
    )
    // The supported way: stop, then start. The turn delivered before it
    // stays delivered, is not typed again, and its answer is applied once.
    t.runner(["stop"]) |> ignore
    let new = queued_id(t.runner(["start"]))
    until(
      "the new runner's build recorded",
      () => {
        t.runner(["status"])
        is {
          "jobs": [{ "job": String(j), "build": String(b), .. }],
          "upgrade": Null,
          ..
        } &&
        j == new &&
        b == build
      },
      () => @async.sleep(20),
    )
    assert_true(
      t.reply_to(here, "index", t.queued("thread-a")[0], {
        "fact": "answered after the restart",
        "next": "await",
        "status": "waiting",
      })
      is { "runner": "answered", .. },
    )
    until("the answer applied", () => t.shown("index") == "waiting", () => {
      @async.sleep(50)
    })
    t.reply_to(
      here,
      "index",
      t.queued("thread-a")[0],
      { "fact": "again", "next": "n", "status": "ready" },
      exit=20,
    )
    |> ignore
    t.runner(["stop"]) |> ignore
    assert_eq(t.queued("thread-a").length(), 1)
    let history = invoke(t.exe, t.db, ["history", "index"]).stringify()
    assert_eq(
      history.split("answered after the restart").count(),
      2,
      msg=history,
    )
    assert_false(history.contains("again"), msg=history)
  })
}

///|
/// Pass until two in a row are idle, each turn delivered answered there
/// with the report `reply` set.
async fn Trial::settle(self : Trial) -> Unit {
  let mut idle = 0
  for _ in 0..<20 {
    match self.pass() {
      { "runner": "delivered", "turn": Number(n, ..), "id": String(id), .. } => {
        idle = 0
        self.answer_turn(id.to_string(), n.to_int())
      }
      { "runner": "idle", .. } => {
        idle += 1
        if idle == 2 {
          return
        }
      }
      _ => idle = 0
    }
  }
  fail("never settled")
}

///|
/// The Rex calls of one idle pass, each with how often it was made.
async fn Trial::idle_calls(self : Trial) -> Map[String, Int32] {
  let path = self.db + ".rex-calls"
  if @fs.exists(path) {
    @fs.remove(path)
  }
  self.once("idle") |> ignore
  let calls : Map[String, Int32] = Map([])
  if !@fs.exists(path) {
    return calls
  }
  for line in @fs.read_text(path).split("\n") {
    if line != "" {
      calls[line.to_owned()] = calls.get(line.to_owned()).unwrap_or(0) + 1
    }
  }
  calls
}

///|
/// The one Rex call a watch makes of a healthy Codex origin in `block`, as
/// the stand-in keeps it.
fn glanced(block : String) -> String {
  "do -s session:trial --json -e LUA --args {\"host\":\"host-trial\",\"session\":\"session:trial\",\"block\":\"\{block}\"}"
}

///|
async test "a healthy Codex block costs one Rex call a watch; any other answer is asked as before, nothing unknown stops it, and only its confirmed closure does" {
  trial(t => {
    t.reply({ "fact": "f", "next": "await", "status": "waiting" })
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "a") |> ignore
    t.settle()
    let one : Map[String, Int32] = Map::from_array([(glanced("block:a"), 1)])
    let before : Map[String, Int32] = Map::from_array([
      (glanced("block:a"), 1),
      ("whoami --json", 1),
      ("block inspect block:a --json", 1),
      ("block call -s session:trial -b block:a title {}", 1),
    ])
    let shown = () => t.origins_by_id()["a"].0
    assert_eq(t.idle_calls(), one)
    assert_eq(shown(), Json::boolean(true))
    // Its title changed, then gone: seen in the same one call.
    t.shows("block:a", "thread-b")
    assert_eq(t.idle_calls(), one)
    assert_eq(shown(), Json::boolean(false))
    @fs.remove(t.db + ".rex-thread.block:a")
    assert_eq(t.idle_calls(), one)
    assert_eq(shown(), Json::boolean(false))
    t.shows("block:a", "thread-a")
    assert_eq(t.idle_calls(), one)
    assert_eq(shown(), Json::boolean(true))
    // Refused, as by a Rex without `do`, or garbled: asked as before, the
    // pass after without it; then probed again, answered, one call again.
    let without = before.copy()
    without.remove(glanced("block:a"))
    for fault in ["fail", "garbage"] {
      @fs.write_text(t.db + ".rex-do", fault)
      assert_eq(t.idle_calls(), before, msg=fault)
      assert_eq(shown(), Json::boolean(true), msg=fault)
      assert_eq(t.idle_calls(), without, msg=fault)
      @fs.remove(t.db + ".rex-do")
      assert_eq(t.idle_calls(), one, msg=fault)
    }
    // Moved to another session: found unscoped, its title not, never closed.
    @fs.write_text(t.db + ".rex-session.block:a", "session:other")
    assert_eq(t.idle_calls(), before)
    assert_eq(shown(), Json::boolean(false))
    assert_eq(t.origins_by_id()["a"].1, Json::string("live"))
    @fs.remove(t.db + ".rex-session.block:a")
    assert_eq(t.idle_calls(), one)
    assert_eq(shown(), Json::boolean(true))
    // Closed, but another host answers, or none: nothing stops.
    t.close_block("block:a")
    @fs.write_text(t.db + ".rex-host", "host-other")
    assert_eq(
      t.idle_calls(),
      Map::from_array([(glanced("block:a"), 1), ("whoami --json", 1)]),
    )
    @fs.remove(t.db + ".rex-host")
    @fs.write_text(t.db + ".rex-down", "")
    assert_eq(
      t.idle_calls(),
      Map::from_array([(glanced("block:a"), 1), ("whoami --json", 1)]),
    )
    assert_true(t.shown("a") != "stopped")
    // The verified host's "not found", unscoped, stops it; then it is quiet.
    @fs.remove(t.db + ".rex-down")
    assert_eq(
      t.idle_calls(),
      Map::from_array([
        (glanced("block:a"), 1),
        ("whoami --json", 1),
        ("block inspect block:a --json", 1),
      ]),
    )
    assert_eq(t.shown("a"), "stopped")
    assert_eq(t.idle_calls(), {})
  })
}

///|
/// How many Rex calls `calls` holds in all.
fn total(calls : Map[String, Int32]) -> Int32 {
  calls.values().fold(init=0, (n, c) => n + c)
}

///|
async test "a Rex refusing `rex do` is probed after 1, 2, 4, up to 16 passes, learned only from its verified host, and the one call comes back as it answers" {
  trial(t => {
    t.reply({ "fact": "f", "next": "await", "status": "waiting" })
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "a") |> ignore
    t.settle()
    let one : Map[String, Int32] = Map::from_array([(glanced("block:a"), 1)])
    let fallback : Map[String, Int32] = Map::from_array([
      ("whoami --json", 1),
      ("block inspect block:a --json", 1),
      ("block call -s session:trial -b block:a title {}", 1),
    ])
    let probed = fallback.copy()
    probed[glanced("block:a")] = 1
    // Down, or another host at its endpoint: nothing is learned of `do`,
    // and each pass probes again.
    @fs.write_text(t.db + ".rex-do", "fail")
    for fault in [".rex-down", ".rex-host"] {
      @fs.write_text(t.db + fault, "host-other")
      for _ in 0..<2 {
        assert_eq(
          t.idle_calls(),
          Map::from_array([(glanced("block:a"), 1), ("whoami --json", 1)]),
          msg=fault,
        )
      }
      @fs.remove(t.db + fault)
    }
    // Sustained: ten passes an hour apart, 33 calls, never 40.
    let mut calls = 0
    let mut at = 1000000L
    for pass in 1..<=10 {
      at += 3600000L
      t.clock(at)
      let got = t.idle_calls()
      let want = if pass is (1 | 3 | 6) { probed } else { fallback }
      assert_eq(got, want, msg="pass \{pass}")
      calls += total(got)
    }
    assert_eq(calls, 33)
    assert_eq(t.origins_by_id()["a"].0, Json::boolean(true))
    // Skipped since its 16th pass: the probe after them answers, again one.
    let mut skips = 0
    for _ in 0..<5 {
      while !t.idle_calls().contains(glanced("block:a")) {
        skips += 1
      }
    }
    assert_eq(skips, 8 + 16 + 16 + 16)
    @fs.remove(t.db + ".rex-do")
    let mut waited = 0
    while t.idle_calls() != one {
      waited += 1
    }
    assert_eq(waited, 16)
    assert_eq(t.idle_calls(), one)
    // Backed off, the block closed: the usual check stops it, never a
    // record of `do`.
    @fs.write_text(t.db + ".rex-do", "fail")
    t.idle_calls() |> ignore
    t.close_block("block:a")
    assert_eq(
      t.idle_calls(),
      Map::from_array([
        ("whoami --json", 1),
        ("block inspect block:a --json", 1),
      ]),
    )
    assert_eq(t.shown("a"), "stopped")
    assert_eq(t.idle_calls(), {})
  })
}

///|
async test "Codex origins on one server refusing `rex do` cost one probe a pass, not one each, and each is still judged by its own block" {
  trial(t => {
    t.reply({ "fact": "f", "next": "await", "status": "waiting" })
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "a") |> ignore
    t.conversation("block:b", "thread-b")
    t.create_in(t.in_rex("block:b", "thread-b"), "b") |> ignore
    t.settle()
    @fs.write_text(t.db + ".rex-do", "fail")
    let fallback : Map[String, Int32] = Map::from_array([
      ("whoami --json", 1),
      ("block inspect block:a --json", 1),
      ("block call -s session:trial -b block:a title {}", 1),
      ("block inspect block:b --json", 1),
      ("block call -s session:trial -b block:b title {}", 1),
    ])
    let probed = fallback.copy()
    probed[glanced("block:a")] = 1
    assert_eq(t.idle_calls(), probed)
    assert_eq(t.idle_calls(), fallback)
    t.shows("block:b", "thread-other")
    t.close_block("block:a")
    let closing = probed.copy()
    closing.remove("block call -s session:trial -b block:a title {}")
    assert_eq(t.idle_calls(), closing)
    assert_eq(t.shown("a"), "stopped")
    assert_eq(t.origins_by_id()["b"].0, Json::boolean(false))
    @fs.remove(t.db + ".rex-do")
    t.idle_calls() |> ignore
    t.idle_calls() |> ignore
    assert_eq(t.idle_calls(), Map::from_array([(glanced("block:b"), 1)]))
  })
}

///|
async test "beside a Codex origin's one call, a Claude Code origin on the same server is asked as before" {
  trial(t => {
    t.reply({ "fact": "f", "next": "await", "status": "waiting" })
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "a") |> ignore
    @fs.write_text(t.db + ".rex-pid.block:c", "300")
    t.conversation("block:c", "conversation-c", engine="claude-code")
    t.create_in(
      t.in_rex("block:c", "conversation-c", engine="claude-code"),
      "c",
    )
    |> ignore
    t.settle()
    assert_eq(
      t.idle_calls(),
      Map::from_array([
        (glanced("block:a"), 1),
        ("whoami --json", 1),
        ("block inspect block:c --json", 1),
        ("block call -s session:trial -b block:c process {}", 1),
      ]),
    )
    let by = t.origins_by_id()
    assert_eq(by["a"].0, Json::boolean(true))
    assert_eq(by["c"].0, Json::boolean(true))
  })
}

///|
/// What `runner status` says of each bound origin, by mandate: whether it
/// shows its conversation, and what its last check found.
async fn Trial::origins_by_id(self : Trial) -> Map[String, (Json, Json)] {
  guard self.runner(["status"]) is { "origins": Array(origins), .. } else {
    fail("no origins")
  }
  let by : Map[String, (Json, Json)] = Map([])
  for o in origins {
    if o
      is {
        "id": String(id),
        "state": "bound",
        "shown": shown,
        "checked": checked,
        ..
      } {
      by[id.to_string()] = (shown, checked)
    }
  }
  by
}

///|
async test "waiting mandates sharing a block cost one Rex call a watch, each conversation judged by its own id, and one closure stops all and only its own" {
  trial(t => {
    t.reply({ "fact": "f", "next": "await", "status": "waiting" })
    t.conversation("block:a", "thread-a")
    t.conversation("block:b", "thread-c")
    for id in ["a1", "a2", "a3"] {
      t.create_in(t.in_rex("block:a", "thread-a"), id) |> ignore
    }
    t.create_in(t.in_rex("block:b", "thread-c"), "c") |> ignore
    t.settle()
    // A fourth in the same block, made while it showed another thread.
    t.shows("block:a", "thread-b")
    t.create_in(t.in_rex("block:a", "thread-b"), "b") |> ignore
    t.settle()
    t.shows("block:a", "thread-a")
    let delivered = @fs.read_text(t.db + ".deliver-calls")
    let shared : Map[String, Int32] = Map::from_array([
      (glanced("block:a"), 1),
      (glanced("block:b"), 1),
    ])
    let calls = t.idle_calls()
    assert_eq(calls, shared)
    let by = t.origins_by_id()
    for id in ["a1", "a2", "a3", "c"] {
      assert_eq(by[id].0, Json::boolean(true), msg=id)
    }
    assert_eq(by["b"].0, Json::boolean(false))
    // Each pass asks again: the title changed since is seen on the next.
    t.shows("block:a", "thread-b")
    assert_eq(t.idle_calls(), shared)
    let by = t.origins_by_id()
    for id in ["a1", "a2", "a3"] {
      assert_eq(by[id].0, Json::boolean(false), msg=id)
    }
    assert_eq(by["b"].0, Json::boolean(true))
    assert_eq(by["c"].0, Json::boolean(true))
    // Another host at the endpoint, or no server: nothing stops.
    t.close_block("block:a")
    @fs.write_text(t.db + ".rex-host", "host-other")
    assert_eq(
      t.idle_calls(),
      Map::from_array([
        (glanced("block:a"), 1),
        (glanced("block:b"), 1),
        ("whoami --json", 1),
      ]),
    )
    @fs.remove(t.db + ".rex-host")
    @fs.write_text(t.db + ".rex-down", "")
    t.idle_calls() |> ignore
    for id in ["a1", "a2", "a3", "b", "c"] {
      assert_true(t.shown(id) != "stopped", msg=id)
    }
    // The block's closure, confirmed once, stops its four and not the other.
    @fs.remove(t.db + ".rex-down")
    t.idle_calls() |> ignore
    for id in ["a1", "a2", "a3", "b"] {
      assert_eq(t.shown(id), "stopped", msg=id)
    }
    assert_true(t.shown("c") != "stopped")
    // No idle pass delivered anything; the trial checks no model ran.
    assert_eq(@fs.read_text(t.db + ".deliver-calls"), delivered)
  })
}

///|
async test "origins of stopped and expired mandates on blocks of their own cost no Rex call a watch, and a waiting one beside them costs what it does alone" {
  trial(t => {
    t.reply({ "fact": "f", "next": "await", "status": "waiting" })
    for pair in [("w", "a"), ("s1", "b"), ("s2", "c"), ("x", "d")] {
      let (id, b) = pair
      t.conversation("block:" + b, "thread-" + b)
      let here = t.in_rex("block:" + b, "thread-" + b)
      if id == "x" {
        t.from(here, [
          "mandate", "create", id, "--key", "open", "--words", "Review", "--outcome",
          "Validated", "--scope", "Samples", "--criterion", "Verify", "--next", "Start",
          "--deadline", "2000",
        ])
        |> ignore
        t.runner(["enable", id]) |> ignore
      } else {
        t.create_in(here, id) |> ignore
      }
    }
    t.settle()
    let alone : Map[String, Int32] = Map::from_array([(glanced("block:a"), 1)])
    for id in ["s1", "s2"] {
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
    t.clock(2000000L)
    assert_eq(t.shown("x"), "expired")
    let delivered = @fs.read_text(t.db + ".deliver-calls")
    assert_eq(t.idle_calls(), alone)
    assert_eq(t.idle_calls(), alone)
    // Their bindings stay, as history: bound, never closed by a watch.
    let by = t.origins_by_id()
    for id in ["s1", "s2", "x"] {
      assert_true(by.contains(id), msg=id)
    }
    guard t.runner(["status"]) is { "origins": Array(origins), .. } else {
      fail("no origins")
    }
    for o in origins {
      match o {
        { "id": "x", "state": "bound", "warning": String(w), .. } =>
          assert_true(
            w.contains("is expired: its block is no longer checked"),
            msg=w,
          )
        { "id": "s1" | "s2", "state": "bound", "warning": String(w), .. } =>
          assert_true(
            w.contains("is stopped: its block is no longer checked"),
            msg=w,
          )
        { "id": "s1" | "s2" | "x", .. } => fail(o.stringify())
        _ => ()
      }
    }
    // The waiting one ended too: no Rex call at all.
    invoke(t.exe, t.db, [
      "stop",
      "w",
      "--revision",
      t.revision("w"),
      "--key",
      "end",
    ])
    |> ignore
    assert_eq(t.idle_calls(), {})
    // A closure of the ended ones' blocks stops nothing and sends nothing.
    t.close_block("block:b")
    assert_eq(t.idle_calls(), {})
    assert_eq(t.shown("s1"), "stopped")
    assert_eq(@fs.read_text(t.db + ".deliver-calls"), delivered)
  })
}
