///|
/// Turn `turn` of mandate `id`, handed to its conversation for `wake` 5 ms
/// after it was due, and ended as `outcome` on report `said`; `asks` are the
/// questions it carried together.
fn handed_over(
  tx : @db.Tx,
  id : String,
  turn : Int32,
  wake : String,
  outcome : String,
  said : Json,
  asks~ : Array[String] = [],
  late~ : Int64 = 5L,
  revision~ : Int32 = turn,
) -> Unit raise {
  let due = turn.to_int64() * 1000000L
  tx.execute(
    "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,origin,wake,detail,context) VALUES(?,?,?,'j',1,'act',?,?,?,?,1,?,?,?)",
    [
      Int(turn),
      Text(id),
      Int(revision),
      Int64(due),
      Int64(due + late),
      if outcome is ("uncertain" | "delivered") {
        Null
      } else {
        Int64(due + late + 1000L)
      },
      Text(outcome),
      Text(wake),
      Text(said.stringify()),
      Text(
        Json::object({
          "together": {
            "questions": Json::array(
              asks.map(q => Json::object({ "question": Json::string(q) })),
            ),
          },
        }).stringify(),
      ),
    ],
  )
}

///|
/// Mandate `id`'s report under `key`, with `fields`, kept as turn `turn`'s
/// or, with none, as written by hand.
fn report_row(
  tx : @db.Tx,
  id : String,
  key : String,
  fields : Map[String, Json],
  turn? : Int32,
) -> Unit raise {
  let request = fields.copy()
  request["verb"] = "report"
  tx.execute(
    "INSERT INTO history(id,key,at,request,brief,turn) VALUES(?,?,1,?,?,?)",
    [
      Text(id),
      Text(key),
      Text(Json::object(request).stringify()),
      Text(ToJson::to_json(waiting_brief(id)).stringify()),
      turn.map_or(Null, n => Int(n)),
    ],
  )
}

///|
/// What `runner compare` answers of mandate `id`'s outcomes.
fn outcomes_of(tx : @db.Tx, id : String) -> Json raise {
  guard compare(tx, id) is Handoff(body~) &&
    @json.parse(body) is { "outcomes": out, .. } else {
    fail("no outcomes")
  }
  out
}

///|
/// Part `name` of `section`: its count, -1 when unknown, and of how many.
fn counted(out : Json, section : String, name : String) -> (Int32, Int32) raise {
  guard out is Object(sections) &&
    sections.get(section) is Some(Object(parts)) &&
    parts.get(name) is Some({ "of": Number(of, ..), "count": count, .. }) else {
    fail("no \{section}.\{name}: " + out.stringify())
  }
  (if count is Number(n, ..) { n.to_int() } else { -1 }, of.to_int())
}

///|
/// The report that verified `problem` resolved by run `run`.
fn resolved_by(problem : String, run : String, fact : String) -> Json {
  {
    "problem": Json::string(problem),
    "resolved": true,
    "reference": Json::string(run),
    "fact": Json::string(fact),
  }
}

///|
let tool_came : String = came_why("installed:tool>=1.1.0", "tool 1.1.0")

///|
/// Mandate `app`'s fixed workload, nine handoffs: see each turn.
fn app_workload(tx : @db.Tx) -> Unit raise {
  // 1: names a problem and attests check 1, which the owner withdraws.
  handed_over(tx, "app", 1, ready_work_why, "progress", {
    "problem": "slow status",
    "fact": "a status read takes 3.1 s",
  })
  report_row(
    tx,
    "app",
    "runner-1",
    { "check": 1, "validation": "test", "reference": "runs/1" },
    turn=1,
  )
  report_row(tx, "app", "undo", { "withdraw": 1, "failed": "not on client B" })
  // 2: one message for three related leads; one of two problems verified,
  // on a build not seen installed.
  let asks = [
    "whether history is read whole", "does the parser run per plan", "is the socket reopened",
  ]
  handed_over(
    tx,
    "app",
    2,
    lead_why(asks[0]),
    "waiting",
    resolved_by("status parse", "runs/2", "one parse a call, was 312"),
    asks~,
  )
  for i, q in asks {
    tx.execute(
      "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,told,turn,found) VALUES('app','agent',?,'','slow status','','',1,0,?,1,1,2,?)",
      [
        Text(q),
        Text(if i < 2 { "answered" } else { "shown" }),
        Int(if i < 2 { 1 } else { 0 }),
      ],
    )
  }
  // 3: the awaited build installed; both verified on it, 2 minutes late.
  handed_over(
    tx,
    "app",
    3,
    tool_came,
    "waiting",
    {
      "reference": "runs/3",
      "fact": "installed 1.1.0: status 0.4 s",
      "problem": "slow status",
      "resolved": true,
      "resolved_problems": [
        {
          "problem": "status parse",
          "fact": "installed 1.1.0: 1 parse in a trace",
        },
      ],
    },
    late=120000L,
  )
  // 4: research declined a direction.
  handed_over(
    tx,
    "app",
    4,
    chosen_why("how do others warm a cache"),
    "unchanged",
    { "fact": "nothing transfers" },
  )
  tx.execute(
    "INSERT INTO research(id,thread,question,terms,decision,reason,evidence,record,turn,at) VALUES('app','cold cache','q','q','rejected','r','','{}',4,1)",
    [],
  )
  // 5: opened a ticket, closed since, its fix never tried.
  handed_over(tx, "app", 5, ready_work_why, "waiting", {
    "problem": "noisy alerts",
    "fact": "3 of 6 messages are routine",
  })
  tx.execute(
    "INSERT INTO actions(key,id,turn,checkout,kind,issue,marker,status,prepared,ended) VALUES('k','app',5,'fixes','open',9,'m','done',1,2)",
    [],
  )
  // 6: the run of turn 3 told again as another problem.
  handed_over(
    tx,
    "app",
    6,
    ready_work_why,
    "progress",
    resolved_by("startup lag", "runs/3", "the new version answers at once"),
  )
  // 7: a build's arrival nobody answered, given up by hand.
  handed_over(tx, "app", 7, tool_came, "resolved", {})
  // 8: a lead maybe typed.
  handed_over(tx, "app", 8, lead_why("are sockets kept"), "uncertain", {})
  tx.execute(
    "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,told,turn) VALUES('app','agent','are sockets kept','','socket churn','','',1,0,'tried',1,1,8)",
    [],
  )
  // 9: out now.
  handed_over(tx, "app", 9, ready_work_why, "delivered", {})
}

///|
async test "a fixed workload's every outcome and denominator is as counted by hand, each part of handoffs and of directions adding up, and another project's are its own" {
  with_store("outcomes", tx => {
    app_workload(tx)
    let out = outcomes_of(tx, "app")
    let reliability = (name : String) => counted(out, "reliability", name)
    assert_eq(reliability("missed"), (1, 9))
    assert_eq(reliability("answered"), (6, 9))
    assert_eq(reliability("pending"), (1, 9))
    assert_eq(reliability("unknown"), (1, 9))
    assert_eq(reliability("withdrawn"), (0, 9))
    assert_eq(reliability("wrong"), (1, 1))
    assert_eq(reliability("duplicate"), (0, 9))
    // Six of nine explored nothing; the third was late.
    assert_eq(reliability("delayed"), (1, 6))
    assert_eq(reliability("undelivered"), (0, 9))
    assert_eq(reliability("report_refused"), (0, 6))
    assert_true(
      out
      is {
        "reliability": {
          "missed": {
            "turns": [{ "turn": 7, "woken_by": "installation", .. }],
            ..
          },
          "delayed": { "turns": [3], "worst_ms": 120000, .. },
          ..
        },
        "human_time": { "interruptions": 9, "asked_by_the_owner": Null, .. },
        "activity": { "issues_opened": 1, "comments": 0, .. },
        ..
      },
      msg=out.stringify(),
    )
    // The owner undid turn 1's check and gave up turn 7.
    assert_eq(counted(out, "human_time", "extra_actions"), (2, 9))
    assert_eq(counted(out, "human_time", "repeat_questions"), (0, 5))
    assert_eq(counted(out, "human_time", "moved_nothing"), (1, 6))
    let verified = (name : String) => counted(out, "verified", name)
    assert_eq(verified("installed_and_verified"), (2, 6))
    assert_eq(verified("verified_not_seen_installed"), (0, 6))
    assert_eq(verified("pending"), (1, 6))
    assert_eq(verified("declined"), (1, 6))
    assert_eq(verified("repeated"), (1, 6))
    assert_eq(verified("unknown"), (1, 6))
    // One message carried three of the four leads told.
    assert_eq(counted(out, "exploration", "turns"), (3, 9))
    assert_eq(counted(out, "exploration", "questions_answered"), (2, 4))
    assert_eq(counted(out, "exploration", "questions_that_found"), (2, 4))
    // Nothing of what was said is quoted.
    for text in ["slow status", "cold cache", "runs/3", "parser"] {
      assert_false(out.stringify().contains(text), msg=text)
    }
    // Another project, with one handoff, and one never handed anything.
    handed_over(tx, "lib", 20, ready_work_why, "progress", { "fact": "read" })
    let lib = outcomes_of(tx, "lib")
    assert_eq(counted(lib, "reliability", "missed"), (0, 1))
    assert_eq(counted(lib, "verified", "installed_and_verified"), (-1, 0))
    let none = outcomes_of(tx, "none")
    for name in ["missed", "wrong", "delayed", "unknown"] {
      assert_eq(counted(none, "reliability", name), (-1, 0), msg=name)
    }
    assert_eq(counted(none, "exploration", "questions_answered"), (-1, 0))
    assert_true(
      none
      is {
        "performance": {
          "claim": "unknown",
          "comparable": { "count": Null, .. },
          ..
        },
        ..
      },
      msg=none.stringify(),
    )
  })
}

///|
async test "a verification counts once however it is told again: a replay, a renamed problem or a reworded fact adds none, a later run on the installed build completes it, and a problem open again is pending" {
  with_store("outcomes-replay", tx => {
    let standing = () => {
      let out = outcomes_of(tx, "m")
      standings
      .filter(s => counted(out, "verified", s.1).0 > 0)
      .map(s => (s.1, counted(out, "verified", s.1)))
    }
    let fact = "status answers in 0.4 s on the long store"
    handed_over(
      tx,
      "m",
      1,
      ready_work_why,
      "progress",
      resolved_by("slow status", "", fact),
    )
    assert_eq(standing(), [("verified_not_seen_installed", (1, 1))])
    // The same, its name in another case; then the same fact reworded, as
    // another problem, on the installed build's own turn.
    handed_over(
      tx,
      "m",
      2,
      ready_work_why,
      "unchanged",
      resolved_by("Slow Status", "", fact),
    )
    handed_over(
      tx,
      "m",
      3,
      tool_came,
      "progress",
      resolved_by("slow status", "", fact),
    )
    assert_eq(standing(), [("verified_not_seen_installed", (1, 1))])
    handed_over(
      tx,
      "m",
      4,
      ready_work_why,
      "progress",
      resolved_by(
        "long reads", "", "on the long store the status answers in 0.4 s",
      ),
    )
    assert_eq(standing(), [
      ("verified_not_seen_installed", (1, 2)),
      ("repeated", (1, 2)),
    ])
    // A refused report, corrected: the correction stands on the wake of the
    // report it corrects, with a run of its own.
    handed_over(
      tx,
      "m",
      5,
      tool_came,
      "rejected",
      resolved_by("long reads", "runs/5", "x"),
    )
    handed_over(
      tx,
      "m",
      6,
      correction_why,
      "progress",
      resolved_by("slow status", "runs/5", "installed: 0.3 s over 40 reads"),
    )
    assert_eq(standing(), [
      ("installed_and_verified", (1, 2)),
      ("repeated", (1, 2)),
    ])
    handed_over(tx, "m", 7, ready_work_why, "progress", {
      "problem": "slow status",
      "failed": "3 s again on client B",
    })
    assert_eq(standing(), [("pending", (1, 2)), ("repeated", (1, 2))])
  })
}

///|
async test "the same wake typed twice is a duplicate, a question asked again is repeated however worded, and tries that failed count into the delay" {
  with_store("outcomes-twice", tx => {
    let ask = "whether history is read whole"
    handed_over(tx, "m", 1, tool_came, "resolved", {})
    handed_over(tx, "m", 2, tool_came, "waiting", {}, revision=1)
    handed_over(tx, "m", 3, lead_why(ask), "waiting", {})
    handed_over(tx, "m", 4, lead_why("Is the history read whole?"), "waiting", {})
    // Refused at 5,000,000 ms; the next, a minute later, is the same update.
    handed_over(tx, "m", 5, ready_work_why, "undelivered", {})
    handed_over(tx, "m", 6, ready_work_why, "waiting", {})
    tx.execute("UPDATE attempts SET due=5061005,started=5061010 WHERE turn=6", [])
    let out = outcomes_of(tx, "m")
    assert_eq(counted(out, "reliability", "duplicate"), (1, 5))
    assert_eq(counted(out, "reliability", "undelivered"), (1, 6))
    assert_eq(counted(out, "reliability", "delayed"), (1, 3))
    assert_true(
      out is { "reliability": { "delayed": { "worst_ms": 61010, .. }, .. }, .. },
      msg=out.stringify(),
    )
    assert_eq(counted(out, "human_time", "repeat_questions"), (1, 2))
  })
}

///|
async test "a speedup is claimed only for five pairs of measured work of equal quality, and a missed handoff stays first beside it" {
  // What each of five pairs adds, and the last instead, against the claim.
  let work : Map[String, Json] = {
    "before": "3",
    "after": "1",
    "reference": "bench",
    "quality": "equal",
    "timing": "work",
  }
  for
    (change, claim) in [
      (({} : Map[String, Json]), "improvement"),
      (Map([("quality", Json::string("lower"))]), "unknown"),
      (Map([("reference", Json::string(""))]), "unknown"),
      (Map([("timing", Json::string("planned"))]), "unknown"),
      (Map([("failed", Json::string("crashed"))]), "unknown"),
    ] {
    with_store("outcomes-pairs", tx => {
      handed_over(tx, "m", 1, tool_came, "resolved", {})
      for i in 1..<5 {
        report_row(tx, "m", "r\{i}", work)
        assert_true(
          outcomes_of(tx, "m")
          is { "performance": { "claim": "unknown", .. }, .. },
        )
      }
      let last = work.copy()
      for k, v in change {
        last[k] = v
      }
      report_row(tx, "m", "r5", last)
      let out = outcomes_of(tx, "m")
      guard out is Object(sections) &&
        sections.get("performance") is Some(performance) else {
        fail(out.stringify())
      }
      assert_eq(sections.keys().collect(), [
        "reliability", "human_time", "verified", "performance", "exploration", "activity",
      ])
      assert_eq(field(performance, "claim"), claim)
      assert_true(
        performance
        is {
          "cpu_seconds": Null,
          "memory_bytes": Null,
          "model_tokens": Null,
          ..
        },
      )
      if claim == "unknown" {
        assert_true(
          performance is { "after_seconds": Null, "why_unknown": String(_), .. },
          msg=performance.stringify(),
        )
      }
      assert_eq(counted(out, "reliability", "missed"), (1, 1))
    })
  }
}

///|
async test "a pair is comparable only when it is both measured work and of equal quality" {
  with_store("outcomes-comparable", tx => {
    for i in 1..<=5 {
      report_row(tx, "m", "r\{i}", {
        "before": "3",
        "after": "1",
        "reference": "bench",
        "quality": if i == 1 {
          "lower"
        } else {
          "equal"
        },
        "timing": if i == 2 {
          "planned"
        } else {
          "work"
        },
      })
    }
    assert_eq(
      counted(outcomes_of(tx, "m"), "performance", "comparable"),
      (3, 5),
    )
  })
}
