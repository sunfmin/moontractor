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
