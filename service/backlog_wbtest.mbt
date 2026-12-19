///|
test "a rewording shares its question's terms, another subject does not" {
  let a = terms("whether status reads the whole history")
  assert_true(alike(a, terms("Does status read all of the history?")))
  assert_false(
    alike(
      terms("whether the parser allocates per call"),
      terms("whether the encoder allocates per call"),
    ),
  )
  assert_false(alike(terms("lead 0"), terms("lead 1")))
  assert_true(
    alike(terms("冷启动是否同样慢"), terms("冷启动是否一样慢")),
  )
  assert_false(alike([], []))
}

///|
test "ranking prefers new evidence, then benefit less cost plus novelty, then the oldest, then the first row" {
  let base : Candidate = {
    source: "agent",
    question: "q",
    why: "",
    said: None,
    problem: "",
    evidence: "",
    value: 1,
    cost: 1,
    renewed: false,
    novel: true,
    seen: 100L,
    serial: 5L,
  }
  let all = [
    { ..base, serial: 6L, },
    { ..base, value: 2, cost: 0, serial: 7L, },
    { ..base, renewed: true, value: 1, cost: 2, serial: 8L, },
    { ..base, seen: 50L, serial: 9L, },
    base,
    { ..base, novel: false, serial: 4L, },
  ]
  all.sort_by((a, b) => b.rank().compare(a.rank()))
  assert_eq(all.map(c => c.serial), [8L, 7L, 9L, 5L, 6L, 4L])
}

///|
test "a report's lead is rated high and its leads are kept to ten, rated as said" {
  let leads = Json::array(
    (0)
    .until(12)
    .map(i => {
      Json::object({
        "question": Json::string("question \{i}"),
        "value": Json::string(if i == 0 { "high" } else { "bogus" }),
        "cost": Json::string(if i == 0 { "low" } else { "" }),
      })
    })
    .collect(),
  )
  let got = proposed({ "lead": "the one lead", "leads": leads }, 7L)
  assert_eq(got.length(), 11)
  assert_eq((got[0].value, got[0].cost), (2, 1))
  assert_eq((got[1].value, got[1].cost), (2, 0))
  assert_eq((got[2].value, got[2].cost), (1, 1))
  assert_eq(proposed({ "lead": "  " }, 7L).length(), 0)
}

///|
test "a fingerprint changes only when a quantity doubles" {
  assert_eq(magnitude(0L), 0)
  assert_eq(magnitude(5L), magnitude(7L))
  assert_true(magnitude(8L) > magnitude(7L))
}

///|
test "why a question won names a problem already named as such" {
  let c : Candidate = {
    source: "agent",
    question: "q",
    why: "",
    said: None,
    problem: "config rereads",
    evidence: "",
    value: 2,
    cost: 0,
    renewed: false,
    novel: false,
    seen: 0L,
    serial: 0L,
  }
  assert_eq(
    reason(c, 3, slowed=false),
    "ranked first of 3: high benefit, low cost to verify, a problem already named",
  )
}

///|
/// Runs `f` on a migrated store in a scratch directory.
async fn with_store(name : String, f : (@db.Tx) -> Unit raise) -> Unit {
  @scratch.with_dir(name, async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    (store.write(dry_run=false, f) catch {
      Failed(m) => fail(m)
      e => raise e
    })
    |> ignore
  })
}

///|
/// A brief of an ongoing validation mandate `id`, waiting, with no criteria.
fn waiting_brief(id : String) -> @core.Brief raise {
  @json.from_json({
    "id": Json::string(id),
    "revision": 1,
    "words": "validate the release",
    "direction": "",
    "outcome": "",
    "scope": "",
    "criteria": [],
    "priority": "normal",
    "mode": "ongoing",
    "order": "validate",
    "status": "waiting",
    "next": "",
    "evidence": [],
    "rounds": 1,
  })
}

///|
async test "a question repeated without new evidence is kept once: an open one neither renewed nor raised past what it was, a told one not raised" {
  with_store("repeat", tx => {
    let c = proposed(
        {
          "leads": [
            {
              "question": "whether status reads the whole history",
              "value": "ordinary",
            },
          ],
        },
        0L,
      )[0]
    let row = () => {
      let r = tx.query(
          "SELECT COUNT(*),MAX(value),MAX(renewed) FROM backlog WHERE id='m'",
          [],
        )[0]
      (r.int(0), r.int(1), r.int(2))
    }
    take(tx, "m", c)
    take(tx, "m", c)
    assert_eq(row(), (1, 1, 0))
    tx.execute("UPDATE backlog SET state='told' WHERE id='m'", [])
    take(tx, "m", { ..c, value: 2, })
    assert_eq(row(), (1, 1, 0))
  })
}

///|
async test "history's growth over a year is asked only after ten rows over an hour" {
  for case in [(60L, false), (7200L, true)] {
    let (span, asked) = case
    with_store("growth", tx => {
      for i in 0..<10 {
        tx.execute(
          "INSERT INTO history(id,key,at,request) VALUES('m',?,?,'a request')",
          [Text("k\{i}"), Int64(span * i.to_int64() / 9L)],
        )
      }
      let keys = grounded_questions(tx, waiting_brief("m")).map(c => c.problem)
      assert_eq(keys.contains("runner:growth"), asked, msg=keys.join(","))
    })
  }
}

///|
async test "bare explore keeps a proactive mandate proactive" {
  with_store("bare", tx => {
    tx.execute(
      "INSERT INTO history(id,key,at,request,brief) VALUES('m','k',0,'r',?)",
      [Text(ToJson::to_json(waiting_brief("m")).stringify())],
    )
    tx.execute(
      "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore) VALUES('m',10,600,1,'wait',0,2)",
      [],
    )
    assert_true(explore(tx, "m", "on") is None)
    assert_eq(
      tx.query("SELECT explore FROM enrollment WHERE id='m'", [])[0].int(0),
      2,
    )
  })
}

///|
async test "a mandate that waits on its await, with no reason kept, is given its best queued question" {
  with_store("select", tx => {
    tx.execute(
      "INSERT INTO history(id,key,at,request,brief) VALUES('m','k',0,'r',?)",
      [Text(ToJson::to_json(waiting_brief("m")).stringify())],
    )
    tx.execute(
      "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore,awaits) VALUES('m',10,600,1,'wait',0,1,'owner')",
      [],
    )
    tx.execute(
      "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound) VALUES('m','s','h','r','b','codex','c',0)",
      [],
    )
    intake(tx, "m", { "lead": "whether status reads the whole history" })
    offer(tx, "m")
    let why = tx.query("SELECT why FROM enrollment WHERE id='m'", [])[0]
    assert_false(why.is_null(0))
    assert_eq(why.text(0), lead_why("whether status reads the whole history"))
  })
}
