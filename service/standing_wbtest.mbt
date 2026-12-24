///|
let ledger : Source = {
  repo: "/repo",
  git_ref: "origin/main",
  file: "trials.jsonl",
  value_field: "total_s - queue_s",
  subject_field: Some("version"),
  time_field: Some("start"),
}

///|
fn say(
  tx : @db.Tx,
  verb : String,
  revision : Int32,
  more : Map[String, Json],
  agent_failed~ : Bool = false,
) -> @core.Brief raise {
  let fields : Map[String, Json] = {
    "command": "mandate",
    "verb": Json::string(verb),
    "id": "m",
    "key": Json::string("k\{revision}"),
  }
  if verb != "finish" {
    fields["next"] = "n"
  }
  if verb != "create" {
    fields["revision"] = ToJson::to_json(revision)
  }
  for name, value in more {
    fields[name] = value
  }
  guard (@json.from_json(Json::object(fields)) : @core.Request) is Mandate(verb) else {
    fail("not a mandate write")
  }
  let answer = append(tx, verb, "m", "k\{revision}", agent_failed~)
  assert_true(answer is Handoff(..), msg=ToJson::to_json(answer).stringify())
  latest(tx, "m", now(tx)).unwrap()
}

///|
/// One write, whose failed assertion fails the test in its own words.
fn kept_write(store : @db.Store, body : (@db.Tx) -> Unit raise) -> Unit raise {
  (store.write(dry_run=false, body) |> ignore) catch {
    @db.Failed(why) => fail(why)
    error => raise error
  }
}

///|
fn clock(tx : @db.Tx, ms : Int64) -> Unit raise {
  tx.execute("INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',?)", [
    Int64(ms),
  ])
}

///|
fn began(tx : @db.Tx) -> @core.Brief raise {
  say(tx, "create", 0, {
    "words": "w",
    "outcome": "o",
    "scope": "s",
    "criterion": ["fast", "sound"],
    "mode": "ongoing",
  })
}

///|
fn pass_of(check : Int32) -> Map[String, Json] {
  {
    "fact": Json::string("passed \{check}"),
    "check": ToJson::to_json(check),
    "validation": "test",
    "reference": "fixture",
    "subject": "0.1.1",
  }
}

///|
async test "over a real ledger row by row, the time getting worse is told once, at its row, with both figures" {
  let store = migrated()
  defer store.close()
  let rows = ledger.rows(trials)
  assert_eq(rows.length(), 136)
  kept_write(store, tx => {
    let b = began(tx)
    let reading : Reading = {
      id: "m",
      criterion: "fast",
      better: "lower",
      unit: Some("s"),
      source: Some(ledger),
      blob: None,
      unread: None,
    }
    let told = []
    for i, row in rows {
      observe_goal(
        tx,
        "m",
        "fast",
        row.mark,
        row.at.unwrap(),
        value=Some(row.value),
        subject=row.subject,
      )
      judge(tx, reading)
      if turnings_said(tx, b, i + 1, false) is Some(text) {
        told.push((row.subject.unwrap(), text))
        told_turnings(tx, "m", i + 1)
      }
    }
    assert_eq(told, [
      (
        "0.1.215", "Criterion 1 of m got worse: the median of its newest 10 is 1967 s (0.1.200 to 0.1.215), against 1090 s at its best (0.1.70 to 0.1.101). Tell the person this first, with its figures, then find why.",
      ),
    ])
  })
}

///|
async test "a criterion verified once and then observed to fail is not told as verified, and is told once" {
  let store = migrated()
  defer store.close()
  kept_write(store, tx => {
    clock(tx, 1000000L)
    began(tx) |> ignore
    say(tx, "report", 1, pass_of(1)) |> ignore
    let b = say(tx, "report", 2, pass_of(2))
    assert_true(
      told_brief(tx, b)
      is {
        "evidence": [
          {
            "check": 1,
            "subject": "0.1.1",
            "age": { "observations_since": 0, "updates_since": 1, .. },
            ..
          },
          { "check": 2, .. },
        ],
        "missing": [],
        ..
      },
    )
    assert_true(turnings_said(tx, b, 1, false) is None)
    let failed : Map[String, Json] = {
      "fact": "ran again",
      "check": 1,
      "failed": "slow on 0.1.2",
      "subject": "0.1.2",
    }
    let b = say(tx, "report", 3, failed, agent_failed=true)
    assert_true(
      told_brief(tx, b)
      is {
        "evidence": [{ "check": 2, .. }],
        "missing": ["fast"],
        "findings": { "failed": "slow on 0.1.2", "failed_age": Object(_), .. },
        ..
      },
    )
    assert_eq(
      turnings_said(tx, b, 9, false),
      Some(
        "Criterion 1 of m was met (0.1.1) and is not now (0.1.2): slow on 0.1.2. Tell the person this first, with its figures, then find why.",
      ),
    )
    assert_true(
      turnings_said(tx, b, 9, true)
      .unwrap()
      .contains("第 1 条标准曾经达到（0.1.1）"),
    )
    told_turnings(tx, "m", 9)
    // Failing again turns nothing; a pass clears the failure that named it.
    let b = say(tx, "report", 4, failed, agent_failed=true)
    assert_true(turnings_said(tx, b, 10, false) is None)
    let b = say(tx, "report", 5, pass_of(1))
    guard told_brief(tx, b)
      is { "findings": Object(findings), "missing": [], .. } else {
      fail("not told")
    }
    assert_false(findings.contains("failed"))
    // Every observation is kept, none replaced.
    assert_eq(
      tx.query("SELECT COUNT(*) FROM observations WHERE criterion='fast'", [])[0].int(
        0,
      ),
      4,
    )
  })
}

///|
async test "what is old is asked about, not told: held it stands, dropped it goes" {
  let store = migrated()
  defer store.close()
  kept_write(store, tx => {
    clock(tx, 1000000L)
    began(tx) |> ignore
    say(tx, "report", 1, {
      "fact": "passed 2",
      "validation": "test",
      "reference": "fixture",
      "hypothesis": "h",
      "failed": "f",
      "check": 2,
    })
    |> ignore
    for i in 0..<10 {
      observe_goal(
        tx,
        "m",
        "fast",
        "row \{i}",
        1000000L + i.to_int64(),
        value=Some(1.0),
        subject=Some("v\{i / 2}"),
      )
    }
    clock(tx, 2000000000L)
    let b = say(tx, "report", 2, { "fact": "looked", "hold": "failed" })
    guard told_brief(tx, b)
      is {
        "evidence": [],
        "findings": Object(findings),
        "to_settle": { "items": [{ "what": "check 2", .. }, h], .. },
        ..
      } else {
      fail(told_brief(tx, b).stringify())
    }
    assert_true(
      h
      is {
        "what": "hypothesis",
        "was": "h",
        "age": { "observations_since": 10, "releases_since": 5, .. },
        ..
      },
    )
    assert_true(findings.contains("failed") && !findings.contains("hypothesis"))
    let b = say(tx, "report", 3, {
      "fact": "looked",
      "drop": "failed, hypothesis, check 2",
    })
    let told = told_brief(tx, b)
    assert_true(told is Object(o) && !o.contains("to_settle"))
    assert_true(told is { "missing": ["fast", "sound"], .. })
  })
}

///|
async test "a pass its criterion was observed after finishes nothing" {
  let store = migrated()
  defer store.close()
  kept_write(store, tx => {
    clock(tx, 1000000L)
    began(tx) |> ignore
    say(tx, "report", 1, pass_of(1)) |> ignore
    say(tx, "report", 2, pass_of(2)) |> ignore
    clock(tx, 2000000L)
    say(tx, "report", 3, { "fact": "timed", "measured": 1, "value": "9" })
    |> ignore
    let finish = append(
      tx,
      Finish(id="m", key="end", revision=4, dry_run=false),
      "m",
      "end",
    )
    assert_true(finish is Refused(faults=[{ code: Unverified, .. }], ..))
    say(tx, "report", 4, pass_of(1)) |> ignore
    say(tx, "finish", 5, {}) |> ignore
  })
}
