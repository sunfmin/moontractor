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
  @scratch.with_dir("pass-wbtest", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    let raw =
      #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c1"],"order":"validate","priority":"normal","mode":"ongoing","status":"ready","next":"step1","evidence":[],"rounds":0}
    let job_id = @jobs.queue(store, Json::object({}))
    @jobs.run(store, Some(job_id), pid=@jobs.pid(), (job, _) => {
      store.write(dry_run=false, tx => {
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
          tx.query("SELECT phase,hold FROM enrollment WHERE id='m'", [])[0].int(
            1,
          ),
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
      })
      |> ignore
      Json::null()
    })
    |> ignore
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
    ),
    "m",
    key,
    manual=true,
  )
}

///|
async test "a turn's answer and finish apply once beside the owner's writes under the keys a turn's would take, which stay the owner's and keep their retries" {
  @scratch.with_dir("pass-keys", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    let raw =
      #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c1","c2"],"order":"validate","priority":"normal","mode":"ongoing","status":"ready","next":"step1","evidence":[],"rounds":0}
    let job_id = @jobs.queue(store, Json::object({}))
    // A job's error ends it failed, not the test: what it raised is kept.
    let raised : Ref[String?] = Ref(Some("the job never ran"))
    @jobs.run(store, Some(job_id), pid=@jobs.pid(), (job, _) => {
      try {
        raised.val = None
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
        Json::null()
      } catch {
        Failed(why) => {
          raised.val = Some(why)
          Json::null()
        }
        _ => {
          raised.val = Some("the store refused")
          Json::null()
        }
      }
    })
    |> ignore
    assert_eq(raised.val, None)
  })
}

///|
async test "a store from before names the turn of each row its turn wrote, and none of the owner's under a turn's key whose turn was rejected" {
  @scratch.with_dir("pass-keys-upgrade", async fn(root) {
    let db = "\{root}/moontractor.db"
    let before = @core.migrations
      .search_by(m => m.contains("ADD COLUMN turn"))
      .unwrap()
    let old = @db.open(db, migrations=@core.migrations[:before].to_owned())
    old.write(dry_run=false, tx => {
      // Turn 3 kept its answer and finish, turn 4 was rejected, turn 5 was
      // another mandate's, turn 8 never ran.
      for
        a in [(3, "m", "progress"), (4, "m", "rejected"), (5, "m", "progress")] {
        tx.execute(
          "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(?,?,1,'1',1,'act',0,0,?)",
          [Int(a.0), Text(a.1), Text(a.2)],
        )
      }
      for
        row in [
          ("m", "runner-3"),
          ("m", "runner-3-finish"),
          ("m", "runner-4"),
          ("n", "runner-5"),
          ("m", "runner-3x"),
          ("m", "fix-3"),
          ("m", "runner-8"),
        ] {
        tx.execute(
          "INSERT INTO history(id,key,at,request,brief) VALUES(?,?,0,'{}',NULL)",
          [Text(row.0), Text(row.1)],
        )
      }
    })
    |> ignore
    old.close()
    let store = @db.open(db, migrations=@core.migrations, tables~)
    defer store.close()
    let turns = store.read(tx => {
      tx
      .query("SELECT key,COALESCE(turn,0),request FROM history ORDER BY seq", [])
      .map(r => "\{r.text(0)} \{r.int(1)} \{r.text(2)}")
    })
    assert_eq(turns, [
      "runner-3 3 {}", "runner-3-finish 3 {}", "runner-4 0 {}", "runner-5 0 {}",
      "runner-3x 0 {}", "fix-3 0 {}", "runner-8 0 {}",
    ])
  })
}
