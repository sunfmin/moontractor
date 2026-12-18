///|
/// A report of step `n` that moves on: its own fact and next, still ready.
fn step(n : Int32) -> Json {
  {
    "fact": Json::string("measured step \{n}"),
    "next": Json::string("measure step \{n + 1}"),
    "status": "ready",
  }
}

///|
/// The runner's `runner status` plans of `t`, by mandate.
async fn Trial::plan(self : Trial, id : String) -> Json {
  let state = self.runner(["status"])
  guard state is { "plans": Array(plans), .. } else { fail(state.stringify()) }
  for p in plans {
    if p is { "brief": { "id": String(i), .. }, .. } && i == id {
      return p
    }
  }
  fail("no plan of \{id}: " + state.stringify())
}

///|
async test "an unlimited mandate keeps calling where a finite one is spent, across restarts and two days" {
  trial(t => {
    t.enroll("finite")
    t.runner(["enable", "finite", "--budget", "1", "--seconds", "120"])
    |> ignore
    t.enroll("open")
    t.runner(["enable", "open", "--unlimited"]) |> ignore
    assert_true(
      t.plan("finite")
      is { "remaining": 1, "seconds": 120, "stop_percent": 80, .. },
    )
    let open = t.plan("open")
    assert_true(
      open
      is {
        "remaining": "unlimited",
        "seconds": "unlimited",
        "stop_percent": 100,
        ..
      },
      msg=open.stringify(),
    )
    // Each `once` is a fresh runner process: nothing counts down in memory.
    t.reply(step(1))
    assert_true(t.once("progress") is { "id": "finite", .. })
    for i in 2..<=4 {
      t.reply(step(i))
      assert_true(t.once("progress") is { "id": "open", .. })
    }
    // Two days on, and on the other engine.
    t.clock(1000000L + 2L * 86400000L)
    @fs.write_text(t.db + ".claude", "")
    @fs.write_text(t.db + ".exit", "0")
    for i in 5..<=6 {
      let event : Json = {
        "type": "result",
        "subtype": "success",
        "is_error": false,
        "result": Json::string(step(i).stringify()),
      }
      @fs.write_text(t.db + ".reply", event.stringify() + "\n")
      assert_true(t.once("progress") is { "id": "open", .. })
    }
    @fs.remove(t.db + ".claude")
    @fs.remove(t.db + ".exit")
    let spent = t.plan("finite")
    assert_true(
      spent is { "remaining": 0, .. } && !(spent is { "due_ms": _, .. }),
      msg=spent.stringify(),
    )
    assert_true(t.plan("open") is { "remaining": "unlimited", .. })
    assert_eq(@fs.read_text(t.db + ".stops"), "80\n100\n100\n100\n100\n100\n")
    // The calls are still measured, each in totals and its attempt.
    let state = t.runner(["status"])
    assert_true(
      state is { "totals": [_, { "calls": 5, .. }], .. } ||
      state is { "totals": [{ "calls": 5, .. }, _], .. },
      msg=state.stringify(),
    )
    // A finite enable restores a count and a timer: one call, then none.
    t.runner(["enable", "open", "--budget", "1", "--seconds", "60"]) |> ignore
    assert_true(
      t.plan("open")
      is { "remaining": 1, "seconds": 60, "stop_percent": 80, .. },
    )
    t.reply(step(7))
    assert_true(t.once("progress") is { "id": "open", .. })
    t.reply(step(8))
    t.once("idle") |> ignore
  })
}

///|
async test "between 80 and 99 percent only an unlimited mandate runs, and a spent window holds it alone" {
  trial(t => {
    t.enroll("kept", options=["--priority", "urgent"])
    t.runner(["enable", "kept", "--budget", "8", "--seconds", "120"]) |> ignore
    t.enroll("open")
    t.runner(["enable", "open", "--unlimited"]) |> ignore
    @fs.write_text(t.db + ".used", "90")
    let diagnosis = t.runner(["diagnose"])
    assert_true(
      diagnosis is { "capacity": c, "unlimited_capacity": u, .. } &&
      c.stringify().contains("Wait") &&
      u.stringify().contains("Available"),
      msg=diagnosis.stringify(),
    )
    assert_true(t.once("deferred") is { "id": "kept", .. })
    t.reply(step(1))
    assert_true(t.once("progress") is { "id": "open", .. })
    let state = t.runner(["status"])
    assert_true(
      state is { "capacity": [_], "unlimited_capacity": Null, .. },
      msg=state.stringify(),
    )
    // A spent window, then a missing reading, holds the unlimited one too;
    // the missing reading holds both policies.
    for value in ["100", "null"] {
      @fs.write_text(t.db + ".used", value)
      if value == "null" {
        t.clock(1300000L)
        assert_true(t.once("deferred") is { "id": "kept", .. })
      }
      assert_true(t.once("deferred") is { "id": "open", .. })
      assert_true(
        t.runner(["status"])
        is { "unlimited_capacity": [{ "retry_ms": Number(_, ..), .. }], .. },
      )
    }
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n")
    // Each policy's deferral lifts on its own clock.
    @fs.remove(t.db + ".used")
    t.clock(1600000L)
    t.reply(step(2))
    assert_true(t.once("progress") is { "id": "kept", .. })
  })
}

///|
async test "an unlimited call has no timer yet ends when its mandate is disabled" {
  trial(t => {
    t.enroll("index")
    t.runner(["enable", "index", "--budget", "8", "--seconds", "1"]) |> ignore
    t.reply(checked)
    @fs.write_text(t.db + ".hold", "")
    t.once("uncertain") |> ignore
    t.runner(["resolve", "1"]) |> ignore
    t.runner(["enable", "index", "--unlimited"]) |> ignore
    let id = queued_id(t.runner(["once"]))
    @async.with_timeout(10000, () => {
      while @fs.read_text(t.db + ".effects") != "effect\neffect\n" {
        @async.sleep(10)
      }
    })
    // Past the second a finite call was allowed, it is still in flight.
    @async.sleep(1500)
    assert_true(
      t.runner(["status"])
      is { "attempts": [{ "turn": 2, "outcome": "external", .. }, ..], .. },
    )
    t.runner(["disable", "index"]) |> ignore
    let (code, out, _) = run(
      ["--db", t.db, "job", "wait", id, "--timeout", "5"],
      exe=t.exe,
    )
    assert_eq(code, 0, msg=out)
    assert_true(@fs.exists(t.db + ".hold"))
    assert_false(
      t.runner(["status"])
      is { "attempts": [{ "turn": 2, "outcome": "external", .. }, ..], .. },
    )
    @fs.remove(t.db + ".hold")
  })
}

///|
/// A report of step `n` that asks for one new issue of its own.
fn filing(n : Int32) -> Json {
  guard step(n) is Object(fields) else { panic() }
  fields["tracker"] = "open"
  fields["tracker_title"] = Json::string("Cursor lost after restart, case \{n}")
  fields["tracker_seen"] = "moontractor changes printed 0 rows"
  fields["tracker_do"] = "keep the cursor"
  fields["tracker_check"] = "a restart answers the rows"
  fields["tracker_why"] = "the mandate cannot verify without it"
  Json::object(fields)
}

///|
async test "an unlimited grant files a 21st write and a finite grant counts again" {
  trial(t => {
    t.enroll("index")
    for
      args in [
        ["enable", "index", "--unlimited", "--budget", "3"],
        ["enable", "index", "--unlimited", "--seconds", "60"],
        ["enable", "index", "--budget", "0"],
        [
          "grant", "index", "--checkout", "fixes", "--revision", "1", "--unlimited",
          "--writes", "3",
        ],
        [
          "grant", "index", "--checkout", "fixes", "--revision", "1", "--writes",
          "0",
        ],
        [
          "grant", "index", "--checkout", "fixes", "--revision", "9", "--unlimited",
        ],
      ] {
      assert_true(t.refused(args) is { "error": _, .. }, msg=args.join(" "))
    }
    // Unlimited calls grant no writes.
    assert_true(
      t.runner(["enable", "index", "--unlimited"]) is { "grants": [], .. },
    )
    assert_true(
      t.runner([
        "grant", "index", "--checkout", "fixes", "--revision", "1", "--unlimited",
      ])
      is { "grants": [{ "writes": "unlimited", "revoked_ms": Null, .. }], .. },
    )
    for n in 1..<=21 {
      t.reply(filing(n))
      let answer = t.once("progress")
      assert_true(
        answer
        is { "tracker": { "status": "done", "issue": Number(i, ..), .. }, .. } &&
        i == n.to_double(),
        msg=answer.stringify(),
      )
    }
    assert_true(
      @fs.read_text(t.db + ".prompt").contains("\"writes_left\":\"unlimited\""),
    )
    assert_true(t.effects().contains("added 21\n"))
    let revision = match invoke(t.exe, t.db, ["show", "index"]) {
      { "mandate": { "revision": Number(r, ..), .. }, .. } => r.to_int()
      other => fail(other.stringify())
    }
    t.runner([
      "grant",
      "index",
      "--checkout",
      "fixes",
      "--revision",
      revision.to_string(),
      "--writes",
      "1",
    ])
    |> ignore
    t.reply(filing(22))
    assert_true(
      t.once("progress") is { "tracker": { "status": "done", .. }, .. },
    )
    t.reply(filing(23))
    let spent = t.once("progress")
    assert_true(
      spent
      is {
        "tracker": {
          "status": "refused",
          "detail": "the grant has no writes left",
          ..
        },
        ..
      },
      msg=spent.stringify(),
    )
    assert_true(t.runner(["status"]) is { "grants": [{ "writes": 0, .. }], .. })
  })
}

///|
async test "a store from before unlimited keeps its finite enrollment and grant" {
  with_store(db => {
    let old = @db.open(db, migrations=@core.migrations[:6].to_owned())
    old.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed) VALUES('index',5,60,1,'act',0)",
        [],
      )
      tx.execute(
        "INSERT INTO grants VALUES('index','fixes',1,2,0,NULL,NULL,1)",
        [],
      )
      tx.execute("INSERT INTO capacity VALUES(1,5,'interactive reserve')", [])
    })
    |> ignore
    old.close()
    let store = jobs_store(db)
    defer store.close()
    let kept = store.read(tx => {
      let r = tx.query(
          "SELECT budget,seconds,(SELECT writes FROM grants),(SELECT slot FROM capacity WHERE retry=5) FROM enrollment",
          [],
        )[0]
      (r.int(0), r.int(1), r.int(2), r.int(3))
    })
    // The reserve's deferral, now kept under its stop percent.
    assert_eq(kept, (5, 60, 2, 80))
    // Half an unlimited policy is no state the store holds.
    let refused = try
      store.write(dry_run=false, tx => {
        tx.execute("UPDATE enrollment SET budget=NULL", [])
      })
    catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
  })
}
