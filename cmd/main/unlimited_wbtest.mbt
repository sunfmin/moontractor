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
    assert_true(t.plan("finite") is { "remaining": 1, "seconds": 120, .. })
    let open = t.plan("open")
    assert_true(
      open is { "remaining": "unlimited", "seconds": "unlimited", .. },
      msg=open.stringify(),
    )
    // Each `once` is a fresh runner process: nothing counts down in memory.
    t.reply(step(1))
    assert_true(t.once("progress") is { "id": "finite", .. })
    for i in 2..<=4 {
      t.reply(step(i))
      assert_true(t.once("progress") is { "id": "open", .. })
    }
    // Two days on, the same.
    t.clock(1000000L + 2L * 86400000L)
    for i in 5..<=6 {
      t.reply(step(i))
      assert_true(t.once("progress") is { "id": "open", .. })
    }
    let spent = t.plan("finite")
    assert_true(
      spent is { "remaining": 0, .. } && !(spent is { "due_ms": _, .. }),
      msg=spent.stringify(),
    )
    assert_true(t.plan("open") is { "remaining": "unlimited", .. })
    // The turns are still measured, each in totals and its attempt.
    let state = t.runner(["status"])
    assert_true(
      state is { "totals": [{ "progress": 1, .. }, { "progress": 5, .. }], .. },
      msg=state.stringify(),
    )
    // A finite enable restores a count: one turn, then none.
    t.runner(["enable", "open", "--budget", "1", "--seconds", "60"]) |> ignore
    assert_true(t.plan("open") is { "remaining": 1, "seconds": 60, .. })
    t.reply(step(7))
    assert_true(t.once("progress") is { "id": "open", .. })
    t.reply(step(8))
    t.once("idle") |> ignore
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
  with_no_store(db => {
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
          "SELECT budget,seconds,(SELECT writes FROM grants) FROM enrollment",
          [],
        )[0]
      (r.int(0), r.int(1), r.int(2))
    })
    // No capacity is read any more: its deferrals are gone (docs/adr/0015).
    assert_eq(kept, (5, 60, 2))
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
