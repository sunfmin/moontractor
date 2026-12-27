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
async test "a mandate can propose every distinct repair its turns find" {
  trial(t => {
    t.enroll("index")
    t.in_project()
    for
      args in [
        ["enable", "index", "--unlimited", "--budget", "3"],
        ["enable", "index", "--unlimited", "--seconds", "60"],
        ["enable", "index", "--budget", "0"],
      ] {
      assert_true(t.refused(args) is { "error": _, .. }, msg=args.join(" "))
    }
    // More in one report than an earlier build allowed under a whole grant.
    guard filing(1) is Object(report) else { panic() }
    report["tracker_writes"] = Json::array(Array::makei(21, n => filing(n + 2)))
    t.reply(Json::object(report))
    let answer = t.once("progress")
    guard answer is { "tracker": Array(sent), .. } else {
      fail(answer.stringify())
    }
    assert_eq(sent.length(), 22)
    for r in sent {
      assert_true(
        r is { "status": "planned", "issue": Null, .. },
        msg=r.stringify(),
      )
    }
    t.reply(filing(23))
    assert_true(
      t.once("progress")
      is { "tracker": [{ "status": "planned", "issue": Null, .. }], .. },
    )
    assert_eq(plan_names(t.export_tasks(["runner", "status"])).length(), 23)
  })
}

///|
async test "a store from before unlimited keeps its finite enrollment, and its grant as history" {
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
