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
async test "two reports the owner wrote right after accepted turns ask one question; one mistake, a steer, a report after a refusal or after the owner's own ask none" {
  with_store("friction-corrected", tx => {
    hand_wrote(tx, "m", "open", "create", 0L)
    hand_wrote(tx, "m", "runner-1", "report", 10L)
    hand_wrote(tx, "m", "fix-1", "report", 20L)
    // One isolated mistake, then the owner's own follow-up and a stale retry.
    hand_wrote(tx, "m", "fix-1b", "report", 30L)
    hand_wrote(tx, "m", "fix-1c", "report", 31L, stale=true)
    assert_eq(frictions(tx).length(), 0)
    // A direction change is no correction.
    hand_wrote(tx, "m", "runner-2", "report", 40L)
    hand_wrote(tx, "m", "turn", "pause", 50L)
    assert_eq(frictions(tx).length(), 0)
    // Refused, then reported by hand: the refusal's question covers it.
    turn_ended(tx, "m", 1, "progress", 0L, 10000L)
    turn_ended(tx, "m", 2, "progress", 0L, 40000L)
    hand_wrote(tx, "m", "runner-3", "report", 60L)
    turn_ended(tx, "m", 3, "progress", 0L, 60000L)
    turn_ended(tx, "m", 4, "rejected", 0L, 65000L)
    hand_wrote(tx, "m", "fix-4", "report", 70L)
    let keys = grounded_questions(tx, waiting_brief("m")).map(c => c.problem)
    assert_true(keys.contains("runner:refused"), msg=keys.join(","))
    assert_eq(frictions(tx).length(), 0)
    hand_wrote(tx, "m", "runner-5", "report", 80L)
    hand_wrote(tx, "m", "fix-5", "report", 90L)
    let c = frictions(tx)["runner:friction:corrected"]
    assert_true(
      c.question.contains("2 times") &&
      c.question.contains("turns 1 and 5") &&
      c.question.contains("`mandate report`") &&
      c.question.contains("before and after"),
      msg=c.question,
    )
    assert_eq(c.evidence, "2^2 corrected")
    // A new direction starts the count again.
    hand_wrote(tx, "m", "new", "steer", 100L)
    hand_wrote(tx, "m", "runner-6", "report", 110L)
    hand_wrote(tx, "m", "fix-6", "report", 120L)
    assert_eq(frictions(tx).length(), 0)
  })
}
