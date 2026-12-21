///|
/// Mandate `id`'s report at `at` s, as `runner answer` keeps it: `fact`,
/// and the measured work `before` and `after` on the case `reference`
/// when given, with what it left `unknowns` and the `quality` it kept.
fn kept_report(
  tx : @db.Tx,
  id : String,
  key : String,
  at : Int64,
  fact : String,
  reference? : String,
  before? : String,
  after? : String,
  unknowns? : String,
  quality? : String,
) -> Unit raise {
  let r : Map[String, Json] = { "verb": "report", "fact": Json::string(fact) }
  if reference is Some(x) {
    r["reference"] = Json::string(x)
  }
  if before is Some(x) {
    r["before"] = Json::string(x)
    r["timing"] = "work"
  }
  if after is Some(x) {
    r["after"] = Json::string(x)
  }
  if unknowns is Some(x) {
    r["unknowns"] = Json::string(x)
  }
  if quality is Some(x) {
    r["quality"] = Json::string(x)
  }
  tx.execute("INSERT INTO history(id,key,at,request,brief) VALUES(?,?,?,?,?)", [
    Text(id),
    Text(key),
    Int64(at),
    Text(Json::object(r).stringify()),
    Text("{\"revision\":1}"),
  ])
}

///|
/// Topic `topic` of mandate `id` seen landed as `sha` at `at` s.
fn seen_landed(
  tx : @db.Tx,
  id : String,
  topic : String,
  sha : String,
  at : Int64,
) -> Unit raise {
  tx.execute("INSERT INTO landings(id,topic,sha,at) VALUES(?,?,?,?)", [
    Text(id),
    Text(topic),
    Text(sha),
    Int64(at * 1000L),
  ])
}

///|
/// Keep `c` told for mandate `id`, on the evidence it rests on.
fn tell(tx : @db.Tx, id : String, c : Candidate) -> Unit raise {
  tx.execute(
    "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen) VALUES(?,'runner',?,'',?,?,'',1,1,'tried',0)",
    [Text(id), Text(c.question), Text(c.problem), Text(c.evidence)],
  )
}

///|
/// Tell every question mandate `id`'s own evidence grounds now: the
/// ordinary candidates exhausted.
fn tell_grounded(tx : @db.Tx, id : String) -> Unit raise {
  for c in grounded_questions(tx, waiting_brief(id)) {
    tell(tx, id, c)
  }
}

///|
/// The reconsiderations mandate `m` would be told next.
fn reconsiderations(tx : @db.Tx) -> Array[Candidate] raise {
  fresh_questions(tx, waiting_brief("m")).filter(c => {
    c.problem == reconsider_key
  })
}

///|
/// A granted mandate `m` whose last optimization ran its healthy case in
/// 1.4 s, down from 2.0, leaving the compatibility path untested.
fn optimized(tx : @db.Tx) -> Unit raise {
  tx.execute("INSERT INTO grants VALUES('m','app',1,NULL,0,NULL,NULL,1)", [])
  kept_report(
    tx,
    "m",
    "runner-1",
    1000L,
    "batched the reads: 2.0 s to 1.4 s on the healthy case",
    reference="bench healthy, 37 turns",
    before="2.0",
    after="1.4",
    unknowns="the fallback path without rex do",
  )
}

///|
async test "a change landed after the last optimization, unnamed since, is reconsidered once ordinary questions are told, with its reason and check" {
  with_store("reconsider-asks", tx => {
    optimized(tx)
    seen_landed(tx, "m", "app#7", "96ed321c7cc8", 2000L)
    // An ordinary question still to tell goes first.
    assert_eq(reconsiderations(tx).length(), 0)
    tell_grounded(tx, "m")
    let got = reconsiderations(tx)
    assert_eq(got.length(), 1)
    let c = got[0]
    assert_true(
      c.question.contains("“bench healthy, 37 turns”") &&
      c.question.contains("2 s to 1.4 s") &&
      c.question.contains("app#7 (96ed321)") &&
      c.question.contains("the fallback path without rex do") &&
      c.question.contains("Rerun the same case") &&
      c.why.contains("app#7"),
      msg=c.question + "\n" + c.why,
    )
    // Told on this evidence, it is never asked again.
    tell(tx, "m", c)
    assert_eq(reconsiderations(tx).length(), 0)
    // A later change is new evidence: renewed once.
    seen_landed(tx, "m", "app#9", "abcdef012345", 5000L)
    let again = reconsiderations(tx)
    assert_eq(again.length(), 1)
    assert_true(
      again[0].renewed && again[0].question.contains("app#9 (abcdef0)"),
      msg=again[0].question,
    )
  })
}

///|
async test "a covered, earlier, irrelevant or unoptimized change, a refused source or a newer measurement asks nothing" {
  // Named by a report since it landed: covered, by its name or its commit.
  for named in ["checked app#7 with the batch", "reran on 96ed321: 1.4 s"] {
    with_store("reconsider-covered", tx => {
      optimized(tx)
      seen_landed(tx, "m", "app#7", "96ed321c7cc8", 2000L)
      kept_report(tx, "m", "runner-2", 3000L, named)
      tell_grounded(tx, "m")
      assert_eq(reconsiderations(tx).length(), 0)
    })
  }
  with_store("reconsider-shapes", tx => {
    optimized(tx)
    tell_grounded(tx, "m")
    // Landed before the optimization: its measurement had it.
    seen_landed(tx, "m", "app#3", "111111111111", 500L)
    // Another checkout, neither granted nor named by the optimization.
    seen_landed(tx, "m", "web#4", "222222222222", 2000L)
    // Another mandate's.
    seen_landed(tx, "other", "app#5", "333333333333", 2000L)
    assert_eq(reconsiderations(tx).length(), 0)
  })
  // A measurement no faster, or with no named case, is no optimization.
  for shape in [("2.0", "2.0", "bench"), ("2.0", "1.4", "")] {
    with_store("reconsider-unoptimized", tx => {
      kept_report(
        tx,
        "m",
        "runner-1",
        1000L,
        "measured",
        reference=shape.2,
        before=shape.0,
        after=shape.1,
      )
      tx.execute("INSERT INTO grants VALUES('m','app',1,NULL,0,NULL,NULL,1)", [])
      seen_landed(tx, "m", "app#7", "96ed321c7cc8", 2000L)
      tell_grounded(tx, "m")
      assert_eq(reconsiderations(tx).length(), 0)
    })
  }
  // A followed source the last pass could not read whole.
  with_store("reconsider-unread", tx => {
    optimized(tx)
    seen_landed(tx, "m", "app#7", "96ed321c7cc8", 2000L)
    tx.execute(
      "INSERT INTO following(id,source,digest,alerts,retry) VALUES('m','app#7',0,0,1)",
      [],
    )
    tell_grounded(tx, "m")
    assert_eq(reconsiderations(tx).length(), 0)
  })
  // A newer measurement since the landing had the change in place.
  with_store("reconsider-remeasured", tx => {
    optimized(tx)
    seen_landed(tx, "m", "app#7", "96ed321c7cc8", 2000L)
    kept_report(
      tx,
      "m",
      "runner-2",
      3000L,
      "again",
      reference="bench healthy, 37 turns",
      before="2.0",
      after="1.3",
    )
    tell_grounded(tx, "m")
    assert_eq(reconsiderations(tx).length(), 0)
  })
}

///|
async test "every distinct commit landed since is named once, newest first, beside the quality the optimization kept" {
  with_store("reconsider-several", tx => {
    tx.execute("INSERT INTO grants VALUES('m','app',1,NULL,0,NULL,NULL,1)", [])
    kept_report(
      tx,
      "m",
      "runner-1",
      1000L,
      "batched the reads",
      reference="bench healthy",
      before="2.0",
      after="1.4",
      quality="equal",
    )
    seen_landed(tx, "m", "app#8", "abcdef012345", 3000L)
    seen_landed(tx, "m", "app#7", "96ed321c7cc8", 2000L)
    // The same commit landed under another topic: named once, by the first.
    seen_landed(tx, "m", "app#6", "96ed321c7cc8", 1500L)
    tell_grounded(tx, "m")
    let got = reconsiderations(tx)
    assert_eq(got.length(), 1)
    assert_true(
      got[0].question.contains("app#8 (abcdef0), app#7 (96ed321) landed") &&
      got[0].question.contains("1.4 s, quality “equal”;") &&
      got[0].evidence == "1000: abcdef0 96ed321",
      msg=got[0].question + "\n" + got[0].evidence,
    )
  })
}

///|
async test "only a report naming the landing itself covers it: its checkout and whole number, a bare whole number, or a commit its hash begins or extends" {
  let full = "96ed321c7cc8f2c97bacc14d4270c0e5f3090ea6"
  for
    case in [
      ("checked app#1 with the batch", 0),
      ("checked #1 with the batch", 0),
      ("reran (app#1), still 1.4 s", 0),
      ("reran app#1: 1.4 s", 0),
      ("reran #1.", 0),
      ("reran on 96ed321: 1.4 s", 0),
      ("reran on 96ed321c7cc8, still 1.4 s", 0),
      ("reran on \{full}.", 0),
      ("reran on 96ED321C7CC8", 0),
      ("checked app#10 with the batch", 1),
      ("checked app#102 with the batch", 1),
      ("checked web#1 with the batch", 1),
      ("checked myapp#1 with the batch", 1),
      ("checked #10 with the batch", 1),
      ("checked web#9 with the batch", 1),
      ("reran on 96ed321feed0f2c97bacc14d4270c0e5f3090ea6", 1),
      ("reran on 96ed321feed0", 1),
      ("reran on 96ed32", 1),
      ("reran on x96ed321c7cc8", 1),
    ] {
    for sha in [full, "96ed321c7cc8"] {
      with_store("reconsider-names", tx => {
        optimized(tx)
        seen_landed(tx, "m", "app#1", sha, 2000L)
        kept_report(tx, "m", "runner-2", 3000L, case.0)
        tell_grounded(tx, "m")
        let got = reconsiderations(tx)
        assert_eq(got.length(), case.1, msg="\{case.0} against \{sha}")
        if got is [c] {
          assert_true(c.question.contains("app#1 (96ed321)"), msg=c.question)
        }
      })
    }
  }
}
