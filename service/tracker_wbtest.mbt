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
      ["app#5"],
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
      ["app#2"],
    )
    is Ok({ kind: "comment", issue: Some(2), title: None, .. }),
  )
}

///|
test "a write goes to its project's checkout, to a named one its context or its own words hold, and nowhere else" {
  assert_true(target("", ["app"], ["app"], "") is Ok("app"))
  assert_true(target("", [], ["app"], "") is Ok("app"))
  // The project's own, beside what it only follows.
  assert_true(target("", ["app"], ["app", "lib"], "") is Ok("app"))
  assert_true(target("lib", ["app"], ["app", "lib"], "") is Ok("lib"))
  assert_true(
    target("web", ["app"], ["app"], "Ship web, then rest") is Ok("web"),
  )
  // Missing, ambiguous, or named by nothing the mandate holds.
  assert_true(target("", [], [], "app") is Err(_))
  assert_true(target("", [], ["app", "lib"], "") is Err(_))
  assert_true(target("", ["app", "lib"], ["app", "lib"], "") is Err(_))
  assert_true(target("other", ["app"], ["app"], "Ship website") is Err(_))
  assert_true(target("web", ["app"], ["app"], "Ship webhooks") is Err(_))
  assert_true(target("../web", ["app"], ["app"], "../web") is Err(_))
}

///|
test "a goal's checkouts are its members', each once" {
  assert_eq(
    member_checkouts({
      "asks": [{ "issue": "lib#4" }],
      "done": [{ "issue": "app#1" }, { "checkout": "lib", "number": 2 }],
    }),
    "app lib",
  )
  assert_eq(member_checkouts(Json::null()), "")
}

///|
test "a report's writes are the one beside it, then each of its list, nothing nested kept" {
  let report = parse_report(
    (
      #|{"fact":"f","tracker":"open","tracker_title":"t","tracker_writes":[{"tracker":"comment","tracker_issue":2,"extra":1,"tracker_seen":{"a":1}},7]}
    ),
  )
  assert_true(
    asked_writes(report)
    is [
      { "tracker": "open", .. },
      { "tracker": "comment", "tracker_issue": 2, .. } as second,
      Object(empty),
    ] &&
    second is Object(kept) &&
    kept.length() == 2 &&
    empty.is_empty(),
    msg=report.stringify(),
  )
}

///|
async test "taking a plan lets the same mandate retry both proposals, while a sent comment stays final" {
  let store = migrated()
  defer store.close()
  let decisions = []
  store.write(dry_run=false, tx => {
    tx.execute(
      "INSERT INTO actions(key,id,turn,checkout,kind,issue,title,text,marker,status,prepared) VALUES('a','m',7,'app','open',NULL,'Recover the sample','reason','mk1','planned',0),('b','m',7,'app','comment',2,NULL,'seen','mk2','planned',0)",
      [],
    )
    let repair : Ask = {
      kind: "open",
      title: Some("recover the sample"),
      issue: None,
      text: "new reason",
      distinct: [],
    }
    let comment : Ask = {
      kind: "comment",
      title: None,
      issue: Some(2),
      text: "seen",
      distinct: [],
    }
    let barred = () => {
      (
        asked_before(tx, "m", "app", repair) is Some(_),
        asked_before(tx, "m", "app", comment) is Some(_),
      )
    }
    decisions.push(barred())
    assert_eq(resolve_actions(tx, "7"), 2)
    decisions.push(barred())
    tx.execute("UPDATE actions SET status='done'", [])
    decisions.push(barred())
    tx.execute("UPDATE actions SET status='uncertain'", [])
    decisions.push(barred())
  })
  |> ignore
  assert_eq(decisions, [
    (true, true),
    (false, false),
    (false, true),
    (true, true),
  ])
}

///|
async test "known checkouts, follows, the turn's context and withdrawn writes come from SQLite" {
  let store = migrated()
  defer store.close()
  let raw =
    #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c"],"order":"validate","priority":"normal","mode":"ongoing","status":"ready","next":"n","evidence":[],"rounds":0}
  store.write(dry_run=false, tx => {
    for
      sql in [
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore) VALUES('m',NULL,NULL,1,'act',0,2)",
        "INSERT INTO following(id,source,digest,alerts,checkouts) VALUES('m','goal:7',0,0,'app lib')",
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,checkout) VALUES('m','s','h','s1','b1','codex','c1',0,'bound','web')",
        "INSERT INTO actions(key,id,turn,checkout,kind,issue,marker,status,prepared) VALUES('runner-1','m',1,'app','open',7,'mk1','done',0)",
        "INSERT INTO actions(key,id,turn,checkout,kind,issue,marker,status,prepared) VALUES('runner-2','m',2,'app','comment',2,'mk2','prepared',0)",
        "INSERT INTO actions(key,id,turn,checkout,kind,marker,status,prepared,ended,detail) VALUES('runner-0','m',0,'','open','mk0','refused',0,0,'no live tracker grant')",
      ] {
      tx.execute(sql, [])
    }
    assert_false(may_write(tx, "none"))
    tx.execute(
      "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{}',?)",
      [Text(raw)],
    )
    assert_true(may_write(tx, "m"))
    assert_eq(home_checkouts(tx, "m"), ["web"])
    assert_eq(known_checkouts(tx, "m"), ["web", "app", "lib"])
    assert_eq(follows(tx, "m"), ["app#7"])
    let ctx = context(tx, "m", "read via --issues")
    assert_true(
      ctx
      is {
        "checkout": "web",
        "checkouts": ["web", "app", "lib"],
        "issues": "read via --issues",
        "followed": ["app#7"],
        "held": [],
        ..
      },
    )
    // What an earlier build refused for want of its grant is no news.
    assert_false(ctx.stringify().contains("grant"), msg=ctx.stringify())
    withdraw_writes(tx, "m", "stopped")
    let st = tx.query(
        "SELECT status,detail FROM actions WHERE key='runner-2'",
        [],
      )[0]
    assert_eq(
      (st.text(0), st.text(1)),
      ("withdrawn", "the mandate was stopped before it was sent"),
    )
    tx.execute(
      "INSERT INTO actions(key,id,turn,checkout,kind,issue,marker,status,prepared,detail) VALUES('runner-3','m',3,'app','comment',2,'mk3','uncertain',0,'lost reply')",
      [],
    )
    assert_eq(resolve_actions(tx, "3"), 1)
    let resolved = tx.query(
        "SELECT status,detail FROM actions WHERE key='runner-3'",
        [],
      )[0]
    assert_eq((resolved.text(0), resolved.text(1)), ("resolved", "lost reply"))
    assert_eq(
      tx.query(
        "SELECT COUNT(*) FROM changes WHERE kind='tracker' AND id='runner-3'",
        [],
      )[0].int(0),
      1,
    )
  })
  |> ignore
}
