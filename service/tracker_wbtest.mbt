///|
test "tracker pure validators, inventory, leaks and ask refusals" {
  assert_true(checkout_name("app") && checkout_name("my-repo.v2"))
  assert_false(
    checkout_name("") ||
    checkout_name("-bad") ||
    checkout_name(".hidden") ||
    checkout_name("a/b"),
  )
  assert_eq(clip("abcdef", 3), "abc")
  assert_eq(number({ "number": 42 }), 42)
  assert_eq(number({ "number": "42" }), 0)
  assert_true(leaks("-----BEGIN RSA KEY-----"))
  assert_true(leaks("token=sk-12345678901234567890"))
  assert_false(leaks("ordinary error line on startup"))
  let rows : Array[Json] = [
    {
      "number": 2,
      "status": "open",
      "title": "Fix cache miss on startup",
      "reason": "open",
    },
    {
      "number": 5,
      "status": "closed",
      "title": "Drop unused flag",
      "reason": "landed",
    },
  ]
  assert_true(inventory(rows) is [{ "number": 5, .. }, { "number": 2, .. }])
  assert_true(ask({ "tracker": "open" }, "app", None, []) is Err(_))
  assert_true(ask({ "tracker": "delete" }, "app", Some(rows), []) is Err(_))
  assert_true(
    ask(
      {
        "tracker": "open",
        "tracker_title": "short",
        "tracker_seen": "seen",
        "tracker_do": "do",
        "tracker_check": "check",
        "tracker_why": "why",
      },
      "app",
      Some(rows),
      [],
    )
    is Err(_),
  )
  assert_true(
    ask(
      {
        "tracker": "open",
        "tracker_title": "-starts with dash title",
        "tracker_seen": "seen",
        "tracker_do": "do",
        "tracker_check": "check",
        "tracker_why": "why",
      },
      "app",
      Some(rows),
      [],
    )
    is Err(_),
  )
  assert_true(
    ask(
      {
        "tracker": "open",
        "tracker_title": "fix  cache   miss on startup",
        "tracker_seen": "seen",
        "tracker_do": "do",
        "tracker_check": "check",
        "tracker_why": "why",
      },
      "app",
      Some(rows),
      [],
    )
    is Err(_),
  )
  assert_true(
    ask(
      {
        "tracker": "open",
        "tracker_title": "Add timeout guard to sync",
        "tracker_seen": "command hung 30s",
        "tracker_do": "add timeout",
        "tracker_check": "test exits <2s",
        "tracker_why": "blocks runner",
      },
      "app",
      Some(rows),
      [],
    )
    is Ok(
      {
        kind: "open",
        issue: None,
        title: Some("Add timeout guard to sync"),
        ..
      },
    ),
  )
  assert_true(
    ask(
      {
        "tracker": "comment",
        "tracker_issue": 2,
        "tracker_seen": "reproduced again",
        "tracker_why": "still broken",
      },
      "app",
      Some(rows),
      [],
    )
    is Err(_),
  )
  assert_true(
    ask(
      {
        "tracker": "comment",
        "tracker_issue": 5,
        "tracker_seen": "reproduced again",
        "tracker_why": "still broken",
      },
      "app",
      Some(rows),
      [5],
    )
    is Err(_),
  )
  assert_true(
    ask(
      {
        "tracker": "comment",
        "tracker_issue": 2,
        "tracker_seen": "reproduced again",
        "tracker_why": "still broken",
      },
      "app",
      Some(rows),
      [2],
    )
    is Ok({ kind: "comment", issue: Some(2), title: None, .. }),
  )
}

///|
async test "tracker grantable, follows, context and revoke manage SQLite state" {
  @scratch.with_dir("tracker-wbtest", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    let raw =
      #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c"],"order":"validate","priority":"normal","mode":"ongoing","status":"ready","next":"n","evidence":[],"rounds":0}
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{}',?)",
        [Text(raw)],
      )
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore) VALUES('m',NULL,NULL,1,'act',0,2)",
        [],
      )
      tx.execute(
        "INSERT INTO following(id,source,digest,alerts) VALUES('m','app#2',0,0)",
        [],
      )
      tx.execute(
        "INSERT INTO grants(id,checkout,revision,writes,granted,revoked,why,serial) VALUES('m','app',1,3,0,NULL,NULL,1)",
        [],
      )
      tx.execute(
        "INSERT INTO actions(key,id,turn,checkout,kind,issue,marker,status,prepared,grant_serial) VALUES('runner-1','m',1,'app','open',7,'mk1','done',0,1)",
        [],
      )
      tx.execute(
        "INSERT INTO actions(key,id,turn,checkout,kind,issue,marker,status,prepared,grant_serial) VALUES('runner-2','m',2,'app','comment',2,'mk2','prepared',0,1)",
        [],
      )
    })
    |> ignore
    store.read(tx => {
      assert_true(grantable(tx, "m", Some(1)))
      assert_false(grantable(tx, "m", Some(2)))
      let g = granted(tx, "m").unwrap()
      assert_eq(g.checkout, "app")
      assert_eq(follows(tx, "m", "app"), [2, 7])
      let ctx = context(tx, "m", g, Some([]), hint="read via --issues")
      assert_true(
        ctx
        is {
          "checkout": "app",
          "issues": "read via --issues",
          "followed": [2, 7],
          ..
        },
      )
    })
    store.write(dry_run=false, tx => {
      assert_true(revoke(tx, "m", "owner revoked"))
      assert_false(revoke(tx, "m", "again"))
      assert_true(granted(tx, "m") is None)
      let st = tx.query("SELECT status FROM actions WHERE key='runner-2'", [])[0].text(
        0,
      )
      assert_eq(st, "revoked")
      tx.execute(
        "INSERT INTO actions(key,id,turn,checkout,kind,issue,marker,status,prepared,grant_serial,detail) VALUES('runner-3','m',3,'app','comment',2,'mk3','uncertain',0,1,'lost reply')",
        [],
      )
      assert_eq(resolve_actions(tx, "3"), 1)
      let resolved = tx.query(
          "SELECT status,detail FROM actions WHERE key='runner-3'",
          [],
        )[0]
      assert_eq(
        (resolved.text(0), resolved.text(1)),
        ("resolved", "lost reply"),
      )
      assert_eq(
        tx.query(
          "SELECT COUNT(*) FROM changes WHERE kind='tracker' AND id='runner-3'",
          [],
        )[0].int(0),
        1,
      )
    })
    |> ignore
  })
}
