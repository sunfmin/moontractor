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
  let request = Json::object(r).stringify()
  tx.execute("INSERT INTO history(id,key,at,request,brief) VALUES(?,?,?,?,?)", [
    Text(id),
    Text(key),
    Int64(at),
    Text(request),
    Text("{\"revision\":1}"),
  ])
  cover(tx, id, at, request)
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
  keep_landing(tx, id, topic, sha, at * 1000L)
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
/// A mandate `m` of project `app` whose last optimization ran its healthy case in
/// 1.4 s, down from 2.0, leaving the compatibility path untested.
fn optimized(tx : @db.Tx) -> Unit raise {
  tx.execute("INSERT INTO projects VALUES('m','app')", [])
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
  with_store(tx => {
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
    with_store(tx => {
      optimized(tx)
      seen_landed(tx, "m", "app#7", "96ed321c7cc8", 2000L)
      kept_report(tx, "m", "runner-2", 3000L, named)
      tell_grounded(tx, "m")
      assert_eq(reconsiderations(tx).length(), 0)
    })
  }
  with_store(tx => {
    optimized(tx)
    tell_grounded(tx, "m")
    // Landed before the optimization: its measurement had it.
    seen_landed(tx, "m", "app#3", "111111111111", 500L)
    // Another checkout, neither its project nor named by the optimization.
    seen_landed(tx, "m", "web#4", "222222222222", 2000L)
    // Another mandate's.
    seen_landed(tx, "other", "app#5", "333333333333", 2000L)
    assert_eq(reconsiderations(tx).length(), 0)
  })
  // A measurement no faster, or with no named case, is no optimization.
  for shape in [("2.0", "2.0", "bench"), ("2.0", "1.4", "")] {
    with_store(tx => {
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
      tx.execute("INSERT INTO projects VALUES('m','app')", [])
      seen_landed(tx, "m", "app#7", "96ed321c7cc8", 2000L)
      tell_grounded(tx, "m")
      assert_eq(reconsiderations(tx).length(), 0)
    })
  }
  // A followed source the last pass could not read whole.
  with_store(tx => {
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
  with_store(tx => {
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
  with_store(tx => {
    tx.execute("INSERT INTO projects VALUES('m','app')", [])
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
      got[0].evidence == "1000: abcdef012345 96ed321c7cc8",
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
      with_store(tx => {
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

///|
/// `n` reports of mandate `m` naming nothing, a second apart from `from` s.
fn fill(tx : @db.Tx, n : Int32, from : Int64) -> Unit raise {
  for i in 0..<n {
    kept_report(
      tx,
      "m",
      "filler-\{from}-\{i}",
      from + i.to_int64(),
      "nothing new",
    )
  }
}

///|
/// Mandate `m` optimized, its first issue landed as 96ed321 and covered by
/// a report naming it as `named`, then `fillers` reports naming nothing,
/// then its second issue landed as abcdef0: what it is asked once every ordinary question is told.
fn covered_then_filled(
  tx : @db.Tx,
  fillers : Int32,
  named~ : String = "verified app#1: 1.4 s still",
) -> Array[Candidate] raise {
  optimized(tx)
  seen_landed(tx, "m", "app#1", "96ed321c7cc8", 2000L)
  kept_report(tx, "m", "runner-2", 2100L, named)
  fill(tx, fillers, 2200L)
  seen_landed(tx, "m", "app#2", "abcdef012345", 5000L)
  kept_report(tx, "m", "runner-3", 5100L, "nothing new on the batch")
  tell_grounded(tx, "m")
  reconsiderations(tx)
}

///|
async test "a landing a report covered stays covered however many reports follow, by name or full commit; only the new landing is asked, once" {
  let full = "96ed321c7cc8f2c97bacc14d4270c0e5f3090ea6"
  for named in ["verified app#1: 1.4 s still", "reran on \{full}: 1.4 s"] {
    for fillers in [48, 49, 50, 51, 200] {
      with_store(tx => {
        let got = covered_then_filled(tx, fillers, named~)
        assert_eq(got.length(), 1, msg="\{fillers} after “\{named}”")
        assert_true(
          got[0].question.contains("since then app#2 (abcdef0) landed") &&
          !got[0].question.contains("app#1"),
          msg="\{fillers}: \{got[0].question}",
        )
        // Told, and answered without naming either: never asked again.
        tell(tx, "m", got[0])
        fill(tx, 60, 6000L)
        assert_eq(reconsiderations(tx).length(), 0, msg="\{fillers} later")
      })
    }
  }
}

///|
async test "controls: no cover, a pre-landing mention, another commit or a similar number leave the landing asked; a cover after many reports does not" {
  for
    case in [
      ("checked app#1 with the batch", 2100L, 0),
      ("checked app#1 with the batch", 1500L, 1),
      ("checked app#10 and #12", 2100L, 1),
      ("reran on 96ed321feed0", 2100L, 1),
      ("nothing new", 2100L, 1),
    ] {
    with_store(tx => {
      optimized(tx)
      if case.1 < 2000L {
        kept_report(tx, "m", "early", case.1, case.0)
      }
      seen_landed(tx, "m", "app#1", "96ed321c7cc8", 2000L)
      if case.1 >= 2000L {
        kept_report(tx, "m", "named", case.1, case.0)
      }
      fill(tx, 60, 3000L)
      tell_grounded(tx, "m")
      assert_eq(
        reconsiderations(tx).length(),
        case.2,
        msg="\{case.0} at \{case.1}",
      )
    })
  }
}

///|
async test "a landing kept before coverage was is judged once from every report since it landed, and kept" {
  for case in [("verified app#1: 1.4 s still", 0L, 0), ("nothing new", 0L, 1)] {
    with_store(tx => {
      optimized(tx)
      tx.execute(
        "INSERT INTO landings(id,topic,sha,at) VALUES('m','app#1','96ed321c7cc8',2000000)",
        [],
      )
      kept_report(tx, "m", "named", 2100L, case.0)
      // Written as a store from before would have: none of these marked it.
      tx.execute("UPDATE landings SET covered=NULL", [])
      fill(tx, 60, 3000L)
      tell_grounded(tx, "m")
      assert_eq(reconsiderations(tx).length(), case.2, msg=case.0)
      let kept = tx.query("SELECT covered FROM landings", [])[0].int64(0)
      assert_eq(kept > case.1, case.2 == 0, msg="\{kept}")
    })
  }
}

///|
async test "distinct commits that share their first seven digits are each asked about, once; the same commit again is not" {
  let first = "abcdef12aaaa"
  let second = "abcdef14bbbb"
  // One after the other: the first covered by its full commit.
  for again in [second, first] {
    with_store(tx => {
      optimized(tx)
      seen_landed(tx, "m", "app#1", first, 2000L)
      tell_grounded(tx, "m")
      let got = reconsiderations(tx)
      assert_eq(got.length(), 1)
      tell(tx, "m", got[0])
      kept_report(tx, "m", "runner-2", 2100L, "reran on \{first}: 1.4 s")
      seen_landed(tx, "m", "app#2", again, 3000L)
      let later = reconsiderations(tx)
      if again == second {
        assert_eq(later.length(), 1, msg=again)
        assert_true(
          later[0].question.contains("since then app#2 (abcdef1) landed"),
        )
        tell(tx, "m", later[0])
        assert_eq(reconsiderations(tx).length(), 0)
      } else {
        // The same commit under another issue: told on the same evidence.
        assert_eq(later.length(), 0, msg=again)
      }
    })
  }
  // Both open at once: both named.
  with_store(tx => {
    optimized(tx)
    seen_landed(tx, "m", "app#1", first, 2000L)
    seen_landed(tx, "m", "app#2", second, 3000L)
    tell_grounded(tx, "m")
    let got = reconsiderations(tx)
    assert_eq(got.length(), 1)
    assert_true(
      got[0].question.contains("app#2 (abcdef1), app#1 (abcdef1)"),
      msg=got[0].question,
    )
  })
}

///|
async test "a reconsideration told on seven digits before stays told while one whole commit kept has them, and not when two do" {
  for case in [(false, 0), (true, 1)] {
    with_store(tx => {
      optimized(tx)
      seen_landed(tx, "m", "app#1", "abcdef12aaaa", 2000L)
      tell_grounded(tx, "m")
      let c = reconsiderations(tx)[0]
      // As a build from before kept it.
      tell(tx, "m", { ..c, evidence: "1000: abcdef1", })
      if case.0 {
        kept_report(tx, "m", "runner-2", 2100L, "reran on abcdef12aaaa")
        seen_landed(tx, "m", "app#2", "abcdef14bbbb", 3000L)
      }
      assert_eq(reconsiderations(tx).length(), case.1, msg="\{case.0}")
    })
  }
}

///|
async test "seven digits told before are not now's under another optimization, nor with a commit more" {
  // Another optimization since, its landing the same commit.
  with_store(tx => {
    optimized(tx)
    tell_grounded(tx, "m")
    // As a build from before kept it, on the first optimization.
    tell(tx, "m", grounded(reconsider_key, "1000: abcdef1", "", "", 1, 1))
    kept_report(
      tx,
      "m",
      "runner-2",
      3000L,
      "again",
      reference="bench healthy, 37 turns",
      before="1.4",
      after="1.2",
    )
    tell_grounded(tx, "m")
    seen_landed(tx, "m", "app#1", "abcdef12aaaa", 4000L)
    let got = reconsiderations(tx)
    assert_eq(got.length(), 1)
    assert_eq(got[0].evidence, "3000: abcdef12aaaa")
  })
  // The same optimization, the told commit and one more after it.
  with_store(tx => {
    optimized(tx)
    seen_landed(tx, "m", "app#1", "abcdef12aaaa", 2000L)
    tell_grounded(tx, "m")
    let c = reconsiderations(tx)[0]
    tell(tx, "m", { ..c, evidence: "1000: abcdef1", })
    seen_landed(tx, "m", "app#2", "999999abcdef", 1500L)
    let got = reconsiderations(tx)
    assert_eq(got.length(), 1)
    assert_eq(got[0].evidence, "1000: abcdef12aaaa 999999abcdef")
  })
}

///|
async test "a kept steer naming a landing leaves it uncovered; a kept report naming it covers it" {
  let store = migrated()
  defer store.close()
  let covered = () => {
    store.read(tx => {
      tx.query("SELECT covered FROM landings WHERE id='m'", [])[0].int64(0)
    })
  }
  assert_true(
    mandate(
      store,
      Create(
        id="m",
        key="k1",
        dry_run=false,
        words="w",
        outcome="o",
        scope="s",
        criterion=["c1"],
        priority=None,
        mode=None,
        deadline=None,
        notify_only=false,
        next="n",
      ),
    )
    is Handoff(..),
  )
  store.write(dry_run=false, tx => {
    keep_landing(tx, "m", "app#1", "96ed321c7cc8", 1000L)
  })
  |> ignore
  assert_true(
    mandate(
      store,
      Steer(
        id="m",
        key="steer1",
        revision=1,
        dry_run=false,
        words="recheck app#1 with the batch",
        outcome="o",
        scope="s",
        criterion=["c1"],
        priority=None,
        mode=None,
        deadline=None,
        notify_only=false,
        allow_validation=false,
        clear_deadline=false,
        next="n",
      ),
    )
    is Handoff(..),
  )
  assert_eq(covered(), 0L)
  assert_true(
    mandate(
      store,
      Report(
        id="m",
        key="r1",
        revision=2,
        dry_run=false,
        next="n",
        status="ready",
        fact="checked app#1 with the batch",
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
    )
    is Handoff(..),
  )
  assert_true(covered() > 0L)
}

///|
async test "seven digits told before hold for one whole commit landed under two issues, either side of the upgrade; another commit or optimization is asked" {
  let full = "abcdef1233333333333333333333333333333333"
  // (what the first landing's answer says, the second commit, whether a
  // new optimization follows, reconsiderations expected)
  for
    case in [
      ("reran on \{full}: 1.4 s", full, false, 0),
      ("reran on \{full}: 1.4 s", full.to_upper(), false, 0),
      ("nothing new", full, false, 0),
      ("reran on \{full}: 1.4 s", full[:39].to_owned() + "4", false, 1),
      ("reran on \{full}: 1.4 s", full, true, 1),
    ] {
    // The second landing before the build from before stopped, or after.
    for before_upgrade in [true, false] {
      with_store(tx => {
        optimized(tx)
        seen_landed(tx, "m", "app#1", full, 2000L)
        tell_grounded(tx, "m")
        let c = reconsiderations(tx)[0]
        // As a build from before kept it.
        tell(tx, "m", { ..c, evidence: "1000: abcdef1", })
        kept_report(tx, "m", "runner-2", 2100L, case.0)
        if case.2 {
          kept_report(
            tx,
            "m",
            "runner-3",
            2900L,
            "cached the index: 1.4 s to 1.1 s",
            reference="bench healthy, 37 turns",
            before="1.4",
            after="1.1",
          )
        }
        if before_upgrade {
          seen_landed(tx, "m", "app#2", case.1, 3000L)
        } else {
          assert_eq(reconsiderations(tx).length(), 0)
          seen_landed(tx, "m", "app#2", case.1, 3000L)
        }
        let got = reconsiderations(tx)
        let msg = "\{case.0} \{case.1} \{case.2} \{before_upgrade}"
        assert_eq(got.length(), case.3, msg~)
        for g in got {
          tell(tx, "m", g)
        }
        // Told once: a restart reads the same store and asks nothing more.
        assert_eq(reconsiderations(tx).length(), 0, msg~)
        // Each landing keeps its own coverage.
        let covered = tx
          .query("SELECT topic, covered>0 FROM landings ORDER BY topic", [])
          .map(r => "\{r.text(0)} \{r.int(1)}")
        assert_eq(
          covered,
          if case.0 == "nothing new" {
            ["app#1 0", "app#2 0"]
          } else {
            ["app#1 1", "app#2 0"]
          },
          msg~,
        )
      })
    }
  }
  // Mixed: one commit under two issues beside another commit, told on
  // seven digits each.
  with_store(tx => {
    optimized(tx)
    seen_landed(tx, "m", "app#1", full, 2000L)
    seen_landed(tx, "m", "app#3", "96ed321c7cc8", 2500L)
    seen_landed(tx, "m", "app#2", full, 3000L)
    tell_grounded(tx, "m")
    let c = reconsiderations(tx)[0]
    assert_eq(c.evidence, "1000: \{full} 96ed321c7cc8")
    tell(tx, "m", { ..c, evidence: "1000: abcdef1 96ed321", })
    assert_eq(reconsiderations(tx).length(), 0)
    // A distinct commit sharing the seven digits makes them ambiguous.
    seen_landed(tx, "m", "app#4", full[:39].to_owned() + "4", 3500L)
    assert_eq(reconsiderations(tx).length(), 1)
  })
}

///|
async test "a commit a report names covers the landings of only one whole commit: digits two distinct commits share cover neither; an issue named covers its own" {
  let (a, b) = ("abcdef12aaaa", "abcdef14bbbb")
  let (a40, b40) = (
    "abcdef1233333333333333333333333333333333", "abcdef1233333333333333333333333333333334",
  )
  // (first commit, second commit, what the answer says, covered landings)
  for
    case in [
      (a, b, "Verified app#1 (abcdef1)", ["app#1"]),
      (a, b, "Verified app#2 (abcdef1)", ["app#2"]),
      (a, b, "reran on abcdef1: 1.4 s", []),
      (a40, b40, "reran on abcdef12: 1.4 s", []),
      (a40, b40, "reran on \{a40[:39]}: 1.4 s", []),
      (a, b, "reran on abcdef12a: 1.4 s", ["app#1"]),
      (a40, b40, "reran on \{b40}: 1.4 s", ["app#2"]),
      (a, b, "checked app#1 and app#2", ["app#1", "app#2"]),
      (a, b, "reran on abcdef12a and abcdef14b", ["app#1", "app#2"]),
      // One whole commit under two issues: its digits cover both.
      (a40, a40, "reran on abcdef1: 1.4 s", ["app#1", "app#2"]),
    ] {
    let msg = "\{case.2} on \{case.0}, \{case.1}"
    // Kept as the answer comes, or judged later from a store from before.
    for judged in [false, true] {
      with_store(tx => {
        optimized(tx)
        seen_landed(tx, "m", "app#1", case.0, 2000L)
        seen_landed(tx, "m", "app#2", case.1, 2500L)
        kept_report(tx, "m", "runner-2", 2600L, case.2)
        if judged {
          tx.execute("UPDATE landings SET covered=NULL", [])
        }
        // The next landing: only what stayed uncovered is listed beside it.
        seen_landed(tx, "m", "app#3", "96ed321c7cc8", 3000L)
        tell_grounded(tx, "m")
        let got = reconsiderations(tx)
        let covered = tx
          .query("SELECT topic FROM landings WHERE covered>0 ORDER BY topic", [])
          .map(r => r.text(0))
        assert_eq(covered, case.3, msg~)
        assert_eq(got.length(), 1, msg~)
        for t in ["app#1", "app#2"] {
          assert_eq(
            got[0].question.contains("\{t} ("),
            !case.3.contains(t) && !(case.0 == case.1 && t == "app#1"),
            msg="\{msg}: \{got[0].question}",
          )
        }
        tell(tx, "m", got[0])
        // A restart reads the coverage kept: nothing more is asked.
        assert_eq(reconsiderations(tx).length(), 0, msg~)
      })
    }
  }
}

///|
/// The step whose text has `part`, which takes a store from before it past
/// it, by default docs/adr/0051's.
fn repair_coverage(
  tx : @db.Tx,
  part~ : String = "lower(substr(o.sha,1,7))",
) -> Unit raise {
  guard @core.migrations.search_by(m => m.contains(part)) is Some(step) else {
    fail("no step repairs coverage by \{part}")
  }
  for statement in @core.migrations[step].trim().split(";").filter(s => s != "") {
    tx.execute(statement.to_owned(), [])
  }
}

///|
async test "coverage 0.1.44 and 0.1.45 kept for digits two distinct commits share is judged again at upgrade, by the whole commit; what a report justified stays, its time kept" {
  let (a, b) = (
    "abcdef1233333333333333333333333333333333", "abcdef1433333333333333333333333333333333",
  )
  // (second commit, what the old build covered, later reports, landings
  // listed beside the third landing, what stays covered)
  for
    case in [
      (
        b,
        ["app#1", "app#2"],
        ["Verified app#1 (abcdef1)"],
        ["app#2"],
        ["app#1"],
      ),
      (
        b,
        ["app#1", "app#2"],
        ["checked app#1 and app#2"],
        [],
        ["app#1", "app#2"],
      ),
      (
        b,
        ["app#1", "app#2"],
        ["Verified app#1 (abcdef1)", "Verified app#2 (abcdef14)"],
        [],
        ["app#1", "app#2"],
      ),
      (b, ["app#1"], ["Verified app#1"], ["app#2"], ["app#1"]),
      // One whole commit under two issues: its digits covered both.
      (
        a,
        ["app#1", "app#2"],
        ["reran on abcdef1: 1.4 s"],
        [],
        ["app#1", "app#2"],
      ),
    ] {
    let (second, old, said, listed, kept) = case
    for fillers in [0, 50] {
      let msg = "\{said.join(" / ")} on \{second}, \{fillers} later"
      with_store(tx => {
        optimized(tx)
        seen_landed(tx, "m", "app#1", a, 2000L)
        seen_landed(tx, "m", "app#2", second, 2500L)
        for i, s in said {
          kept_report(tx, "m", "said-\{i}", 2600L + i.to_int64() * 100L, s)
        }
        fill(tx, fillers, 3000L)
        // As the build from before kept it: each covered at the first report.
        tx.execute("UPDATE landings SET covered=0", [])
        for t in old {
          tx.execute("UPDATE landings SET covered=2600 WHERE topic=?", [Text(t)])
        }
        repair_coverage(tx)
        seen_landed(tx, "m", "app#3", "96ed321c7cc8", 4000L)
        tell_grounded(tx, "m")
        let got = reconsiderations(tx)
        assert_eq(got.length(), 1, msg~)
        for t in ["app#1", "app#2", "app#3"] {
          assert_eq(
            got[0].question.contains("\{t} ("),
            t == "app#3" || listed.contains(t),
            msg="\{msg}: \{got[0].question}",
          )
        }
        let covered = tx
          .query(
            "SELECT topic,covered FROM landings WHERE covered>0 ORDER BY topic",
            [],
          )
          .map(r => (r.text(0), r.int64(1)))
        assert_eq(covered.map(c => c.0), kept, msg~)
        // Justified from the first report that did: the first landing keeps its time.
        assert_true(
          covered
          .iter()
          .all(c => c.1 == (if c.0 == "app#1" { 2600L } else { c.1 })),
          msg="\{msg}: \{covered.map(c => "\{c.0}=\{c.1}").join(",")}",
        )
        tell(tx, "m", got[0])
        // A restart reads the coverage kept: nothing more is asked.
        assert_eq(reconsiderations(tx).length(), 0, msg~)
      })
    }
  }
}

///|
/// The landings of mandate `m` covered, each its topic and when.
fn covered_landings(tx : @db.Tx) -> Array[(String, Int64)] raise {
  tx
  .query("SELECT topic,covered FROM landings WHERE covered>0 ORDER BY topic", [])
  .map(r => (r.text(0), r.int64(1)))
}

///|
async test "a bare number covers a landing only while one checkout has landed it, a covered one counted; an issue or commit named covers its own" {
  let (a, b) = (
    "abcdef1233333333333333333333333333333333", "abcdef2433333333333333333333333333333333",
  )
  // (reports, each at its s, the first issue of the one checkout landed at
  // 2000 and of the other at 2500; the landings covered)
  for
    case in [
      ([(2600L, "Verified #1")], []),
      ([(2600L, "已验证#1。")], []),
      ([(2600L, "Verified app#1, then #1")], ["app#1"]),
      ([(2600L, "Verified #1 and api#1")], ["api#1"]),
      ([(2600L, "Verified #1 on \{a}")], ["app#1"]),
      ([(2600L, "Verified #1 on abcdef24")], ["api#1"]),
      ([(2600L, "Verified app#1 and api#1")], ["api#1", "app#1"]),
      ([(2600L, "Verified web#1")], []),
      ([(2600L, "Verified #10")], []),
      ([(2600L, "nothing new")], []),
      // One checkout has landed it when the report is kept.
      ([(2100L, "Verified #1")], ["app#1"]),
      ([(2100L, "Verified #1"), (2600L, "Verified #1")], ["app#1"]),
      // The one covered still has the number.
      ([(2600L, "Verified app#1"), (2700L, "Verified #1")], ["app#1"]),
      ([(2600L, "Verified #2")], ["api#2"]),
    ] {
    let msg = case.0.map(r => "\{r.0} \{r.1}").join(" / ")
    // Kept as each report comes, or judged later from a store from before.
    for judged in [false, true] {
      with_store(tx => {
        optimized(tx)
        // Its case names the second checkout; the first is its project.
        tx.execute(
          "UPDATE history SET request=replace(request,'bench','api')",
          [],
        )
        seen_landed(tx, "m", "app#1", a, 2000L)
        let said = (from, to) => {
          for r in case.0 {
            if r.0 > from && r.0 <= to {
              kept_report(tx, "m", "said-\{r.0}", r.0, r.1)
            }
          }
        }
        said(2000L, 2500L)
        seen_landed(tx, "m", "api#1", b, 2500L)
        seen_landed(tx, "m", "api#2", "123456712345", 2500L)
        said(2500L, 3000L)
        if judged {
          tx.execute("UPDATE landings SET covered=NULL", [])
        }
        seen_landed(tx, "m", "app#3", "96ed321c7cc8", 4000L)
        assert_eq(covered_landings(tx).map(c => c.0), case.1, msg~)
        tell_grounded(tx, "m")
        let got = reconsiderations(tx)
        assert_eq(got.length(), 1, msg~)
        for sha in [a, b] {
          let topic = if sha == a { "app#1" } else { "api#1" }
          assert_eq(
            got[0].evidence.contains(sha),
            !case.1.contains(topic),
            msg~,
          )
        }
        tell(tx, "m", got[0])
        assert_eq(reconsiderations(tx).length(), 0, msg~)
      })
    }
  }
}

///|
async test "a number landed again by the same checkout stays one checkout's: a bare number covers both its landings" {
  with_store(tx => {
    seen_landed(tx, "m", "app#1", "abcdef123333", 2000L)
    seen_landed(tx, "m", "app#1", "96ed321c7cc8", 2100L)
    seen_landed(tx, "other", "api#1", "123456712345", 2100L)
    kept_report(tx, "m", "said", 2200L, "Verified #1")
    assert_eq(covered_landings(tx), [("app#1", 2200L), ("app#1", 2200L)])
  })
}

///|
async test "coverage a bare number gave two checkouts is judged again at upgrade; what a report justified, before the second landed too, stays with its time, and no report changes" {
  // (reports at their s, landed as above; what the old build covered; what
  // stays covered)
  for
    case in [
      ([(2600L, "Verified #1")], [("app#1", 2600L), ("api#1", 2600L)], []),
      // Both landed in the second of the report.
      ([(2500L, "Verified #1")], [("app#1", 2500L), ("api#1", 2500L)], []),
      (
        [(2600L, "Verified #1"), (2700L, "Verified api#1")],
        [("app#1", 2600L), ("api#1", 2600L)],
        [("api#1", 2700L)],
      ),
      (
        [(2600L, "Verified app#1"), (2700L, "Verified #1")],
        [("app#1", 2600L), ("api#1", 2700L)],
        [("app#1", 2600L)],
      ),
      (
        [(2100L, "Verified #1"), (2600L, "Verified #1")],
        [("app#1", 2100L), ("api#1", 2600L)],
        [("app#1", 2100L)],
      ),
      // The second landed in the second of the report, but after it.
      ([(2500L, "Verified #1")], [("app#1", 2500L)], [("app#1", 2500L)]),
      (
        [(2600L, "Verified app#1 and api#1")],
        [("app#1", 2600L), ("api#1", 2600L)],
        [("api#1", 2600L), ("app#1", 2600L)],
      ),
    ] {
    let (said, old, kept) = case
    let msg = said.map(r => "\{r.0} \{r.1}").join(" / ")
    for later in [1, 19] {
      with_store(tx => {
        seen_landed(tx, "m", "app#1", "abcdef123333", 2000L)
        seen_landed(tx, "m", "api#1", "abcdef243333", 2500L)
        for r in said {
          kept_report(tx, "m", "said-\{r.0}", r.0, r.1)
        }
        tx.execute("UPDATE landings SET covered=0", [])
        for c in old {
          tx.execute("UPDATE landings SET covered=? WHERE topic=?", [
            Int64(c.1),
            Text(c.0),
          ])
        }
        let history = () => {
          tx.query(
            "SELECT group_concat(seq||key||at||request||brief) FROM history",
            [],
          )[0].text(0)
        }
        let before = history()
        repair_coverage(tx, part="o.covered BETWEEN 1")
        for i in 0..<later {
          seen_landed(
            tx,
            "m",
            "app#\{i + 3}",
            "96ed321c7cc\{i}",
            3000L + i.to_int64(),
          )
        }
        // Nineteen push the first out of the list, its coverage kept.
        assert_eq(covered_landings(tx), kept, msg="\{msg}, \{later} later")
        assert_eq(history(), before)
      })
    }
  }
}

///|
async test "judging a landing from before leaves one already judged as it is, though the other checkout's that made its number ambiguous is kept no more" {
  with_store(tx => {
    seen_landed(tx, "m", "app#1", "abcdef123333", 2000L)
    seen_landed(tx, "m", "api#1", "abcdef243333", 2500L)
    seen_landed(tx, "m", "app#2", "96ed321c7cc8", 2500L)
    kept_report(tx, "m", "said", 2600L, "Verified #1 and #2")
    tx.execute("DELETE FROM landings WHERE topic='app#1'", [])
    tx.execute("UPDATE landings SET covered=NULL WHERE topic='app#2'", [])
    judge_landings(tx, "m")
    assert_eq(covered_landings(tx), [("app#2", 2600L)])
  })
}

///|
/// Mandate `m` optimized, `topics` landed in that order, 100 s apart from
/// 2000 s, each as the commit `commit_of` gives it, and every ordinary
/// question told.
fn landed_in_turn(tx : @db.Tx, topics : Array[String]) -> Unit raise {
  optimized(tx)
  for i, topic in topics {
    seen_landed(tx, "m", topic, commit_of(topic), 2000L + i.to_int64() * 100L)
  }
  tell_grounded(tx, "m")
}

///|
/// The commit "app#N" lands as: no two share their first seven digits.
fn commit_of(topic : String) -> String {
  "\{topic[4:]}abcdef012".repeat(4)[:40].to_owned()
}

///|
/// The issues of `topics` that reconsideration `c` shows.
fn shown_in(c : Candidate, topics : Array[String]) -> Array[String] {
  topics.filter(t => c.question.contains("\{t} ("))
}

///|
/// Tell mandate `m` its one reconsideration, showing `expected` of `topics`.
fn told_once(
  tx : @db.Tx,
  topics : Array[String],
  expected : Array[String],
) -> Unit raise {
  let got = reconsiderations(tx)
  assert_eq(got.length(), 1, msg=expected.join(" "))
  assert_eq(shown_in(got[0], topics), expected, msg=got[0].question)
  tell(tx, "m", got[0])
  assert_eq(reconsiderations(tx).length(), 0, msg="told: \{expected.join(" ")}")
}

///|
async test "a report that only narrows the changes already shown asks nothing again; a fresh landing asks once, listing what is still open" {
  let topics = ["app#1", "app#2", "app#3", "app#4"]
  for
    landed in [
      ["app#1", "app#2"],
      ["app#2", "app#1"],
      ["app#1", "app#2", "app#3"],
      ["app#3", "app#1", "app#2"],
    ] {
    // Every part of them named, none and all among them.
    for part in 0..<(1 << landed.length()) {
      let named = []
      for i, topic in landed {
        if ((part >> i) & 1) == 1 {
          named.push(topic)
        }
      }
      with_store(tx => {
        landed_in_turn(tx, landed)
        told_once(tx, topics, topics.filter(t => landed.contains(t)))
        kept_report(tx, "m", "part", 2500L, "verified " + named.join(", "))
        assert_eq(
          reconsiderations(tx).length(),
          0,
          msg="\{landed.join(" ")}, named \{named.join(" ")}",
        )
        seen_landed(tx, "m", "app#4", commit_of("app#4"), 3000L)
        // The newest three of what is open, the fresh one first.
        let open = landed.rev().filter(t => !named.contains(t))
        let expected = ["app#4", ..open][:(open.length() + 1).min(3)].to_owned()
        told_once(tx, topics, topics.filter(t => expected.contains(t)))
      })
    }
  }
}

///|
async test "a change listed but never shown gets its first look when a report leaves it room, once; until then it asks nothing" {
  let topics = ["app#1", "app#2", "app#3", "app#4", "app#5"]
  with_store(tx => {
    landed_in_turn(tx, topics)
    // Both languages say how many are left out; what is kept names them.
    guard reconsiderations(tx)[0].said
      is Some({ "en": String(en), "zh": String(zh), "left_out": left, .. }) else {
      fail("nothing kept of what is left out")
    }
    assert_true(en.contains("2 more such changes landed too"), msg=en)
    assert_true(zh.contains("另有 2 项同样的改动"), msg=zh)
    assert_eq(
      left,
      Json::array(
        ["app#2", "app#1"].map(t => {
          Json::object({
            "issue": Json::string(t),
            "commit": Json::string(commit_of(t)),
          })
        }),
      ),
    )
    told_once(tx, topics, ["app#3", "app#4", "app#5"])
    // No room: the same three are the newest open.
    kept_report(tx, "m", "none", 2600L, "nothing new")
    assert_eq(reconsiderations(tx).length(), 0)
    kept_report(tx, "m", "one", 2700L, "verified app#5")
    told_once(tx, topics, ["app#2", "app#3", "app#4"])
    kept_report(tx, "m", "two", 2800L, "verified app#3")
    told_once(tx, topics, ["app#1", "app#2", "app#4"])
    // Each shown by now, in one question or another.
    kept_report(tx, "m", "three", 2900L, "verified app#2")
    assert_eq(reconsiderations(tx).length(), 0)
  })
}

///|
async test "what a build from before told shows its first three commits, whole or by seven digits: a shown remainder stays quiet, a fourth is asked; digits two commits share, or another optimization, tell nothing" {
  let topics = ["app#1", "app#2", "app#3", "app#4"]
  for short in [false, true] {
    let kept = topic => {
      if short {
        commit_of(topic)[:7].to_owned()
      } else {
        commit_of(topic)
      }
    }
    let all = "1000: " + topics.rev().map(kept).join(" ")
    for
      case in [
        (all, "verified app#4 and app#3 and app#1", 0),
        (all, "verified app#4", 1),
        (all, "nothing new", 0),
        ("900: " + topics.rev().map(kept).join(" "), "nothing new", 1),
      ] {
      with_store(tx => {
        landed_in_turn(tx, topics)
        tell(tx, "m", grounded(reconsider_key, case.0, "", "", 1, 1))
        kept_report(tx, "m", "part", 2500L, case.1)
        assert_eq(
          reconsiderations(tx).length(),
          case.2,
          msg="\{case.0}, \{case.1}",
        )
      })
    }
  }
  with_store(tx => {
    landed_in_turn(tx, ["app#1", "app#2"])
    let short = [topics[1], topics[0]].map(t => commit_of(t)[:7].to_owned())
    let told = "1000: " + short.join(" ")
    tell(tx, "m", grounded(reconsider_key, told, "", "", 1, 1))
    assert_eq(reconsiderations(tx).length(), 0)
    // Another commit with the first one's digits, itself covered: which
    // of the two was shown is unknown.
    seen_landed(
      tx,
      "m",
      "app#3",
      commit_of("app#1")[:7].to_owned() + "9",
      2300L,
    )
    kept_report(tx, "m", "part", 2500L, "verified app#2 and app#3")
    told_once(tx, topics, ["app#1"])
  })
}

///|
/// The report kept as `key` is turn 7's of mandate `m`, applied at `ended`
/// ms.
fn applied(tx : @db.Tx, key : String, ended : Int64) -> Unit raise {
  tx.execute("UPDATE history SET turn=7 WHERE key=?", [Text(key)])
  tx.execute(
    "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome) VALUES(7,'m',1,'',1,'explore',0,0,?,'waiting')",
    [Int64(ended)],
  )
}

///|
/// Two commits that share their first seven digits.
let shared_digits : (String, String) = (
  "abcdef1233333333333333333333333333333333", "abcdef1433333333333333333333333333333333",
)

///|
async test "a turn's report is judged again at the millisecond it was applied: digits a commit landed after it shares, in the same second, cover the first; with both there, a tie or no turn, neither" {
  // (what the report says, its ms, whether a turn's, the second landing's
  // ms, the landings covered)
  for
    case in [
      ("Verified abcdef1", 2000100L, true, 2000700L, ["app#1"]),
      ("Verified abcdef1", 2000998L, true, 2000999L, ["app#1"]),
      ("Verified abcdef1", 2000500L, true, 2001100L, ["app#1"]),
      ("Verified abcdef1", 2000999L, true, 2001000L, ["app#1"]),
      ("Verified abcdef1", 2000999L, false, 2001000L, ["app#1"]),
      // Both there when the report came.
      ("Verified abcdef1", 2000700L, true, 2000100L, []),
      ("Verified abcdef1", 2001100L, true, 2000500L, []),
      // Nothing kept says which came first.
      ("Verified abcdef1", 2000700L, true, 2000700L, []),
      ("Verified abcdef1", 2000100L, false, 2000700L, []),
      // Named in full, whichever came first.
      ("Verified app#1", 2000100L, false, 2000700L, ["app#1"]),
      ("Verified abcdef12", 2000700L, true, 2000100L, ["app#1"]),
      ("Verified app#1 and app#2", 2000700L, true, 2000700L, ["app#1", "app#2"]),
      // A landing after the report was not checked by it.
      ("Verified app#1 and app#2", 2000100L, true, 2000700L, ["app#1"]),
    ] {
    let (says, at, turn, second, covered) = case
    with_store(tx => {
      seen_landed(tx, "m", "app#1", shared_digits.0, 2000L)
      keep_landing(tx, "m", "app#2", shared_digits.1, second)
      kept_report(tx, "m", "said", at / 1000L, says)
      if turn {
        applied(tx, "said", at)
      }
      tx.execute("UPDATE landings SET covered=NULL", [])
      judge_landings(tx, "m")
      assert_eq(
        covered_landings(tx),
        covered.map(t => (t, at / 1000L)),
        msg="\{says} at \{at}, turn \{turn}, \{second}",
      )
    })
  }
}

///|
/// Mandate `m` as the build from before judged it, a landing and then `other`
/// (its topic and commit) landed in one second and both left open: the step
/// whose text has `part` taken, the first is covered as at first by the report
/// that `says` so when `recovers`, a pending reconsideration withdrawn with
/// it; else nothing changes. `at` is the report's ms, `turn` whether a
/// turn's, `second` the other landing's ms, `beside` the landings kept
/// beside the two.
async fn recovered(
  part : String,
  other : (String, String),
  says : String,
  at : Int64,
  turn : Bool,
  second : Int64,
  beside : Int32,
  recovers : Bool,
) -> Unit {
  let msg = "\{says} at \{at}, turn \{turn}, \{other.0} at \{second}, \{beside} beside"
  let covered = if recovers { ["app#1"] } else { [] }
  with_store(tx => {
    seen_landed(tx, "m", "app#1", shared_digits.0, 2000L)
    keep_landing(tx, "m", other.0, other.1, second)
    seen_landed(tx, "other", "app#1", shared_digits.0, 2000L)
    kept_report(tx, "m", "said", at / 1000L, says)
    if turn {
      applied(tx, "said", at)
    }
    for i in 0..<beside {
      seen_landed(tx, "m", "web#\{i + 10}", "1234567\{i + 10}", 3000L)
    }
    for id in ["m", "other"] {
      tx.execute(
        "INSERT INTO enrollment(id,revision,phase,due,awaits,wake_kind,chosen,changed) VALUES(?,1,'explore',5,'linked','chosen','{\"key\":\"runner:reconsider\"}',0)",
        [Text(id)],
      )
    }
    // As the build from before judged them.
    tx.execute("UPDATE landings SET covered=0", [])
    repair_coverage(tx, part~)
    let withdrawn = tx
      .query("SELECT id FROM enrollment WHERE due IS NULL", [])
      .map(r => r.text(0))
    assert_eq(withdrawn, if covered.is_empty() { [] } else { ["m"] }, msg~)
    judge_landings(tx, "m")
    assert_eq(covered_landings(tx), covered.map(t => (t, at / 1000L)), msg~)
    assert_eq(
      tx.query("SELECT COUNT(*) FROM landings WHERE covered IS NULL", [])[0].int(
        0,
      ),
      0,
      msg~,
    )
  })
}

///|
async test "a landing 0.1.47 or 0.1.48 judged open against a commit landed after its report is judged again at upgrade, once, its pending question withdrawn; without that proof, or with older landings pushed out, it stays open" {
  // (the report's ms, whether a turn's, the second landing's ms, landings
  // kept beside the two, whether the first is covered again)
  for
    case in [
      (2000100L, true, 2000700L, 0, true),
      (2000998L, true, 2000999L, 17, true),
      (2000100L, true, 2000700L, 18, false),
      (2000700L, true, 2000100L, 0, false),
      (2000700L, true, 2000700L, 0, false),
      (2000100L, false, 2000700L, 0, false),
    ] {
    recovered(
      "a.ended<o.at",
      ("app#2", shared_digits.1),
      "Verified abcdef1",
      case.0,
      case.1,
      case.2,
      case.3,
      case.4,
    )
  }
}

///|
async test "a landing 0.1.49 judged open against another checkout's of its number, landed after its report in the same second, is judged again at upgrade, once, its pending question withdrawn; without that proof, or with older landings pushed out, it stays open" {
  let other = ("api#1", "123456ab33333333333333333333333333333333")
  // (what the report says, its ms, whether a turn's, the other landing's
  // ms, landings kept beside the two, whether the first is covered again)
  for
    case in [
      ("Verified #1", 2000100L, true, 2000400L, 0, true),
      ("Verified #1", 2000997L, true, 2000998L, 17, true),
      ("Verified #1", 2000100L, true, 2000400L, 18, false),
      // Both there when the report came, or nothing kept says which first.
      ("Verified #1", 2000400L, true, 2000100L, 0, false),
      ("Verified #1", 2000400L, true, 2000400L, 0, false),
      ("Verified #1", 2000100L, false, 2000400L, 0, false),
    ] {
    recovered(
      shared_number,
      other,
      case.0,
      case.1,
      case.2,
      case.3,
      case.4,
      case.5,
    )
  }
}

///|
/// What only docs/adr/0062's step has.
let shared_number : String = "=substr(landings.topic,"

///|
async test "recovering a bare number's coverage leaves the other checkout's own confirmation and a third checkout's ambiguity as they were" {
  // (whether a third checkout had landed the number before, what is covered)
  for
    case in [
      (false, [("api#1", 2000L), ("app#1", 2000L)]),
      (true, [("api#1", 2000L)]),
    ] {
    with_store(tx => {
      if case.0 {
        seen_landed(tx, "m", "web#1", "96ed321c7cc8", 1900L)
      }
      seen_landed(tx, "m", "app#1", shared_digits.0, 2000L)
      kept_report(tx, "m", "said", 2000L, "Verified #1")
      applied(tx, "said", 2000100L)
      keep_landing(tx, "m", "api#1", "123456ab3333", 2000400L)
      kept_report(tx, "m", "then", 2000L, "Verified api#1")
      // As 0.1.49 judged them.
      tx.execute("UPDATE landings SET covered=0 WHERE topic='app#1'", [])
      for _ in 0..<2 {
        repair_coverage(tx, part=shared_number)
        judge_landings(tx, "m")
        assert_eq(covered_landings(tx), case.1)
      }
    })
  }
}

///|
/// Mandate `m`, waiting for the tool past 1.0.0, two changes landed
/// and shown in one question, and the reconsideration on `evidence` an
/// earlier build then chose, due at `due` ms.
fn chosen_before(tx : @db.Tx, evidence : String, due : Int64) -> Unit raise {
  landed_in_turn(tx, ["app#1", "app#2"])
  tell(tx, "m", reconsiderations(tx)[0])
  tx.execute(
    "INSERT INTO history(id,key,at,request,brief) VALUES('m','now',2400,'{}',?)",
    [Text(ToJson::to_json(waiting_brief("m")).stringify())],
  )
  tx.execute(
    "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound) VALUES('m','s','h','r','b','codex','c',0)",
    [],
  )
  tx.execute(
    "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome) VALUES(1,'m',1,'',1,'explore',0,0,1000,'waiting')",
    [],
  )
  let chosen : Json = {
    "source": "runner",
    "key": Json::string(reconsider_key),
    "evidence": Json::string(evidence),
  }
  tx.execute(
    "INSERT INTO enrollment(id,revision,phase,changed,explore,awaits,why,due,wake_kind,wake_ref,chosen,looked,last_turn) VALUES('m',1,'explore',0,2,'installed:tool>1.0.0',?,?,'chosen','',?,1,1)",
    [Text(chosen_why("q")), Int64(due), Text(chosen.stringify())],
  )
}

///|
/// Mandate `m`'s wake as kept: its kind, due ms, reason and choice.
fn wake_kept(tx : @db.Tx) -> (String?, Int64?, String?, String?) raise {
  let r = tx.query("SELECT wake_kind,due,why,chosen FROM enrollment", [])[0]
  (opt_text(r, 0), opt_int64(r, 1), opt_text(r, 2), opt_text(r, 3))
}

///|
async test "a due reconsideration an earlier build chose that shows only changes shown before is withdrawn, its wait and open landings kept; one not due, with a change not shown, with a turn out, or any other wake stays" {
  let on = (topics : Array[String]) => {
    "1000: " + topics.map(commit_of).join(" ")
  }
  let stale = on(["app#1"])
  let told = evidence => {
    "UPDATE backlog SET evidence='\{evidence}' WHERE problem='\{reconsider_key}'"
  }
  let digits = commit_of("app#1")[:7].to_owned()
  let told_short = told("1000: 2abcdef \{digits}")
  let now = 3000000L
  // (the pending evidence, its due ms, what else holds, whether it is
  // withdrawn), the two landed changes shown unless `told` says otherwise
  for
    case in [
      (on(["app#2"]), now, [], true),
      (stale, now - 1L, [], true),
      (stale, now + 1L, [], false),
      (on(["app#3", "app#1"]), now, [], false),
      // Listed, but not among the three it would show.
      (
        on(["app#3", "app#2", "app#1", "app#4"]),
        now,
        [told(on(["app#1", "app#2", "app#3"]))],
        true,
      ),
      // By seven digits: known, until another commit shares them.
      ("1000: " + digits, now, [told_short], true),
      (
        "1000: " + digits,
        now,
        [
          told_short,
          "INSERT INTO landings VALUES('m','app#9','\{digits}9',1,1)",
        ],
        false,
      ),
      // Of another optimization.
      ("900: " + commit_of("app#1"), now, [], false),
      // Its delivery put off, nothing typed.
      (
        stale,
        now,
        ["UPDATE enrollment SET why='delivery to its origin deferred'"],
        true,
      ),
      (
        stale,
        now,
        [
          "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(7,'m',1,'',1,'explore',0,0,'delivered')",
        ],
        false,
      ),
      // A lead, and the agent's timed wait.
      (
        stale,
        now,
        ["UPDATE enrollment SET wake_kind='lead',wake_ref='1'"],
        false,
      ),
      (
        stale,
        now,
        [
          "UPDATE enrollment SET wake_kind=NULL,wake_ref=NULL,phase='unblock',why='the agent''s fallback check; new evidence comes first'",
        ],
        false,
      ),
    ] {
    let (evidence, due, holds, withdrawn) = case
    with_store(tx => {
      tx.execute("INSERT INTO store_config VALUES('job_clock_ms','\{now}')", [])
      chosen_before(tx, evidence, due)
      for statement in holds {
        tx.execute(statement, [])
      }
      let (before, covered) = (wake_kept(tx), covered_landings(tx))
      select_all(tx)
      let msg = "\{evidence} at \{due}, \{holds.join("; ")}"
      let waits = "\{waiting_await_prefix}installed:tool>1.0.0"
      assert_eq(
        wake_kept(tx),
        if withdrawn {
          (None, None, Some(waits), None)
        } else {
          before
        },
        msg~,
      )
      assert_eq(covered_landings(tx), covered, msg~)
    })
  }
}

///|
async test "a claimed reconsideration takes in a change read before it is typed, its reason, question and evidence as one, its time and rank kept, once; not of another optimization, another question or another wake; a source half read since withholds it" {
  // (what holds as it is typed, whether it takes the change in)
  for
    case in [
      ("", true),
      (
        "UPDATE enrollment SET chosen=json_set(chosen,'$.evidence','900: ab')", false,
      ),
      (
        "INSERT INTO following(id,source,digest,alerts,retry) VALUES('m','app#1',0,0,1)",
        false,
      ),
      ("UPDATE enrollment SET chosen=json_set(chosen,'$.key','other')", false),
      ("UPDATE enrollment SET why='the agent''s check'", false),
    ] {
    let (holds, taken) = case
    with_store(tx => {
      tx.execute("INSERT INTO store_config VALUES('job_clock_ms','3000000')", [])
      chosen_before(tx, "1000: " + commit_of("app#3"), 2900000L)
      seen_landed(tx, "m", "app#3", commit_of("app#3"), 2500L)
      tx.execute(
        "UPDATE enrollment SET chosen=json_set(chosen,'$.reason','ranked')",
        [],
      )
      // A read fails between the claim and the message.
      let since = holds.contains("following")
      if holds != "" && !since {
        tx.execute(holds, [])
      }
      let claimed = plan_for(tx, "m").unwrap()
      if since {
        tx.execute(holds, [])
      }
      seen_landed(tx, "m", "app#4", commit_of("app#4"), 2950L)
      let before = wake_kept(tx)
      if since {
        assert_eq(refreshed(tx, claimed).map(p => p.due_reason), Err("app#1"))
        assert_eq(wake_kept(tx), before)
        return
      }
      let plan = refreshed(tx, claimed).unwrap()
      guard wake_kept(tx) is (kind, due, Some(why), Some(chosen)) else {
        fail("no wake kept")
      }
      assert_eq((kind, due), (before.0, before.1), msg=holds)
      if !taken {
        assert_eq(plan.due_reason, claimed.due_reason, msg=holds)
        assert_eq(wake_kept(tx), before, msg=holds)
        return
      }
      let c = @json.parse(chosen)
      let question = field(c, "question")
      assert_true(question.contains("since then app#4 ("), msg=question)
      assert_eq((plan.due_reason, why), (why, chosen_why(question)))
      assert_eq(chosen_said(tx, "m", false), Some(question))
      assert_true(field(c, "why").contains("app#4 ("), msg=chosen)
      assert_eq(field(c, "reason"), "ranked")
      assert_true(
        field(c, "evidence").has_prefix(
          "1000: " + ["app#4", "app#3"].map(commit_of).join(" "),
        ),
        msg=chosen,
      )
      // Typed again after a refusal, with nothing read since: as it is.
      assert_eq(refreshed(tx, plan).unwrap().due_reason, plan.due_reason)
    })
  }
}

///|
async test "what a withdrawn reconsideration kept back is chosen in the same pass, due at once: a landing since, with what is open, or a measured anomaly" {
  for measured in [false, true] {
    with_store(tx => {
      tx.execute("INSERT INTO store_config VALUES('job_clock_ms','3000000')", [])
      chosen_before(tx, "1000: " + commit_of("app#1"), 2900000L)
      seen_landed(tx, "m", "app#3", commit_of("app#3"), 2500L)
      if measured {
        tx.execute(
          "INSERT INTO signals(id,kind,key,samples,base,opened,offered,episodes) VALUES('m','latency','rex','[900]',10,5,NULL,1)",
          [],
        )
      }
      select_all(tx)
      guard wake_kept(tx) is (Some(kind), Some(due), Some(why), _) else {
        fail("nothing chosen")
      }
      assert_eq(
        (kind, due),
        (if measured { "measured" } else { "chosen" }, 3000000L),
      )
      assert_eq(
        ["app#1", "app#2", "app#3"].all(t => why.contains("\{t} (")),
        !measured,
        msg=why,
      )
    })
  }
}

///|
/// The newest landings a mandate's reconsideration may list, all of them
/// `web`'s, `n` of them landed one a second from `from` s.
fn others_land(tx : @db.Tx, n : Int32, from : Int64) -> Unit raise {
  for i in 0..<n {
    seen_landed(
      tx,
      "m",
      "web#\{i + 100}",
      "\{i + 100}".repeat(14)[:40].to_owned(),
      from + i.to_int64(),
    )
  }
}

///|
/// Another checkout's landing of the first one's number, sharing no digits.
let api_one : (String, String) = (
  "api#1", "96ed321c7cc8f2c97bacc14d4270c0e5f3090ea6",
)

///|
async test "a number or digits an older landing shares stay ambiguous however many land since, that one covered or open, in English or Chinese, seen together or never; what names one landing covers it" {
  let twin = ("api#2", shared_digits.1)
  // (the later landing, what the report says, whether it covers it)
  for
    case in [
      (api_one, "Verified #1", false),
      (api_one, "已验证#1，仍是 1.4 秒", false),
      (api_one, "Verified api#1", true),
      (api_one, "Verified #1 on \{api_one.1}", true),
      (twin, "Verified abcdef1", false),
      (twin, "已验证 ABCDEF1，仍是 1.4 秒", false),
      (twin, "Verified \{twin.1}", true),
      (twin, "Verified abcdef14", true),
      (twin, "Verified #2", true),
      // One whole commit under two issues is no ambiguity.
      (("api#2", shared_digits.0), "Verified abcdef1", true),
    ] {
    let (later, says, covers) = case
    for older in ["Verified app#1", "nothing new"] {
      // Landings before the later one and after it: 20, 21 and 22 in all,
      // then the older pushed out before the later one comes.
      for others in [(18, 0), (18, 1), (18, 2), (20, 0)] {
        let msg = "\{later.0}, “\{says}” after “\{older}”, \{others.0} and \{others.1}"
        with_store(tx => {
          optimized(tx)
          // Another mandate's landing makes nothing ambiguous here.
          seen_landed(tx, "other", "far#2", shared_digits.0, 1500L)
          seen_landed(tx, "m", "app#1", shared_digits.0, 2000L)
          kept_report(tx, "m", "older", 2100L, older)
          others_land(tx, others.0, 2200L)
          seen_landed(tx, "m", later.0, later.1, 2300L)
          for i in 0..<others.1 {
            seen_landed(
              tx,
              "m",
              "aux#\{i + 50}",
              commit_of("aux#\{i + 50}"),
              2400L,
            )
          }
          kept_report(tx, "m", "said", 2500L, says)
          assert_eq(
            covered_landings(tx).contains((later.0, 2500L)),
            covers,
            msg~,
          )
          if older != "nothing new" {
            assert_true(covered_landings(tx).contains(("app#1", 2100L)), msg~)
          }
        })
      }
    }
  }
}

///|
async test "a confirmation made before its number was ambiguous stays, and a report covers what it names however many landed since" {
  with_store(tx => {
    optimized(tx)
    seen_landed(tx, "m", "app#1", shared_digits.0, 2000L)
    kept_report(tx, "m", "said", 2100L, "Verified #1")
    seen_landed(tx, "m", "app#5", commit_of("app#5"), 2150L)
    seen_landed(tx, "m", "app#6", commit_of("app#6"), 2160L)
    others_land(tx, 20, 2200L)
    seen_landed(tx, "m", "api#1", api_one.1, 2300L)
    kept_report(tx, "m", "again", 2400L, "Verified #1 and #5")
    // The number alone still covers neither checkout's.
    assert_eq(covered_landings(tx), [("app#1", 2100L), ("app#5", 2400L)])
    tell_grounded(tx, "m")
    seen_landed(tx, "m", "app#3", commit_of("app#3"), 2500L)
    let got = reconsiderations(tx)
    assert_eq(shown_in(got[0], ["app#3", "app#5", "app#6"]), ["app#3", "app#6"])
  })
}

///|
async test "one relevant landing among 20, 21 or 22 is asked about whatever ranks ahead of it, and covered alone when named; unrelated ones and one from before the measurement ask nothing" {
  // (landings in all, the others' checkout, seconds the relevant issue lands ahead)
  for total in [20, 21, 22, 400] {
    for name in ["aaa", "zzz"] {
      for ahead in [0L, 1L] {
        // When the relevant issue lands, s: since the measurement, before it or never.
        for landing in [Some(2000L - ahead), Some(900L), None] {
          let msg = "\{total} of \{name}, app#1 at \{landing.unwrap_or(0L)}"
          with_store(tx => {
            optimized(tx)
            if landing is Some(at) {
              seen_landed(tx, "m", "app#1", commit_of("app#1"), at)
            }
            for i in 1..<total {
              let topic = "\{name}#\{i + 100}"
              seen_landed(tx, "m", topic, commit_of(topic), 2000L)
            }
            tell_grounded(tx, "m")
            let got = reconsiderations(tx)
            guard landing is Some(at) && at > 1000L else {
              assert_eq(got.length(), 0, msg~)
              return
            }
            assert_eq(got.length(), 1, msg~)
            assert_true(
              got[0].question.contains("since then app#1 (") &&
              !got[0].question.contains("\{name}#") &&
              !got[0].question.contains("more such change"),
              msg=got[0].question,
            )
            tell(tx, "m", got[0])
            kept_report(tx, "m", "said", 2100L, "Verified app#1")
            assert_eq(covered_landings(tx), [("app#1", 2100L)], msg~)
            assert_eq(reconsiderations(tx).length(), 0, msg~)
          })
        }
      }
    }
  }
}

///|
async test "a reconsideration lists the newest 20 relevant landings of all it may act on, by time then name" {
  with_store(tx => {
    // Two checkouts' issues of a number land as two commits.
    fn sha(name : String, i : Int32) {
      commit_of("app#\{["app", "web", "far"].search(name).unwrap() + 1}\{i}")
    }
    optimized(tx)
    tx.execute(
      "UPDATE history SET request=json_set(request,'$.reference','web bench') WHERE id='m'",
      [],
    )
    for i in 10..<25 {
      for name in ["web", "app", "far"] {
        seen_landed(tx, "m", "\{name}#\{i}", sha(name, i), 2000L + i.to_int64())
      }
    }
    tell_grounded(tx, "m")
    let got = reconsiderations(tx)
    let want = []
    for i in 0..<10 {
      want.push(sha("app", 24 - i))
      want.push(sha("web", 24 - i))
    }
    assert_eq(got[0].evidence, "1000: " + want.join(" "))
  })
}

///|
async test "neither a selection nor a report's coverage reads the landings of checkouts it is not about, however many are kept" {
  with_store(tx => {
    optimized(tx)
    let one : Array[@moondb.Value] = [Text("m")]
    for
      case in [
        (open_checkouts_query, one),
        (relevant_query, [..one, Text("[\"app\"]"), Int64(0L)]),
        (named_query, [..one, Int64(0L), Int(0), Text("[]"), Text("[]")]),
      ] {
      let plan = tx
        .query("EXPLAIN QUERY PLAN " + case.0, case.1)
        .map(r => r.text(3))
      let msg = plan.join("\n")
      let reads = plan.filter(l => l.contains(" USING "))
      assert_true(!reads.is_empty(), msg~)
      // By checkout, number, digits or row; the first checkout, a MIN, by
      // its mandate alone.
      assert_true(
        reads
        .iter()
        .all(l => {
          l.contains("(id=? AND <expr>") ||
          l.contains("INTEGER PRIMARY KEY") ||
          l.contains("TEMP B-TREE") ||
          l.has_suffix("landings_open (id=?)")
        }),
        msg~,
      )
      assert_false(
        msg.contains("SCAN landings") || msg.contains("SCAN l "),
        msg~,
      )
    }
  })
}

///|
/// Keep turn `turn` of mandate `m`, its linked evidence saying `said` of
/// the first landing between two other lines.
fn linked_turn(tx : @db.Tx, turn : Int32, said : String) -> Unit raise {
  let lines = "m goal:7 a \"b\" \\n c:\\\nm app#1 \{said}\nm web#9 working"
  tx.execute(
    "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,context) VALUES(?,'m',1,'',1,'unblock',0,0,1000,'waiting',?)",
    [
      Int(turn),
      Text(
        Json::object({ "linked": Json::array([Json::string(lines)]) }).stringify(),
      ),
    ],
  )
}

///|
async test "at upgrade coverage 0.1.54 gave a landing sharing its number or digits with one it had deleted is judged again where a question or two turns still prove that one; a confirmation of its own stays, as does all else" {
  let sha = shared_digits.0
  let landed = "finished in tracker landed as \{sha} — #1 felix: ok"
  let question = "Its last optimization took “bench” from 2 s to 1.4 s; since then web#9 (1234567), app#1 (abcdef1) landed and no report has named it. Does it hold?"
  let evidence = "1000: \{"1234567".repeat(6)[:40]} \{sha}"
  fn asked(tx : @db.Tx) -> Unit raise {
    tx.execute(
      "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen) VALUES('m','runner',?,'',?,?,'',1,1,'tried',0)",
      [Text(question), Text(reconsider_key), Text(evidence)],
    )
  }
  fn turns(tx : @db.Tx) -> Unit raise {
    linked_turn(tx, 1, "landing")
    linked_turn(tx, 2, landed)
  }
  let twin = ("api#2", shared_digits.1)
  // (what proves the deleted landing, the later one, what the reports say,
  // how many landings are kept, when the later one is covered after)
  let cases : Array[
    ((@db.Tx) -> Unit raise, (String, String), Array[String], Int32, Int64?),
  ] = [
    (asked, api_one, ["Verified #1"], 20, None),
    (turns, api_one, ["Verified #1"], 20, None),
    (asked, twin, ["Verified abcdef1"], 20, None),
    (turns, twin, ["Verified abcdef1"], 20, None),
    (asked, api_one, ["Verified api#1"], 20, Some(2500L)),
    (asked, api_one, ["Verified #1", "Verified api#1"], 20, Some(2501L)),
    (asked, ("api#2", sha), ["Verified abcdef1"], 20, Some(2500L)),
    // Never seen under way, it was the baseline, no landing of the mandate.
    (
      tx => linked_turn(tx, 2, landed),
      api_one,
      ["Verified #1"],
      20,
      Some(2500L),
    ),
    // Nothing was deleted yet, or nothing proves what was.
    (asked, api_one, ["Verified #1"], 19, Some(2500L)),
    (_ => (), api_one, ["Verified #1"], 20, Some(2500L)),
  ]
  for i, case in cases {
    let (proof, later, says, kept, covered) = case
    with_store(tx => {
      proof(tx)
      others_land(tx, kept - 1, 2200L)
      seen_landed(tx, "m", later.0, later.1, 2300L)
      for j, s in says {
        kept_report(tx, "m", "said-\{j}", 2500L + j.to_int64(), s)
      }
      // As 0.1.54 left it: covered at the first report.
      tx.execute("UPDATE landings SET covered=2500 WHERE topic=?", [
        Text(later.0),
      ])
      for index in ["at", "number", "digits"] {
        tx.execute("DROP INDEX landings_\{index}", [])
      }
      repair_coverage(tx, part="landings_digits")
      judge_landings(tx, "m")
      assert_eq(
        covered_landings(tx),
        covered.map_or([], at => [(later.0, at)]),
        msg="case \{i}",
      )
    })
  }
}

///|
async test "a reconsideration whose source was last read in part is not due and says so, paced or overdue; a measured anomaly still goes before it, and any other wake stays due" {
  // (what holds, its due ms, whether the question is withheld)
  for
    case in [
      ("", 2900000L, true),
      ("", 3100000L, true),
      ("UPDATE following SET retry=0", 2900000L, false),
      (
        "UPDATE enrollment SET chosen=json_set(chosen,'$.key','other')", 2900000L,
        false,
      ),
      ("UPDATE enrollment SET why='the agent''s check'", 2900000L, false),
    ] {
    let (holds, due, held) = case
    with_store(tx => {
      tx.execute("INSERT INTO store_config VALUES('job_clock_ms','3000000')", [])
      chosen_before(tx, "1000: " + commit_of("app#3"), due)
      tx.execute(
        "INSERT INTO following(id,source,digest,alerts,retry) VALUES('m','app#1',0,0,1)",
        [],
      )
      if holds != "" {
        tx.execute(holds, [])
      }
      let plan = plan_for(tx, "m").unwrap()
      assert_eq(
        (plan.due_ms, plan.unread),
        if held {
          (None, Some("app#1"))
        } else {
          (Some(due), None)
        },
        msg=holds,
      )
      assert_eq(plan.due_reason == unread_why("app#1"), held, msg=holds)
      if held {
        assert_eq(next_due(tx), None)
        tx.execute(
          "INSERT INTO signals(id,kind,key,samples,base,opened,offered,episodes) VALUES('m','latency','rex','[900]',10,5,NULL,1)",
          [],
        )
        select_all(tx)
        assert_eq(plan_for(tx, "m").unwrap().due_ms, Some(3000000L))
        assert_eq(wake_kept(tx).0, Some("measured"))
      }
    })
  }
}
