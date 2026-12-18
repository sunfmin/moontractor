///|
async test "plain enable and grant hold no local quotas, and numbers opt back in" {
  trial(t => {
    // Trial::enroll enables with no numbers.
    t.enroll("open")
    let plan = t.plan("open")
    assert_true(
      plan is { "remaining": "unlimited", "seconds": "unlimited", .. },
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
      assert_true(t.plan("open") is { "remaining": 2, "seconds": 60, .. })
      t.runner(["enable", "open", ..lift]) |> ignore
      assert_true(
        t.plan("open")
        is { "remaining": "unlimited", "seconds": "unlimited", .. },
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
      spent is { "remaining": 0, "seconds": 120, .. } &&
      !(spent is { "due_ms": _, .. }),
      msg=spent.stringify(),
    )
    assert_true(t.plan("kept") is { "seconds": 60, .. })
    assert_true(t.plan("open") is { "remaining": "unlimited", .. })
    assert_true(t.runner(["status"]) is { "grants": [{ "writes": 0, .. }], .. })
  })
}
