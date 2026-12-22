///|
test "a public query carries nothing private: no path, key, address, private host, reference, long identifier, distinctive id or four words of the mandate's own" {
  let own = ["Validate the release across the three clients", "Cold start"]
  for
    canary in [
      ("grouping in /Users/felix/app/notify.rs", "a local path"),
      ("config ~/Library/app", "a local path"),
      (
        "token ghp_abcdefghijklmnopqrstuvwxyz0123 alerts", "something like a key or token",
      ),
      ("alerts for felix@example.com", "an address"),
      ("dashboard at localhost:8080", "a private host"),
      ("why fixes#12 regressed", "an issue or terminal reference"),
      ("rex block:4f2a output", "an issue or terminal reference"),
      ("run 9f86d081884c7d659a2feaa0 failed", "a long identifier"),
      ("history of release-2026 alerts", "the mandate's id"),
      ("how to validate the release across clients", "the mandate's own words"),
    ] {
    assert_eq(private_in(canary.0, "release-2026", own), Some(canary.1))
  }
  // Public concepts pass, the mandate's short words among them.
  for
    query in [
      "alert grouping burst", "notification batching latency", "cold start cache",
      "validate a release",
    ] {
    assert_eq(private_in(query, "release-2026", own), None)
  }
  // A plain id is a word like any other: only a distinctive one is its own.
  assert_eq(private_in("database index compaction", "index", []), None)
}

///|
async test "a mandate keeps at most 60 conclusions, superseded ones going first, a retried turn's once, and another mandate's apart" {
  @scratch.with_dir("research", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    let asked = (thread : String) => {
      question: "how others solved \{thread}",
      problem: thread,
      thread,
      decides: "",
      decides_zh: "",
      evidence: "",
      experiment: None,
    }
    let record : Json = { "decision": "rejected", "reason": "does not fit" }
    store.write(dry_run=false, tx => {
      // Thread "a" concluded 10 times, 9 of them superseded; 55 others.
      for turn in 1..<=10 {
        keep_conclusion(tx, "m", turn, asked("a"), record) |> ignore
      }
      // A retried answer of the same turn is kept once.
      keep_conclusion(tx, "m", 10, asked("a"), record) |> ignore
      for turn in 11..<=65 {
        keep_conclusion(tx, "m", turn, asked("t\{turn}"), record) |> ignore
      }
      keep_conclusion(tx, "other", 1, asked("a"), record) |> ignore
      let count = (sql : String) => tx.query(sql, [])[0].int(0)
      assert_eq(count("SELECT COUNT(*) FROM research WHERE id='m'"), 60)
      // Every thread's current conclusion is kept: 5 superseded went.
      assert_eq(
        count(
          "SELECT COUNT(*) FROM research WHERE id='m' AND superseded IS NULL",
        ),
        56,
      )
      assert_eq(count("SELECT COUNT(*) FROM research WHERE id='other'"), 1)
    })
    |> ignore
  })
}

///|
test "a source link may point at a public section, and carries nothing private, in its fragment or anywhere else" {
  let page = "https://v1-36.docs.kubernetes.io/docs/reference/using-api/api-concepts/"
  // The page and a section of it: the citation kept to the exact anchor.
  for url in [page, page + "#streaming-lists", page + "#Section_2.1"] {
    assert_eq(source_link(url, "release-2026"), None)
  }
  for
    canary in [
      ("ftp://example.org/alerts", "it is not an http(s) link"),
      ("https://example.org/alert grouping", "it is not an http(s) link"),
      ("https://example.org/" + "a".repeat(300), "it is not an http(s) link"),
      ("https://localhost:8080/alerts#grouping", "a private host"),
      ("https://felix@example.org/alerts", "an address"),
      (
        "https://example.org/search?q=ghp_abcdefghijklmnopqrstuvwxyz0123", "something like a key or token",
      ),
      (page + "#12", "an issue or terminal reference"),
      (page + "#thread-a", "an issue or terminal reference"),
      (page + "#block:4f2a", "a section anchor that is not one"),
      (page + "#lists#12", "a section anchor that is not one"),
      (page + "#", "a section anchor that is not one"),
      (page + "#/Users/felix/app", "a section anchor that is not one"),
      (page + "#9f86d081884c7d659a2feaa0", "a long identifier"),
      (page + "#release-2026", "the mandate's id"),
    ] {
    assert_eq(
      source_link(canary.0, "release-2026"),
      Some(canary.1),
      msg=canary.0,
    )
  }
}

///|
async test "conclusion, research_set, research_details, concluded and research_read enforce ADR 0029" {
  let ask : Asked = {
    question: "How do others bound log growth?",
    problem: "log-growth",
    thread: "log-growth",
    decides: "whether to compact",
    decides_zh: "是否压缩",
    evidence: "e1",
    experiment: None,
  }
  let valid_src : Json = {
    "url": "https://example.org/notes",
    "published": "2026-01",
    "claim": "compaction caps WAL size",
    "bearing": "supports",
    "basis": "documented",
  }
  let exp : Json = {
    "hypothesis": "compacting halves disk",
    "counterexample": "readers stay consistent",
    "guard": "latency stays within 5%",
  }
  // Core refusal rules on research reports.
  assert_true(conclusion(Json::null(), ask, 1, "m-1", []) is Err(_))
  assert_true(
    conclusion({ "decision": "bogus", "reason": "r" }, ask, 1, "m-1", [])
    is Err(_),
  )
  assert_true(
    conclusion(
      {
        "decision": "accepted",
        "reason": "r",
        "access": "local",
        "unknowns": "u",
      },
      ask,
      1,
      "m-1",
      [],
    )
    is Err(_),
  )
  assert_true(
    conclusion(
      {
        "decision": "rejected",
        "reason": "r",
        "access": "local",
        "unknowns": "u",
      },
      ask,
      1,
      "m-1",
      [],
    )
    is Err(_),
  )
  assert_true(
    conclusion(
      {
        "decision": "experiment",
        "reason": "worth trying",
        "access": "public",
        "queries": ["log compaction"],
        "sources": [valid_src],
        "experiment": exp,
      },
      ask,
      0,
      "m-1",
      [],
    )
    is Err(_),
  )
  assert_true(
    conclusion(
      {
        "decision": "experiment",
        "reason": "worth trying",
        "access": "public",
        "queries": ["log compaction /Users/alice/secret"],
        "sources": [valid_src],
        "experiment": exp,
      },
      ask,
      1,
      "m-1",
      [],
    )
    is Err(_),
  )
  assert_true(
    conclusion(
      {
        "decision": "experiment",
        "reason": "worth trying",
        "access": "public",
        "queries": ["log compaction"],
        "sources": [
          {
            "url": "https://example.org/irrelevant",
            "published": "2026-01",
            "claim": "unrelated",
            "bearing": "irrelevant",
            "basis": "documented",
          },
        ],
        "experiment": exp,
      },
      ask,
      1,
      "m-1",
      [],
    )
    is Err(_),
  )
  // Valid public experiment research succeeds.
  assert_true(
    conclusion(
      {
        "decision": "experiment",
        "reason": "worth trying",
        "access": "public",
        "queries": ["log compaction"],
        "sources": [valid_src],
        "experiment": exp,
      },
      ask,
      1,
      "m-1",
      [],
    )
    is Ok({ "decision": "experiment", .. }),
  )
  // Experiment turn accepts only matching result outcome.
  let testing : Asked = { ..ask, experiment: Some(exp), }
  assert_true(
    conclusion(
      {
        "decision": "accepted",
        "reason": "measured win",
        "access": "local",
        "result": {
          "outcome": "refuted",
          "before": "10",
          "after": "12",
          "observed": "slower",
        },
      },
      testing,
      1,
      "m-1",
      [],
    )
    is Err(_),
  )
  assert_true(
    conclusion(
      {
        "decision": "accepted",
        "reason": "measured win",
        "access": "local",
        "result": {
          "outcome": "supported",
          "before": "10",
          "after": "4",
          "observed": "halved disk",
        },
      },
      testing,
      1,
      "m-1",
      [],
    )
    is Ok(
      { "decision": "accepted", "result": { "outcome": "supported", .. }, .. },
    ),
  )
  // SQLite state: research_set, research_details, concluded, research_read.
  @scratch.with_dir("research-state", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    store.write(dry_run=false, tx => {
      assert_true(research_set(tx, "m", "bogus") is Some(Refused(..)))
      assert_true(research_set(tx, "m", "local") is Some(Refused(..)))
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore,research) VALUES('m',NULL,NULL,1,'explore',0,2,1)",
        [],
      )
      assert_true(research_set(tx, "m", "local") is None)
      assert_true(
        research_details(tx, "m", ask)
        is { "instructions": String(_), "decides": "whether to compact", .. },
      )
      keep_conclusion(tx, "m", 1, ask, {
        "decision": "rejected",
        "reason": "no fit",
        "reopen_when": "new engine",
      })
      |> ignore
      assert_true(
        concluded(tx, "m", "log-growth", terms(ask.question)) is Some(_),
      )
      assert_true(research_read(tx, "m", None, false) is Handoff(..))
      assert_true(research_read(tx, "m", Some("rejected"), true) is Handoff(..))
      assert_true(research_of(tx, "m", 0) is { "where": "local", .. })
    })
    |> ignore
  })
}

///|
async test "keep_conclusion routes research experiments through take() without self-dropping or exceeding OPEN_KEPT" {
  @scratch.with_dir("research-take", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    let ask : Asked = {
      question: "How do others cut startup latency?",
      problem: "startup",
      thread: "startup",
      decides: "lazy init",
      decides_zh: "惰性初始化",
      evidence: "e1",
      experiment: None,
    }
    let rec : Json = {
      "decision": "experiment",
      "reason": "worth trying",
      "transfers": "lazy load",
      "experiment": {
        "hypothesis": "defer index load",
        "counterexample": "first query correct",
        "guard": "steady latency equal",
      },
    }
    let topics = [
      "parser allocates per line", "encoder flushes too often", "sqlite wal grows unbounded",
      "rex socket stalls briefly", "lsof scans idle descriptors", "journal keeps stale cursors",
      "digest drops long titles", "review terminal leaks focus", "timer wakes before deadline",
      "queue retries duplicate keys", "grant counter drifts low", "worker misses cut marker",
    ]
    store.write(dry_run=false, tx => {
      // Seed the tried research turn sharing problem+evidence plus OPEN_KEPT filler questions.
      tx.execute(
        "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,turn) VALUES('m','agent','startup research','w','startup','e1','startup research',1,1,'tried',0,1)",
        [],
      )
      for i in 0..<topics.length() {
        take(tx, "m", {
          source: "agent",
          question: topics[i],
          why: "w",
          said: None,
          problem: "fill-\{i}",
          evidence: "f-\{i}",
          value: 0,
          cost: 2,
          renewed: false,
          novel: true,
          product: false,
          seen: i.to_int64(),
          serial: 0L,
          research: None,
        })
      }
      assert_eq(open_questions(tx, "m").length(), OPEN_KEPT)
      assert_true(keep_conclusion(tx, "m", 1, ask, rec))
      let open = open_questions(tx, "m")
      assert_eq(open.length(), OPEN_KEPT)
      assert_true(open.iter().any(c => c.source == "research"))
      // Repeating the same experiment on the same evidence does not add a duplicate row.
      assert_true(keep_conclusion(tx, "m", 2, ask, rec))
      assert_eq(
        tx.query(
          "SELECT COUNT(*) FROM backlog WHERE id='m' AND source='research'",
          [],
        )[0].int(0),
        1,
      )
    })
    |> ignore
  })
}
