///|
test "spelled, quoted, absolute and refusal format runner commands and answers" {
  assert_eq(quoted("a'b"), "'a'\\''b'")
  assert_true(absolute("/abs/path") == "/abs/path")
  let env : Map[String, String] = {
    "HOME": "/Users/alice",
    "MOONTRACTOR_DB": "/custom/db.sqlite",
  }
  assert_eq(
    spelled(
      "/opt/bin/moontractor",
      Some("/opt/bin/moontractor"),
      "/Users/alice/.local/share/moontractor/moontractor.db",
      env,
    ),
    "moontractor runner",
  )
  assert_eq(
    spelled("/Users/alice/my dir/mt", None, "/Users/alice/store.db", env),
    "~/'my dir/mt' --db ~/store.db runner",
  )
  assert_true(refusal(handoff({ "ok": true })) is None)
  assert_eq(refusal(@core.Answer::usage("bad input")), Some("bad input"))
  assert_eq(refusal(Queued(job="1")), Some("refused"))
}

///|
async test "Turn::report, postpone and apply handle progress, waits, refusals, finish and review" {
  let store = migrated()
  defer store.close()
  let raw =
    #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c1"],"order":"validate","priority":"normal","mode":"ongoing","status":"ready","next":"step1","evidence":[],"rounds":0}
  in_job(store, job => {
    let exercise = fn(tx : @db.Tx) raise {
      tx.execute(
        "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{}',?)",
        [Text(raw)],
      )
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,due,phase,changed,explore) VALUES('m',NULL,NULL,1,0,'act',0,1)",
        [],
      )
      tx.execute(
        "INSERT INTO following(id,source,digest,alerts,wake) VALUES('m','app#1',0,0,10)",
        [],
      )
      let plan = plan_for(tx, "m").unwrap()
      let turn : Turn = { plan, number: 1, job, }
      // Turn::report rejects non-object / malformed values and strips unknown keys.
      assert_true(turn.report(Json::null(), "rk1") is None)
      assert_true(turn.report({ "fact": 1 }, "rk1") is None)
      assert_true(
        turn.report(
          {
            "fact": "did step1",
            "next": "step2",
            "status": "ready",
            "extra": "ignored",
          },
          "rk1",
        )
        is Some(_),
      )
      // Turn::postpone pushes both enrollment.due and following.wake forward.
      turn.postpone(tx, 60000L, "deferred test")
      let wake = tx.query("SELECT wake FROM following WHERE id='m'", [])[0].int64(
        0,
      )
      assert_true(wake >= 60000L)
      // An archived issue can have both evidence and an old wake. Neither
      // belongs in a live origin's next turn.
      tx.execute("UPDATE following SET evidence='archived' WHERE id='m'", [])
      let (details, fresh) = turn.framed(tx, tracker=Json::null(), first=false)
      // 1) Progress report advances revision and records progress outcome.
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(1,'m',1,'1',1,'act',0,0,'external')",
        [],
      )
      let r1 = turn.apply(tx, {
        report: { "fact": "did step1", "next": "step2", "status": "ready" },
        usage: Json::null(),
      })
      assert_true(r1 is { "runner": "progress", "turn": 1, .. })
      // 2) Timed waiting report with not_before sets phase='unblock' and hold=1.
      let p2 = plan_for(tx, "m").unwrap()
      let t2 : Turn = { plan: p2, number: 2, job, }
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(2,'m',?, '1',1,'act',0,0,'external')",
        [Int(p2.brief.revision)],
      )
      let r2 = t2.apply(tx, {
        report: {
          "fact": "waiting on build",
          "next": "check build",
          "status": "waiting",
          "wake_seconds": 120,
          "not_before": true,
        },
        usage: Json::null(),
      })
      assert_true(r2 is { "runner": "waiting", .. })
      assert_eq(
        tx.query("SELECT phase,hold FROM enrollment WHERE id='m'", [])[0].int(1),
        1,
      )
      // 3) Finish refused beside valid kept report triggers correction warning.
      let p3 = plan_for(tx, "m").unwrap()
      let t3 : Turn = { plan: p3, number: 3, job, }
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(3,'m',?,'1',1,'act',0,0,'external')",
        [Int(p3.brief.revision)],
      )
      let r3 = t3.apply(tx, {
        report: {
          "fact": "tried finish early",
          "next": "verify",
          "status": "ready",
          "finish": true,
        },
        usage: Json::null(),
      })
      assert_true(r3 is { "runner": "progress", .. })
      assert_true(
        tx.query("SELECT pending FROM enrollment WHERE id='m'", [])[0]
        .text(0)
        .contains("finish was refused"),
      )
      // 4) Untimed waiting report with await='owner' sets due=NULL and awaits='owner'.
      let p4 = plan_for(tx, "m").unwrap()
      let t4 : Turn = { plan: p4, number: 4, job, }
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(4,'m',?,'1',1,'act',0,0,'external')",
        [Int(p4.brief.revision)],
      )
      let r4 = t4.apply(tx, {
        report: {
          "fact": "await owner decision",
          "next": "proceed",
          "status": "waiting",
          "await": "owner",
        },
        usage: Json::null(),
      })
      assert_true(r4 is { "runner": "waiting", .. })
      assert_eq(
        tx.query("SELECT awaits FROM enrollment WHERE id='m'", [])[0].text(0),
        "owner",
      )
      // 5) Invalid report refuses and queues correction; second refusal in correct waits visibly.
      let p5 = plan_for(tx, "m").unwrap()
      let t5 : Turn = { plan: p5, number: 5, job, }
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(5,'m',?,'1',1,'act',0,0,'external')",
        [Int(p5.brief.revision)],
      )
      let r5 = t5.apply(tx, { report: { "fact": 123 }, usage: Json::null(), })
      assert_true(r5 is { "runner": "rejected", .. })
      let p6 = plan_for(tx, "m").unwrap()
      let t6 : Turn = { plan: { ..p6, phase: "correct", }, number: 6, job, }
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(6,'m',?,'1',1,'correct',0,0,'external')",
        [Int(p6.brief.revision)],
      )
      let r6 = t6.apply(tx, { report: { "fact": 456 }, usage: Json::null(), })
      assert_true(r6 is { "runner": "rejected", .. })
      assert_true(
        tx.query("SELECT due FROM enrollment WHERE id='m'", [])[0].is_null(0),
      )
      // 6) Valid review report sets outcome='reviewed', phase='experiment' and pending.independent_review.
      let p7 = plan_for(tx, "m").unwrap()
      let t7 : Turn = { plan: { ..p7, phase: "review", }, number: 7, job, }
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(7,'m',?,'1',1,'review',0,0,'reviewing')",
        [Int(p7.brief.revision)],
      )
      let r7 = t7.apply(tx, {
        report: {
          "fact": "review done",
          "next": "run exp",
          "status": "ready",
          "review": "cause is X",
          "hypothesis": "try Y",
          "experiment": "measure Y",
          "falsifier": "if slower drop Y",
        },
        usage: Json::null(),
      })
      assert_true(r7 is { "runner": "reviewed", .. })
      assert_true(
        tx.query("SELECT pending FROM enrollment WHERE id='m'", [])[0]
        .text(0)
        .contains("independent_review"),
      )
      // 7) A review that saw something but judges nothing is refused.
      let p8 = plan_for(tx, "m").unwrap()
      let t8 : Turn = { plan: { ..p8, phase: "review", }, number: 8, job, }
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(8,'m',?,'1',1,'review',0,0,'reviewing')",
        [Int(p8.brief.revision)],
      )
      let r8 = t8.apply(tx, {
        report: {
          "fact": "ran the experiment",
          "next": "go on",
          "status": "ready",
          "review": "",
          "observation": "Y was slower",
        },
        usage: Json::null(),
      })
      assert_true(r8 is { "runner": "rejected", .. }, msg=r8.stringify())
      // A crew can supply linked evidence, but never tracker issue waits.
      tx.execute("UPDATE following SET source='crew:Test crew' WHERE id='m'", [])
      let waits = []
      for i, named in ["each", "app#1"] {
        let p = plan_for(tx, "m").unwrap()
        let t : Turn = { plan: { ..p, phase: "act", }, number: 9 + i, job, }
        tx.execute(
          "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(?,'m',?,'1',1,'act',0,0,'external')",
          [Int(t.number), Int(p.brief.revision)],
        )
        let answer = t.apply(tx, {
          report: {
            "fact": "waiting for a repair",
            "next": "verify the repair",
            "status": "waiting",
            "await": Json::string(named),
          },
          usage: Json::null(),
        })
        waits.push(answer)
      }
      (fresh, details.contains("linked"), waits)
    }
    let (fresh, linked, waits) = store.write(dry_run=false, exercise).0
    assert_eq((fresh, linked), (false, false))
    for answer in waits {
      assert_true(
        answer
        is {
          "runner": "rejected",
          "refused": "await linked for a followed crew, owner, or installed:PROGRAM>=VERSION",
          ..
        },
        msg=answer.stringify(),
      )
    }
  })
}

///|
fn test_decide(
  review~ : Bool = false,
  exploring~ : Bool = false,
  repair? : String,
  stalls~ : Int32 = 0,
  fruitless~ : Bool = false,
  waiting~ : Bool = false,
  finished~ : Bool = false,
  stalled~ : Bool = false,
  has_evidence~ : Bool = false,
  timer? : Int64,
  not_before~ : Bool = false,
  awaited? : String,
  awaits? : String,
  came? : String,
) -> (String, Int64?, String, String?) {
  decide_turn(
    at=1000L,
    review~,
    exploring~,
    repair~,
    stalls~,
    fruitless~,
    waiting~,
    finished~,
    stalled~,
    has_evidence~,
    timer~,
    not_before~,
    awaited~,
    awaits~,
    came~,
  )
}

///|
test "decide_turn computes pure phase, timer, repair, fruitless and came preemption without SQLite" {
  assert_eq(
    test_decide(review=true),
    ("experiment", Some(1000L), "the experiment the review designed", None),
  )
  assert_eq(
    test_decide(exploring=true, repair="p1", timer=500L, not_before=true),
    (
      "review",
      Some(1500L),
      repair_review + "p1, at the agent's not-before",
      None,
    ),
  )
  assert_eq(
    test_decide(fruitless=true, stalled=true),
    ("act", None, "a review and its experiment changed nothing", None),
  )
  assert_eq(
    test_decide(stalled=true),
    ("act", Some(1000L + backoff(0)), "backoff after an unchanged result", None),
  )
  assert_eq(
    test_decide(repair="p1"),
    ("review", Some(1000L), repair_review + "p1", None),
  )
  assert_eq(
    test_decide(repair="p1", timer=500L),
    (
      "review",
      Some(1500L),
      repair_review +
      "p1, at the agent's fallback check; new evidence comes first",
      None,
    ),
  )
  assert_eq(
    test_decide(stalls=2, timer=500L),
    ("review", Some(1000L + backoff(2)), fallback_check_why, None),
  )
  assert_eq(
    test_decide(fruitless=true, waiting=true),
    ("explore", None, "a review and its experiment changed nothing", None),
  )
  assert_eq(
    test_decide(waiting=true, awaited="owner", awaits="owner"),
    ("explore", None, waiting_await_prefix + "owner", Some("owner")),
  )
  assert_eq(
    test_decide(waiting=true, awaits="owner"),
    ("explore", None, waiting_outside, Some("owner")),
  )
  assert_eq(
    test_decide(has_evidence=true),
    ("verify", Some(1000L), ready_work_why, None),
  )
  assert_eq(
    test_decide(waiting=true, timer=500L, came="installed came"),
    ("unblock", Some(1000L), "installed came", None),
  )
  assert_eq(
    test_decide(
      waiting=true,
      timer=500L,
      not_before=true,
      came="installed came",
    ),
    ("unblock", Some(1500L), "installed came", None),
  )
}

///|
fn owner_report(
  tx : @db.Tx,
  key : String,
  revision : Int32,
  fact : String,
) -> @core.Answer raise {
  append(
    tx,
    Report(
      id="m",
      key~,
      revision~,
      dry_run=false,
      next="proceed",
      status="ready",
      fact~,
      reference=None,
      check=None,
      validation=None,
      withdraw=None,
      failed=None,
      hypothesis=None,
      before=None,
      after=None,
      timing=None,
      resources=None,
      quality=None,
      unknowns=None,
      measured=None,
      value=None,
      unit=None,
      subject=None,
      hold=None,
      drop=None,
    ),
    "m",
    key,
    manual=true,
  )
}

///|
async test "a turn's answer and finish apply once beside the owner's writes under the keys a turn's would take, which stay the owner's and keep their retries" {
  let store = migrated()
  defer store.close()
  let raw =
    #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c1","c2"],"order":"validate","priority":"normal","mode":"ongoing","status":"ready","next":"step1","evidence":[],"rounds":0}
  in_job(store, job => {
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{}',?)",
        [Text(raw)],
      )
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,due,phase,changed,explore) VALUES('m',NULL,NULL,1,0,'act',0,0)",
        [],
      )
      // The owner's writes take the keys turns 1 and 2 would: one
      // applied, one stale, and the key of turn 2's finish.
      assert_true(owner_report(tx, "runner-1", 1, "manual") is Handoff(_))
      assert_true(owner_report(tx, "runner-2", 1, "old") is Handoff(_))
      assert_true(
        owner_report(tx, "runner-2-finish", 2, "manual too") is Handoff(_),
      )
      let owners = tx.query(
        "SELECT key,request,brief IS NULL,turn IS NULL FROM history WHERE key LIKE 'runner-%' ORDER BY seq",
        [],
      )
      // Turn 1 answers with check 1.
      let p1 = plan_for(tx, "m").unwrap()
      let t1 : Turn = { plan: p1, number: 1, job, }
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(1,'m',?,'1',1,'act',0,0,'external')",
        [Int(p1.brief.revision)],
      )
      let r1 = t1.apply(tx, {
        report: {
          "fact": "check 1 passes",
          "next": "check 2",
          "status": "ready",
          "check": 1,
          "validation": "test",
          "reference": "log",
        },
        usage: Json::null(),
      })
      assert_false(r1 is { "runner": "rejected", .. }, msg=r1.stringify())
      // Turn 2 answers with check 2 and asks to finish.
      let p2 = plan_for(tx, "m").unwrap()
      let t2 : Turn = { plan: p2, number: 2, job, }
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(2,'m',?,'1',1,'act',0,0,'external')",
        [Int(p2.brief.revision)],
      )
      let r2 = t2.apply(tx, {
        report: {
          "fact": "check 2 passes",
          "next": "done",
          "status": "ready",
          "check": 2,
          "validation": "test",
          "reference": "log",
          "finish": true,
        },
        usage: Json::null(),
      })
      assert_false(r2 is { "runner": "rejected", .. }, msg=r2.stringify())
      // Each check is kept once, by its turn, and the round finished.
      let turns = tx.query(
        "SELECT turn,json_extract(request,'$.verb'),json_extract(request,'$.check') FROM history WHERE turn IS NOT NULL ORDER BY seq",
        [],
      )
      assert_eq(turns.map(r => "\{r.int(0)} \{r.text(1)}"), [
        "1 report", "2 report", "2 finish",
      ])
      assert_eq(turns.map(r => if r.is_null(2) { 0 } else { r.int(2) }), [
        1, 2, 0,
      ])
      // A turn takes the next free key after the owner's, and its own
      // base key when the owner left it free.
      let keys = tx.query(
        "SELECT key FROM history WHERE turn IS NOT NULL ORDER BY seq",
        [],
      )
      assert_eq(keys.map(r => r.text(0)), [
        "runner-1.2", "runner-2.2", "runner-2.2-finish",
      ])
      let b = latest(tx, "m", now(tx)).unwrap()
      assert_eq(b.rounds, 1, msg=b.show().stringify())
      // The owner's rows are as written, still the owner's.
      let after = tx.query(
        "SELECT key,request,brief IS NULL,turn IS NULL FROM history WHERE turn IS NULL AND key LIKE 'runner-%' ORDER BY seq",
        [],
      )
      assert_eq(
        after.map(r => "\{r.text(0)} \{r.text(1)} \{r.int(2)} \{r.int(3)}"),
        owners.map(r => "\{r.text(0)} \{r.text(1)} \{r.int(2)} \{r.int(3)}"),
      )
      // Their retries still answer unchanged, another request under one
      // still conflicts.
      guard owner_report(tx, "runner-2", 1, "old") is Handoff(body~) else {
        fail("the owner's retry was refused")
      }
      assert_true(
        @json.parse(body) is { "changed": false, "stale": true, .. },
        msg=body,
      )
      guard owner_report(tx, "runner-1", 1, "other") is Refused(error~, ..) else {
        fail("another request under the owner's key was kept")
      }
      assert_eq(error, "key already used")
    })
    |> ignore
  })
}

///|
/// A store's history and turns as a release before `history.turn` left
/// them: each turn (number, mandate, started and ended clock ms, outcome,
/// answer), each row (mandate, key, seconds, request, applied at the
/// revision its request names). The owner's rows sit
/// under turns' keys before a turn was delivered, after it ended, while it
/// ran, under a rejected one's and another mandate's.
fn upgrade_fixture(tx : @db.Tx) -> Unit raise {
  let report = fn(fact : String, check : Int32?, revision : Int32) -> String {
    let o : Map[String, Json] = {
      "command": "mandate",
      "verb": "report",
      "revision": Json::number(revision.to_double()),
      "fact": Json::string(fact),
      "next": "proceed",
      "status": "ready",
    }
    if check is Some(c) {
      o["check"] = Json::number(c.to_double())
    }
    Json::object(o).stringify()
  }
  let finish = Json::object({
    "command": "mandate",
    "verb": "finish",
    "revision": 2,
  }).stringify()
  let answer = fn(fact : String, check : Int32?, finish : Bool) -> String {
    let o : Map[String, Json] = {
      "fact": Json::string(fact),
      "next": "proceed",
      "status": "ready",
    }
    if check is Some(c) {
      o["check"] = Json::number(c.to_double())
    }
    if finish {
      o["finish"] = Json::boolean(true)
    }
    Json::object(o).stringify()
  }
  for
    a in [
      (
        1,
        "m",
        1000000L,
        Some(1060000L),
        "waiting",
        Some(answer("check 1 passes", Some(1), false)),
      ),
      // Answered, not yet applied, as the upgrade comes.
      (2, "m", 1600000L, None, "answered", None),
      (
        3,
        "m",
        1700000L,
        Some(1760000L),
        "verified",
        Some(answer("check 2 passes", Some(2), true)),
      ),
      (
        4,
        "m",
        1800000L,
        Some(1860000L),
        "rejected",
        Some(answer("manual", None, false)),
      ),
      (
        5,
        "n",
        1000000L,
        Some(1060000L),
        "progress",
        Some(answer("n moves", None, false)),
      ),
      // Delivered, not yet answered.
      (6, "m", 1900000L, None, "delivered", None),
      (
        8,
        "w",
        3000000L,
        Some(3060000L),
        "waiting",
        Some(answer("waits", None, false)),
      ),
    ] {
    tx.execute(
      "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,detail) VALUES(?,?,1,'1',1,'act',0,?,?,?,?)",
      [
        Int(a.0),
        Text(a.1),
        Int64(a.2),
        a.3.map_or(Null, e => Int64(e)),
        Text(a.4),
        a.5.map_or(Null, d => Text(d)),
      ],
    )
  }
  for
    row in [
      ("m", "runner-1", 1030L, report("check 1 passes", Some(1), 1)),
      ("m", "runner-2", 1500L, report("manual", Some(2), 3)),
      ("m", "runner-1-finish", 2000L, report("manual", None, 4)),
      ("m", "runner-3", 1730L, report("check 2 passes", Some(2), 1)),
      ("m", "runner-3-finish", 1730L, finish),
      ("m", "runner-4", 1790L, report("manual", None, 5)),
      ("m", "runner-5", 1030L, report("n moves", None, 1)),
      ("n", "runner-5", 1030L, report("n moves", None, 1)),
      ("m", "runner-6", 1950L, report("manual", None, 6)),
      ("m", "runner-7", 1030L, report("manual", None, 7)),
      ("w", "runner-8-finish", 3010L, report("manual", None, 2)),
      ("m", "fix-3", 1730L, report("check 2 passes", Some(2), 1)),
    ] {
    tx.execute(
      "INSERT INTO history(id,key,at,request,brief) VALUES(?,?,?,?,'{}')",
      [Text(row.0), Text(row.1), Int64(row.2), Text(row.3)],
    )
  }
}

///|
async test "an upgrade names the turn of each row its turn's own application wrote, and none of the owner's under a turn's key, from before history.turn and from 0.1.42" {
  let before = @core.migrations
    .search_by(m => m.contains("ADD COLUMN turn"))
    .unwrap()
  let owners = [
    "m runner-2 0", "m runner-1-finish 0", "m runner-4 0", "m runner-5 0", "m runner-6 0",
    "m runner-7 0", "w runner-8-finish 0", "m fix-3 0",
  ]
  let turns = fn(store : @db.Store) raise {
    store.read(tx => {
      tx
      .query(
        "SELECT id||' '||key||' '||COALESCE(turn,0) FROM history ORDER BY turn IS NULL,seq",
        [],
      )
      .map(r => r.text(0))
    })
  }
  @scratch.with_dir("pass-keys-upgrade", async fn(root) {
    let old = image(before, b"", upgrade_fixture)
    // Directly from before history.turn.
    let db = "\{root}/direct.db"
    @fs.write_binary(db, old)
    let store = @db.open(db, migrations=@core.migrations, tables~)
    assert_eq(
      turns(store),
      [
        "m runner-1 1", "m runner-3 3", "m runner-3-finish 3", "n runner-5 5", ..owners,
      ],
    )
    store.close()
    // Through 0.1.42, which applied turn 2's answer under `runner-2.2` and
    // kept a turn of its own beside the rows it misnamed.
    let db = "\{root}/released.db"
    @fs.write_binary(db, old)
    let released = @db.open(
      db,
      migrations=@core.migrations[:before + 1].to_owned(),
    )
    released.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE attempts SET ended=1660000,outcome='waiting',detail='{\"fact\":\"waits\",\"next\":\"ask\",\"status\":\"waiting\"}' WHERE turn=2",
        [],
      )
      tx.execute(
        "INSERT INTO history(id,key,at,request,brief,turn) VALUES('m','runner-2.2',1630,'{\"command\":\"mandate\",\"verb\":\"report\",\"revision\":1,\"fact\":\"waits\",\"next\":\"ask\",\"status\":\"waiting\"}','{}',2)",
        [],
      )
      // A correction question chosen, not delivered, on w, whose turns are
      // all ended, and on m, whose turn 6 runs; another question on n.
      for
        e in [
          ("w", "runner:friction:corrected", "owner"),
          ("m", "runner:friction:corrected", "owner"),
          ("n", "runner:research:measured-time", "owner"),
        ] {
        tx.execute(
          "INSERT INTO enrollment(id,budget,seconds,revision,due,phase,changed,explore,why,wake_kind,chosen,looked,awaits) VALUES(?,NULL,NULL,1,5000000,'explore',0,2,'chosen','chosen',?,4000000,?)",
          [
            Text(e.0),
            Text(
              Json::object({
                "source": "runner",
                "key": Json::string(e.1),
                "eligible_ms": "5000000",
              }).stringify(),
            ),
            Text(e.2),
          ],
        )
      }
    })
    |> ignore
    released.close()
    let store = @db.open(db, migrations=@core.migrations, tables~)
    defer store.close()
    assert_eq(
      turns(store),
      [
        "m runner-1 1", "m runner-3 3", "m runner-3-finish 3", "n runner-5 5", "m runner-2.2 2",
        ..owners,
      ],
    )
    // The correction question is withdrawn where no turn runs, to be chosen
    // again only if it holds; the rest are as chosen.
    let chosen = store.read(tx => {
      tx
      .query(
        "SELECT id||' '||COALESCE(due,0)||' '||COALESCE(wake_kind,'-')||' '||COALESCE(looked,0)||' '||why FROM enrollment ORDER BY id",
        [],
      )
      .map(r => r.text(0))
    })
    assert_eq(chosen, [
      "m 5000000 chosen 4000000 chosen", "n 5000000 chosen 4000000 chosen", "w 0 - 0 the agent awaits owner",
    ])
  })
}

///|
/// A report request of mandate `m` at `revision`, as history keeps it.
fn same_second_report(
  revision : Int32,
  fact : String,
  check : Int32?,
  reference : String,
) -> String {
  let o : Map[String, Json] = {
    "command": "mandate",
    "verb": "report",
    "id": "m",
    "revision": Json::number(revision.to_double()),
    "key": "k",
    "fact": Json::string(fact),
    "next": "proceed",
    "status": "waiting",
    "reference": Json::string(reference),
  }
  if check is Some(c) {
    o["check"] = Json::number(c.to_double())
  }
  Json::object(o).stringify()
}

///|
async test "an upgrade keeps a turn's only its own applied report, the owner's of the same second, fact, check and reference the owner's, through 0.1.42, a store 0.1.43 opened and directly" {
  let before = @core.migrations
    .search_by(m => m.contains("ADD COLUMN turn"))
    .unwrap()
  // What 0.1.43 opened a store with: every step up to its last.
  let released = @core.migrations
    .search_by(m => m.contains("ADD COLUMN covered"))
    .unwrap() +
    1
  let turns = fn(store : @db.Store) raise {
    store.read(tx => {
      tx
      .query(
        "SELECT key||' '||COALESCE(turn,'owner') FROM history WHERE key GLOB 'runner-2*' ORDER BY seq",
        [],
      )
      .map(r => r.text(0))
    })
  }
  // The answer turn 2 applied at revision 5, 1000.8 s, its reference
  // `result-2`; the owner's attestation of the same check at revision 3:
  // (name, its second, fact, check, reference).
  let fact = "Stage 2 is complete"
  let answer = Json::object({
    "fact": Json::string(fact),
    "next": "proceed",
    "status": "waiting",
    "check": 2,
    "reference": "result-2",
  }).stringify()
  let empty = image(before, b"", _ => ())
  for
    owner in [
      ("same second, differing reference", 1000L, fact, Some(2), "owner test 2"),
      ("same second, equal reference", 1000L, fact, Some(2), "result-2"),
      ("changed fact", 1000L, "Stage 2 is done", Some(2), "result-2"),
      ("different second", 999L, fact, Some(2), "result-2"),
      ("different check", 1000L, fact, Some(1), "result-2"),
    ] {
    let (name, second, owner_fact, check, reference) = owner
    // Made by 0.1.41: turn 1 attested check 1 at revision 1, the owner
    // withdrew it (2), attested check 2 under `runner-2` (3) at 1000.2 s
    // and withdrew it (4); turn 2, planned at 5, started at 1000.4 s.
    let fixture = fn(tx : @db.Tx) raise {
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,detail) VALUES(1,'m',1,'1',1,'act',0,900000,960000,'waiting',?),(2,'m',5,'1',1,'act',0,1000400,NULL,'answered',NULL)",
        [Text(same_second_report(0, "check 1 passes", Some(1), "check-1.log"))],
      )
      for
        row in [
          (
            "runner-1",
            930L,
            same_second_report(1, "check 1 passes", Some(1), "check-1.log"),
          ),
          ("fix-1", 990L, same_second_report(2, "check 1 withdrawn", None, "")),
          (
            "runner-2",
            second,
            same_second_report(3, owner_fact, check, reference),
          ),
          ("own-2", 1000L, same_second_report(4, "check 2 withdrawn", None, "")),
        ] {
        tx.execute(
          "INSERT INTO history(id,key,at,request,brief) VALUES('m',?,?,?,'{}')",
          [Text(row.0), Int64(row.1), Text(row.2)],
        )
      }
    }
    // Turn 2's application by 0.1.42 or later, under `runner-2.2`, its
    // turn named; with a correction question chosen, not delivered.
    let applied = fn(tx : @db.Tx) raise {
      tx.execute(
        "UPDATE attempts SET ended=1000800,outcome='waiting',detail=? WHERE turn=2",
        [Text(answer)],
      )
      tx.execute(
        "INSERT INTO history(id,key,at,request,brief,turn) VALUES('m','runner-2.2',1000,?,'{}',2)",
        [Text(same_second_report(5, fact, Some(2), "result-2"))],
      )
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,due,phase,changed,explore,why,wake_kind,chosen,looked,awaits) VALUES('m',NULL,NULL,6,5000000,'explore',0,2,'chosen','chosen','{\"source\":\"runner\",\"key\":\"runner:friction:corrected\"}',4000000,'owner')",
        [],
      )
    }
    let tie = name.has_prefix("same second")
    let old = image(before, empty, fixture)
    @scratch.with_dir("pass-same-second", async fn(root) {
      // Applied by 0.1.42, then opened by 0.1.43 (which kept both turn
      // 2's when they tie), then by this build; and applied by 0.1.43.
      for at in [before + 1, released] {
        let db = "\{root}/at-\{at}.db"
        @fs.write_binary(db, old)
        let middle = @db.open(db, migrations=@core.migrations[:at].to_owned())
        middle.write(dry_run=false, applied) |> ignore
        middle.close()
        let installed = @db.open(
          db,
          migrations=@core.migrations[:released].to_owned(),
        )
        assert_eq(turns(installed), [
          if tie && at == before + 1 {
            "runner-2 2"
          } else {
            "runner-2 owner"
          },
          "runner-2.2 2",
        ])
        installed.close()
        let store = @db.open(db, migrations=@core.migrations, tables~)
        assert_eq(turns(store), ["runner-2 owner", "runner-2.2 2"], msg=name)
        let why = store.read(tx => {
          tx
          .query("SELECT COALESCE(wake_kind,'-')||' '||why FROM enrollment", [])
          .map(r => r.text(0))
        })
        assert_eq(why, ["- the agent awaits owner"], msg=name)
        // Opened again, nothing moves.
        store.close()
        let store = @db.open(db, migrations=@core.migrations, tables~)
        assert_eq(turns(store), ["runner-2 owner", "runner-2.2 2"], msg=name)
        store.close()
      }
      // Directly from 0.1.41, which applied turn 2 under `runner-2` beside
      // the owner's under `runner-2-finish`.
      let db = "\{root}/direct.db"
      let direct = image(before, old, tx => {
        tx.execute(
          "UPDATE history SET key='runner-2-finish' WHERE key='runner-2'",
          [],
        )
        tx.execute(
          "UPDATE attempts SET ended=1000800,outcome='waiting',detail=? WHERE turn=2",
          [Text(answer)],
        )
        tx.execute(
          "INSERT INTO history(id,key,at,request,brief) VALUES('m','runner-2',1000,?,'{}')",
          [Text(same_second_report(5, fact, Some(2), "result-2"))],
        )
      })
      @fs.write_binary(db, direct)
      let store = @db.open(db, migrations=@core.migrations, tables~)
      defer store.close()
      assert_eq(turns(store), ["runner-2-finish owner", "runner-2 2"], msg=name)
    })
  }
}
