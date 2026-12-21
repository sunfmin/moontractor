///|
/// One row of mandate `id`'s history at `at` s: `verb` written under
/// `key`, kept (a brief) unless `stale`.
fn hand_wrote(
  tx : @db.Tx,
  id : String,
  key : String,
  verb : String,
  at : Int64,
  stale~ : Bool = false,
) -> Unit raise {
  tx.execute("INSERT INTO history(id,key,at,request,brief) VALUES(?,?,?,?,?)", [
    Text(id),
    Text(key),
    Int64(at),
    Text(Json::object({ "verb": Json::string(verb) }).stringify()),
    if stale {
      Null
    } else {
      Text("{\"revision\":1}")
    },
  ])
}

///|
/// Turn `turn` of mandate `id`, started at `started` ms and ended as
/// `outcome` at `ended` ms.
fn turn_ended(
  tx : @db.Tx,
  id : String,
  turn : Int32,
  outcome : String,
  started : Int64,
  ended : Int64,
) -> Unit raise {
  tx.execute(
    "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome) VALUES(?,?,1,'j',1,'explore',0,?,?,?)",
    [Int(turn), Text(id), Int64(started), Int64(ended), Text(outcome)],
  )
}

///|
/// The friction questions mandate `m`'s evidence grounds, by key.
fn frictions(tx : @db.Tx) -> Map[String, Candidate] raise {
  let out = Map([])
  for c in grounded_questions(tx, waiting_brief("m")) {
    if c.problem.has_prefix("runner:friction:") {
      out[c.problem] = c
    }
  }
  out
}

///|
async test "two turns the owner gave up by hand ask one question with the step, its count, the time lost and the comparison; one, automatic recovery and other mandates ask none" {
  with_store("friction-recovered", tx => {
    turn_ended(tx, "m", 3, "resolved", 0L, 600000L)
    assert_eq(frictions(tx).length(), 0)
    // Recovered on its own: interrupted, superseded, undelivered, refused.
    for i, outcome in ["interrupted", "superseded", "undelivered", "rejected"] {
      turn_ended(tx, "m", 10 + i, outcome, 0L, 60000L)
    }
    turn_ended(tx, "other", 20, "resolved", 0L, 60000L)
    assert_eq(frictions(tx).length(), 0)
    turn_ended(tx, "m", 5, "resolved", 0L, 1200000L)
    let got = frictions(tx)
    assert_eq(got.keys().collect(), ["runner:friction:recovered"])
    let c = got["runner:friction:recovered"]
    assert_true(
      c.question.contains("2 times") &&
      c.question.contains("turns 3 and 5") &&
      c.question.contains("`runner resolve`") &&
      c.question.contains("median 10 min") &&
      c.question.contains("4 in all") &&
      c.question.contains("before and after"),
      msg=c.question,
    )
    assert_eq(c.evidence, "2^2 recovered")
    // A third is no new evidence; a fourth doubles it.
    turn_ended(tx, "m", 6, "resolved", 0L, 60000L)
    assert_eq(
      frictions(tx)["runner:friction:recovered"].evidence,
      "2^2 recovered",
    )
    turn_ended(tx, "m", 7, "resolved", 0L, 60000L)
    assert_eq(
      frictions(tx)["runner:friction:recovered"].evidence,
      "2^3 recovered",
    )
  })
}

///|
/// Mandate `id`'s kept report at `at` s under `key`: attesting `check`
/// unless `failed`, or withdrawing `withdraw`.
fn hand_reported(
  tx : @db.Tx,
  id : String,
  key : String,
  at : Int64,
  check~ : Int32 = 0,
  failed~ : String = "",
  withdraw~ : Int32 = 0,
  turn? : Int32,
) -> Unit raise {
  let request : Map[String, Json] = {
    "verb": "report",
    "failed": Json::string(failed),
  }
  if check > 0 {
    request["check"] = Json::number(check.to_double())
    request["validation"] = "test"
  }
  if withdraw > 0 {
    request["withdraw"] = Json::number(withdraw.to_double())
  }
  tx.execute(
    "INSERT INTO history(id,key,at,request,brief,turn) VALUES(?,?,?,?,?,?)",
    [
      Text(id),
      Text(key),
      Int64(at),
      Text(Json::object(request).stringify()),
      Text("{\"revision\":1}"),
      turn.map_or(Null, n => Int(n)),
    ],
  )
}

///|
async test "two checks the agent attested and the owner withdrew ask one question naming those turns; milestones, adjacent reports, the owner's own checks, a refusal and a steer ask none" {
  with_store("friction-corrected", tx => {
    hand_wrote(tx, "m", "open", "create", 0L)
    // Adjacent reports by hand, new checks among them, correct nothing.
    hand_reported(tx, "m", "runner-1", 10L, check=1, turn=1)
    hand_reported(tx, "m", "fix-1", 20L, check=2)
    hand_reported(tx, "m", "runner-2", 30L, turn=2)
    hand_reported(tx, "m", "fix-2", 40L)
    hand_wrote(tx, "m", "fix-2b", "report", 41L, stale=true)
    assert_eq(frictions(tx).length(), 0)
    // One withdrawal of the agent's check is a mistake.
    hand_reported(tx, "m", "undo-1", 50L, withdraw=1, failed="stale build")
    assert_eq(frictions(tx).length(), 0)
    // The owner's own check withdrawn, and one the agent withdrew itself
    // first, are none of the agent's.
    hand_reported(tx, "m", "own-3", 60L, check=3)
    hand_reported(tx, "m", "undo-3", 70L, withdraw=3, failed="my log")
    // A check the owner reported under a key that reads as a turn's is
    // the owner's: a key says nothing of who wrote it.
    hand_reported(tx, "m", "runner-10", 75L, check=3)
    hand_reported(tx, "m", "undo-10", 76L, withdraw=3, failed="mine")
    hand_reported(tx, "m", "runner-3", 80L, check=1, turn=3)
    hand_reported(tx, "m", "runner-4", 90L, check=1, failed="it broke", turn=4)
    hand_reported(tx, "m", "undo-4", 100L, withdraw=1, failed="broke")
    // A refusal keeps its own question.
    turn_ended(tx, "m", 5, "rejected", 0L, 105000L)
    let keys = grounded_questions(tx, waiting_brief("m")).map(c => c.problem)
    assert_true(keys.contains("runner:refused"), msg=keys.join(","))
    assert_eq(frictions(tx).length(), 0)
    // A second agent's check withdrawn, turns apart: one question.
    hand_reported(tx, "m", "runner-6", 110L, check=2, turn=6)
    hand_reported(tx, "m", "runner-7", 120L, turn=7)
    hand_reported(tx, "m", "undo-6", 130L, withdraw=2, failed="flaky")
    hand_reported(tx, "m", "undo-6b", 140L, withdraw=2, failed="flaky again")
    let c = frictions(tx)["runner:friction:corrected"]
    assert_true(
      c.question.contains("2 times") &&
      c.question.contains("turns 1 and 6") &&
      c.question.contains("`mandate report --withdraw`") &&
      c.question.contains("before and after"),
      msg=c.question,
    )
    assert_eq(c.evidence, "2^2 corrected")
    // A new direction starts the count again; a finished round's checks
    // are no longer there to withdraw.
    hand_wrote(tx, "m", "new", "steer", 150L)
    hand_reported(tx, "m", "runner-8", 160L, check=1, turn=8)
    hand_reported(tx, "m", "undo-8", 170L, withdraw=1, failed="wrong host")
    hand_reported(tx, "m", "runner-9", 180L, check=2, turn=9)
    hand_wrote(tx, "m", "round", "finish", 190L)
    hand_reported(tx, "m", "undo-9", 200L, withdraw=2, failed="late")
    assert_eq(frictions(tx).length(), 0)
  })
}
