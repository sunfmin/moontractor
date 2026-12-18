///|
/// The text of `t`'s stand-in record `name`, empty when none was kept.
async fn Trial::kept(self : Trial, name : String) -> String {
  let path = self.db + "." + name
  if @fs.exists(path) {
    @fs.read_text(path)
  } else {
    ""
  }
}

///|
/// Forget the stand-in's records of picks, probes and runs.
async fn Trial::forget(self : Trial) -> Unit {
  for name in ["calls", "picks", "stops", "runs"] {
    if @fs.exists(self.db + "." + name) {
      @fs.remove(self.db + "." + name)
    }
  }
}

///|
/// A Claude Code reply carrying report `json`.
async fn Trial::claude_reply(self : Trial, json : Json) -> Unit {
  let event : Json = {
    "type": "result",
    "subtype": "success",
    "is_error": false,
    "result": Json::string(json.stringify()),
  }
  @fs.write_text(self.db + ".reply", event.stringify() + "\n")
  @fs.write_text(self.db + ".exit", "0")
}

///|
async test "plain enable and grant hold no local quotas, and numbers opt back in" {
  trial(t => {
    // Trial::enroll enables with no numbers.
    t.enroll("open")
    let plan = t.plan("open")
    assert_true(
      plan
      is {
        "remaining": "unlimited",
        "seconds": "unlimited",
        "stop_percent": 100,
        ..
      },
      msg=plan.stringify(),
    )
    // No numbers on a grant: no count of writes.
    assert_true(
      t.runner(["grant", "open", "--checkout", "fixes", "--revision", "1"])
      is { "grants": [{ "writes": "unlimited", .. }], .. },
    )
    // Numbers are a finite policy, both together; enabling again with none,
    // or with its synonym --unlimited, lifts them.
    for lift in [[], ["--unlimited"]] {
      t.runner(["enable", "open", "--budget", "2", "--seconds", "60"]) |> ignore
      assert_true(
        t.plan("open")
        is { "remaining": 2, "seconds": 60, "stop_percent": 80, .. },
      )
      t.runner(["enable", "open", ..lift]) |> ignore
      assert_true(
        t.plan("open")
        is {
          "remaining": "unlimited",
          "seconds": "unlimited",
          "stop_percent": 100,
          ..
        },
      )
    }
    // A grant's numbers, then none again.
    t.runner([
      "grant", "open", "--checkout", "fixes", "--revision", "1", "--writes", "2",
    ])
    |> ignore
    assert_true(t.runner(["status"]) is { "grants": [{ "writes": 2, .. }], .. })
    t.runner(["grant", "open", "--checkout", "fixes", "--revision", "1"])
    |> ignore
    assert_true(
      t.runner(["status"]) is { "grants": [{ "writes": "unlimited", .. }], .. },
    )
    // One number alone would bring in a limit nobody chose; refused, as are
    // invalid numbers and numbers beside --unlimited. Nothing changes.
    for
      args in [
        ["enable", "open", "--budget", "3"],
        ["enable", "open", "--seconds", "60"],
        ["enable", "open", "--budget", "0", "--seconds", "60"],
        ["enable", "open", "--budget", "3", "--seconds", "901"],
        ["enable", "open", "--budget", "3", "--seconds", "0"],
        ["enable", "open", "--unlimited", "--budget", "3", "--seconds", "60"],
        [
          "grant", "open", "--checkout", "fixes", "--revision", "1", "--writes",
          "0",
        ],
        [
          "grant", "open", "--checkout", "fixes", "--revision", "1", "--writes",
          "21",
        ],
      ] {
      assert_true(t.refused(args) is { "error": _, .. }, msg=args.join(" "))
    }
    assert_true(
      t.plan("open") is { "remaining": "unlimited", "seconds": "unlimited", .. },
    )
    assert_true(
      t.runner(["status"]) is { "grants": [{ "writes": "unlimited", .. }], .. },
    )
  })
}

///|
async test "choices a store already holds, a spent zero among them, outlive restarts and others' plain enables" {
  trial(t => {
    t.enroll("spent")
    t.enroll("kept")
    t.enroll("open")
    // As an earlier version left them: finite numbers, one count spent,
    // and a spent grant.
    let store = jobs_store(t.db)
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE enrollment SET budget=0, seconds=120 WHERE id='spent'",
        [],
      )
      tx.execute("UPDATE enrollment SET budget=5, seconds=60 WHERE id='kept'", [])
      tx.execute(
        "INSERT INTO grants VALUES('kept','fixes',1,0,0,NULL,NULL,1)",
        [],
      )
    })
    |> ignore
    store.close()
    // A plain enable of another mandate, and passes each in a fresh
    // process, change none of it.
    t.runner(["enable", "open"]) |> ignore
    for i in 1..<=2 {
      t.reply({
        "fact": Json::string("measured \{i}"),
        "next": Json::string("measure \{i + 1}"),
        "status": "ready",
      })
      assert_true(t.once("progress") is { "id": "kept" | "open", .. })
    }
    let spent = t.plan("spent")
    assert_true(
      spent is { "remaining": 0, "seconds": 120, "stop_percent": 80, .. } &&
      !(spent is { "due_ms": _, .. }),
      msg=spent.stringify(),
    )
    assert_true(t.plan("kept") is { "seconds": 60, "stop_percent": 80, .. })
    assert_true(t.plan("open") is { "remaining": "unlimited", .. })
    assert_true(t.runner(["status"]) is { "grants": [{ "writes": 0, .. }], .. })
  })
}

///|
async test "a stale first pick falls back once to the other engine, in diagnosis and in the turn" {
  trial(t => {
    t.enroll("open")
    // Claude Code first, its fresh reading carrying a stale window.
    @fs.write_text(t.db + ".claude", "")
    @fs.write_text(t.db + ".stale-claude", "")
    let diagnosis = t.runner(["diagnose"])
    guard diagnosis is { "unlimited_capacity": u, .. } else {
      fail(diagnosis.stringify())
    }
    assert_true(
      u.stringify().contains("Available") && u.stringify().contains("codex"),
      msg=diagnosis.stringify(),
    )
    t.forget()
    t.reply(step(1))
    assert_true(t.once("progress") is { "id": "open", .. })
    assert_eq(t.kept("picks"), "codex claude-code\ncodex\n")
    assert_eq(t.kept("calls"), "pick\nstatus\npick\nstatus\nrun\n")
    assert_eq(t.kept("runs"), "test\n")
    // The other direction: Codex first and stale, Claude Code fresh.
    @fs.remove(t.db + ".claude")
    @fs.remove(t.db + ".stale-claude")
    @fs.write_text(t.db + ".stale-test", "")
    let diagnosis = t.runner(["diagnose"])
    assert_true(
      diagnosis.stringify().contains("claude-code"),
      msg=diagnosis.stringify(),
    )
    t.forget()
    t.claude_reply(step(2))
    assert_true(t.once("progress") is { "id": "open", .. })
    assert_eq(t.kept("picks"), "codex claude-code\nclaude-code\n")
    assert_eq(t.kept("runs"), "claude\n")
    @fs.remove(t.db + ".exit")
  })
}

///|
async test "no viable engine defers after one pick of each, and a good first pick probes nothing more" {
  trial(t => {
    t.enroll("open")
    @fs.write_text(t.db + ".stale-test", "")
    @fs.write_text(t.db + ".stale-claude", "")
    t.reply(step(1))
    assert_true(t.once("deferred") is { "id": "open", .. })
    assert_eq(t.kept("picks"), "codex claude-code\nclaude-code\n")
    assert_eq(t.kept("runs"), "")
    let state = t.runner(["status"])
    assert_true(
      state is { "unlimited_capacity": [{ "reason": String(reason), .. }], .. } &&
      reason.contains("unknown limits"),
      msg=state.stringify(),
    )
    // Both healthy, the deferral lifted: one pick, one status, one run.
    @fs.remove(t.db + ".stale-test")
    @fs.remove(t.db + ".stale-claude")
    t.clock(1300000L + 1000L)
    t.forget()
    assert_true(t.once("progress") is { "id": "open", .. })
    assert_eq(t.kept("calls"), "pick\nstatus\nrun\n")
    assert_eq(t.kept("runs"), "test\n")
  })
}

///|
async test "an old Codex reading is read again before its turn, an old Claude Code one is not" {
  trial(t => {
    t.enroll("open")
    // Codex first, its reading old: read, judged again, run.
    @fs.write_text(t.db + ".old-test", "")
    t.reply(step(1))
    assert_true(t.once("progress") is { "id": "open", .. })
    assert_eq(t.kept("calls"), "pick\nstatus\nread\nstatus\nrun\n")
    assert_eq(t.kept("runs"), "test\n")
    // Claude Code first, its reading old: never read, the other engine run.
    @fs.write_text(t.db + ".claude", "")
    @fs.write_text(t.db + ".old-claude", "")
    t.forget()
    t.reply(step(2))
    assert_true(t.once("progress") is { "id": "open", .. })
    assert_eq(t.kept("calls"), "pick\nstatus\npick\nstatus\nrun\n")
    assert_eq(t.kept("runs"), "test\n")
  })
}

///|
async test "a reading past the stop defers the pick, as the reserve below the limit and as an exhausted window at it" {
  trial(t => {
    t.enroll("open")
    // The pick judged a reading under the stop; the one read after it is
    // past the reserve, under the limit.
    @fs.write_text(t.db + ".status-used", "85")
    let diagnosis = t.runner(["diagnose"])
    guard diagnosis is { "capacity": reserve, "unlimited_capacity": limit, .. } else {
      fail(diagnosis.stringify())
    }
    assert_true(
      reserve.stringify().contains("interactive reserve") &&
      limit.stringify().contains("Available"),
      msg=diagnosis.stringify(),
    )
    // At the limit, both defer, each saying why.
    @fs.write_text(t.db + ".status-used", "100")
    let diagnosis = t.runner(["diagnose"])
    guard diagnosis is { "capacity": reserve, "unlimited_capacity": limit, .. } else {
      fail(diagnosis.stringify())
    }
    assert_true(
      reserve.stringify().contains("interactive reserve") &&
      limit.stringify().contains("window exhausted") &&
      !limit.stringify().contains("Available"),
      msg=diagnosis.stringify(),
    )
  })
}
