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
    product: false,
    seen: 100L,
    serial: 5L,
    research: None,
    architecture: None,
    moved: "",
    unasked: false,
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
  let got = leads_of({ "lead": "the one lead", "leads": leads }, 7L, 1)
  assert_eq(got.length(), 11)
  assert_eq((got[0].value, got[0].cost), (2, 1))
  assert_eq((got[1].value, got[1].cost), (2, 0))
  assert_eq((got[2].value, got[2].cost), (1, 1))
  assert_eq(leads_of({ "lead": "  " }, 7L, 1).length(), 0)
}

///|
test "a fingerprint changes only when a quantity doubles" {
  assert_eq(magnitude(0L), 0)
  assert_eq(magnitude(5L), magnitude(7L))
  assert_true(magnitude(8L) > magnitude(7L))
}

///|
async test "backlog take merges, evicts past capacity and select prioritizes measured over lead over grounded" {
  try {
    let store = migrated()
    defer store.close()
    let raw =
      #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c1"],"order":"validate","priority":"normal","mode":"ongoing","status":"waiting","next":"n","evidence":[],"rounds":0}
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{}',?)",
        [Text(raw)],
      )
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore,awaits,why) VALUES('m',NULL,NULL,1,'explore',0,2,'owner',?)",
        [Text(waiting_await_prefix + "owner")],
      )
      tx.execute(
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,rules) VALUES('m','unix:///s','h','s1','b1','codex','c1',0,'bound',1)",
        [],
      )
      let base : Candidate = {
        source: "agent",
        question: "Does cache miss spike after restart?",
        why: "cold latency",
        said: None,
        problem: "cold-cache",
        evidence: "e1",
        value: 1,
        cost: 1,
        renewed: false,
        novel: true,
        product: false,
        seen: 10L,
        serial: 0L,
        research: None,
        architecture: None,
        moved: "",
        unasked: false,
      }
      queue(tx, "m", base)
      // Same problem merges, elevates value, and moves old evidence into earlier.
      queue(tx, "m", { ..base, value: 2, evidence: "e2", })
      let open = open_questions(tx, "m")
      assert_eq(open.length(), 1)
      assert_eq(open[0].value, 2)
      assert_eq(open[0].evidence, "e2")
      assert_eq(
        tx.query("SELECT earlier FROM backlog WHERE id='m'", [])[0].text(0),
        "e1",
      )
      // Repeating an already-seen evidence does not add a duplicate row.
      queue(tx, "m", { ..base, evidence: "e1", })
      assert_eq(open_questions(tx, "m").length(), 1)
      // Capacity caps open rows at OPEN_KEPT.
      let topics = [
        "parser allocates per line", "encoder flushes too often", "sqlite wal grows unbounded",
        "rex socket stalls briefly", "lsof scans idle descriptors", "journal keeps stale cursors",
        "digest drops long titles", "review terminal leaks focus", "timer wakes before deadline",
        "queue retries duplicate keys", "grant counter drifts low", "worker misses cut marker",
        "briefing sorts wrong rank", "notice stream skips pages", "signal baseline skews high",
      ]
      for i in 0..<topics.length() {
        queue(tx, "m", {
          ..base,
          question: topics[i],
          problem: "p-\{i}",
          evidence: "ev-\{i}",
          value: if i < 2 {
            2
          } else {
            0
          },
        })
      }
      assert_eq(open_questions(tx, "m").length(), OPEN_KEPT)
      // Select picks the highest queued lead when no measured signal is open.
      let plan = plan_for(tx, "m").unwrap()
      select(tx, plan)
      assert_true(chosen_json(tx, "m") is Some({ "source": "agent", .. }))
      // A newly measured anomaly pre-empts a speculative lead wake.
      tx.execute(
        "INSERT INTO signals(id,kind,key,samples,base,opened,offered,episodes) VALUES('m','latency','rex', '[900]',10,5,NULL,1)",
        [],
      )
      select(tx, plan_for(tx, "m").unwrap())
      let chosen = chosen_json(tx, "m")
      assert_true(chosen is Some({ "source": "measured", .. }))
      let info = exploration_of(
        tx,
        "m",
        2,
        0,
        chosen.map(j => j.stringify()),
        0,
        0,
      )
      assert_true(
        info
        is {
          "policy": "proactive",
          "selected": { "source": "measured", .. },
          ..
        },
      )
      // Mark lead told and verify state transitions to 'tried'.
      tx.execute("DELETE FROM signals", [])
      told_question(
        tx,
        "m",
        lead_why("Does cache miss spike after restart?"),
        9,
      )
      assert_eq(
        tx.query(
          "SELECT state FROM backlog WHERE id='m' AND problem='cold-cache'",
          [],
        )[0].text(0),
        "tried",
      )
      // Empty queue under proactive policy grounds a question from missing criteria.
      tx.execute("DELETE FROM backlog", [])
      tx.execute("UPDATE enrollment SET due=NULL,why=? WHERE id='m'", [
        Text(waiting_await_prefix + "owner"),
      ])
      select(tx, plan_for(tx, "m").unwrap())
      assert_true(chosen_json(tx, "m") is Some({ "source": "runner", .. }))
    })
    |> ignore
  } catch {
    @db.Failed(why) => fail(why)
    e => raise e
  }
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
    product: false,
    seen: 0L,
    serial: 0L,
    research: None,
    architecture: None,
    moved: "",
    unasked: false,
  }
  assert_eq(
    reason(c, 3, slowed=false),
    "ranked first of 3: high benefit, low cost to verify, a problem already named",
  )
}

///|
/// Runs `f` on a migrated store of its own.
async fn with_store(f : (@db.Tx) -> Unit raise) -> Unit {
  let store = migrated()
  defer store.close()
  (store.write(dry_run=false, f) catch {
    Failed(m) => fail(m)
    e => raise e
  })
  |> ignore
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
  with_store(tx => {
    let c = leads_of(
        {
          "leads": [
            {
              "question": "whether status reads the whole history",
              "value": "ordinary",
            },
          ],
        },
        0L,
        1,
      )[0]
    let row = () => {
      let r = tx.query(
          "SELECT COUNT(*),MAX(value),MAX(renewed) FROM backlog WHERE id='m'",
          [],
        )[0]
      (r.int(0), r.int(1), r.int(2))
    }
    queue(tx, "m", c)
    queue(tx, "m", c)
    assert_eq(row(), (1, 1, 0))
    tx.execute("UPDATE backlog SET state='told' WHERE id='m'", [])
    queue(tx, "m", { ..c, value: 2, })
    assert_eq(row(), (1, 1, 0))
  })
}

///|
async test "history's growth over a year is asked only after ten rows over an hour" {
  for
    case in [
      (10, 60L, false),
      (9, 3600L, false),
      (10, 3599L, false),
      (10, 3600L, true),
    ] {
    let (rows, span, asked) = case
    with_store(tx => {
      for i in 0..<rows {
        tx.execute("INSERT INTO history(id,key,at,request) VALUES('m',?,?,?)", [
          Text("k\{i}"),
          Int64(span * i.to_int64() / (rows - 1).to_int64()),
          Text("a request".repeat(20)),
        ])
      }
      let keys = grounded_questions(tx, waiting_brief("m")).map(c => c.problem)
      assert_eq(keys.contains("runner:growth"), asked, msg=keys.join(","))
    })
  }
}

///|
/// Mandate `m`'s history: `rows` rows of `(request, brief)`, both JSON
/// where a brief is kept, the first at
/// 0 and the last `span` seconds later.
fn grown(
  tx : @db.Tx,
  rows : Array[(String, String?)],
  span : Int64,
) -> Unit raise {
  for i, row in rows {
    tx.execute(
      "INSERT INTO history(id,key,at,request,brief) VALUES('m',?,?,?,?)",
      [
        Text("k\{i}"),
        Int64(span * i.to_int64() / (rows.length() - 1).to_int64()),
        Text(row.0),
        match row.1 {
          Some(b) => Text(b)
          None => Null
        },
      ],
    )
  }
}

///|
/// The growth question mandate `m`'s history grounds.
fn growth(tx : @db.Tx) -> Candidate raise {
  grounded_questions(tx, waiting_brief("m"))
  .iter()
  .find_first(c => c.problem == "runner:growth")
  .unwrap()
}

///|
/// What `rows` hold, counted in UTF-8 bytes apart from the store.
fn utf8_bytes(rows : Array[(String, String?)]) -> Int64 {
  rows.fold(init=0L, (n, r) => {
    n +
    @utf8.encode(r.0).length().to_int64() +
    @utf8.encode(r.1.unwrap_or("")).length().to_int64()
  })
}

///|
/// One year, in seconds: over it a history's annual projection is its size.
let a_year : Int64 = 365L * 86400L

///|
async test "history's growth counts UTF-8 bytes: Chinese, emoji and combining characters weigh more than ASCII of as many characters" {
  // 中 3 bytes, 😀 4, e and its combining acute 1 + 2: 10 bytes in 4
  // characters, against 4 bytes of ASCII.
  let mixed = "中😀e\u{301}"
  let ascii = "abcd"
  for text in [ascii, mixed] {
    let rows : Array[(String, String?)] = [("", None)]
    for _ in 0..<8 {
      rows.push(
        (
          Json::string(text.repeat(32768)).stringify(),
          Some(Json::string(text.repeat(8192)).stringify()),
        ),
      )
    }
    rows.push((Json::string(text.repeat(32768)).stringify(), None))
    let bytes = utf8_bytes(rows)
    with_store(tx => {
      grown(tx, rows, a_year)
      let c = growth(tx)
      assert_eq(c.evidence, "2^\{magnitude(bytes)} bytes a year")
      assert_true(
        c.question.contains("grew to \{bytes / 1024L} KB in 8760 h"),
        msg=c.question,
      )
      assert_true(c.question.contains("about \{bytes / 1048576L} MB"))
    })
  }
  assert_eq(utf8_bytes([(mixed.repeat(4096), None)]), 40960L)
}

///|
async test "a year's growth changes its band only when its UTF-8 bytes reach the next power of two" {
  // Nine rows of 10 bytes in 4 characters each, then ASCII and an empty
  // brief to the total.
  for case in [(-1L, 21), (0L, 22), (1L, 22)] {
    let (off, band) = case
    let rows : Array[(String, String?)] = Array::make(
      9,
      ("中😀e\u{301}", None),
    )
    rows.push(
      (
        Json::string("x".repeat((2097152L + off - 94L).to_int())).stringify(),
        Some("{}"),
      ),
    )
    assert_eq(utf8_bytes(rows), 2097152L + off)
    with_store(tx => {
      grown(tx, rows, a_year)
      assert_eq(growth(tx).evidence, "2^\{band} bytes a year")
    })
  }
}

///|
async test "a history a year of which is under one MiB grounds no question of its own, so a reconsideration goes at once; from one MiB on each band is asked once, first" {
  // Nine rows of 10 bytes in 4 characters each, then ASCII to the total: the
  // bytes over the hours, and the band told of them.
  for
    case in [
      (8537, 500L, None),
      (131071, 1095L, None),
      (131072, 1095L, Some(21)),
      (131073, 1095L, Some(21)),
      (1310720, 1095L, Some(24)),
    ] {
    let (bytes, hours, band) = case
    with_store(tx => {
      optimized(tx)
      seen_landed(tx, "m", "app#7", "96ed321c7cc8", 2000L)
      tell_grounded(tx, "m")
      let rest = tx.query(
        "SELECT SUM(octet_length(request)+octet_length(brief)) FROM history",
        [],
      )[0].int(0)
      for i in 1..<=9 {
        let request = if i < 9 {
          "中😀e\u{301}"
        } else {
          "x".repeat(bytes - rest - 80)
        }
        tx.execute("INSERT INTO history(id,key,at,request) VALUES('m',?,?,?)", [
          Text("k\{i}"),
          Int64(1000L + hours * 3600L * i.to_int64() / 9L),
          Text(request),
        ])
      }
      let next = () => {
        fresh_questions(tx, waiting_brief("m"))
        .iter()
        .find_first(c => c.problem is ("runner:growth" | "runner:reconsider"))
        .map(c => (c.problem, c))
      }
      if band is Some(b) {
        guard next() is Some(("runner:growth", c)) else {
          fail("\{bytes} bytes: no growth question first")
        }
        assert_eq(c.evidence, "2^\{b} bytes a year")
        tell(tx, "m", c)
      }
      guard next() is Some(("runner:reconsider", c)) else {
        fail("\{bytes} bytes: no reconsideration next")
      }
      tell(tx, "m", c)
      assert_true(next() is None)
    })
  }
}

///|
async test "counting bytes corrects a growth question told on characters once, and replays none whose band it keeps" {
  // 1200020 characters, band 2^21 when characters were counted: 3000020
  // bytes, band 2^22, for the mixed one, the same band for ASCII.
  for case in [("中😀e\u{301}", true), ("abcd", false)] {
    let (text, corrected) = case
    with_store(tx => {
      let rows : Array[(String, String?)] = Array::make(
        10,
        (Json::string(text.repeat(30000)).stringify(), None),
      )
      grown(tx, rows, a_year)
      tx.execute(
        "UPDATE history SET brief=? WHERE seq=(SELECT MAX(seq) FROM history)",
        [Text(ToJson::to_json(waiting_brief("m")).stringify())],
      )
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore,awaits,why) VALUES('m',10,600,1,'wait',0,2,'owner',?)",
        [Text(waiting_await_prefix + "owner")],
      )
      tx.execute(
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound) VALUES('m','s','h','r','b','codex','c',0)",
        [],
      )
      tx.execute(
        "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,told,turn) VALUES('m','runner','q','','runner:growth','2^21 bytes a year','',1,1,'tried',0,0,1)",
        [],
      )
      let chosen = () => {
        match chosen_json(tx, "m") {
          Some({ "key": String(k), "evidence": String(e), .. }) => Some((k, e))
          _ => None
        }
      }
      // Pending, its wait is kept and nothing is chosen.
      tx.execute("UPDATE enrollment SET pending='turn' WHERE id='m'", [])
      offer(tx, "m")
      assert_eq(chosen(), None)
      tx.execute("UPDATE enrollment SET pending=NULL WHERE id='m'", [])
      offer(tx, "m")
      if !corrected {
        assert_false(chosen() is Some(("runner:growth", _)))
        return
      }
      assert_eq(chosen(), Some(("runner:growth", "2^22 bytes a year")))
      let why = tx.query("SELECT why FROM enrollment WHERE id='m'", [])[0].text(
        0,
      )
      told_question(tx, "m", why, 2)
      tx.execute("UPDATE enrollment SET due=NULL,why=? WHERE id='m'", [
        Text(waiting_await_prefix + "owner"),
      ])
      offer(tx, "m")
      assert_false(chosen() is Some(("runner:growth", _)))
    })
  }
}

///|
async test "bare explore keeps a proactive mandate proactive" {
  with_store(tx => {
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
  with_store(tx => {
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
    intake(
      tx,
      waiting_brief("m"),
      1,
      { "lead": "whether status reads the whole history" },
      explores=true,
    )
    |> ignore
    offer(tx, "m")
    let why = tx.query("SELECT why FROM enrollment WHERE id='m'", [])[0]
    assert_false(why.is_null(0))
    assert_eq(why.text(0), lead_why("whether status reads the whole history"))
  })
}

///|
/// A history row of mandate `id`: a request of verb `verb` with the JSON
/// fields `rest`, with a brief kept unless `brief` is false.
fn said(
  verb : String,
  rest : String,
  id~ : String = "m",
  brief~ : Bool = true,
) -> (String, String, Bool) {
  (id, "{\"verb\":\"\{verb}\"\{rest}}", brief)
}

///|
/// A report of `before` to `after` seconds of the kind `timing`, none if empty.
fn timed(
  before : String,
  after : String,
  timing : String,
  id~ : String = "m",
  brief~ : Bool = true,
) -> (String, String, Bool) {
  let kind = if timing == "" { "" } else { ",\"timing\":\"\{timing}\"" }
  said(
    "report",
    ",\"before\":\"\{before}\",\"after\":\"\{after}\"\{kind},\"quality\":\"equal\"",
    id~,
    brief~,
  )
}

///|
async test "measured work is the latest work since the latest steer, a second or more, whatever other kinds, mandates or briefless rows follow, and rows before what decides it are never read" {
  let long = timed("7200", "900", "work")
  let steer = said("steer", "")
  let unrelated = Array::make(55, said("turn", ""))
  let found = Some((7200.0, 900.0, "equal"))
  for
    case in [
      ("no history", [], None),
      ("no match", unrelated, None),
      ("work alone", [long], found),
      ("55 unrelated rows after work", [long, ..unrelated], found),
      ("a trailing steer invalidates earlier work", [long, steer], None),
      ("work after a steer", [steer, long], found),
      (
        "0.021 s supersedes long work",
        [long, timed("0.022", "0.021", "work")],
        None,
      ),
      ("exactly 1 s", [timed("2", "1", "work")], Some((2.0, 1.0, "equal"))),
      ("just under 1 s", [timed("2", "0.999", "work")], None),
      (
        "later planned, simulated, lag and untyped hide no work",
        [
          long,
          timed("1", "5", "planned"),
          timed("1", "5", "simulated"),
          timed("62", "1.5", "lag"),
          timed("1", "5", ""),
        ],
        found,
      ),
      (
        "no brief, no steer nor work",
        [
          long,
          said("steer", "", brief=false),
          timed("1", "0.5", "work", brief=false),
        ],
        found,
      ),
      (
        "another mandate's steer and work",
        [
          long,
          said("steer", "", id="other"),
          timed("1", "0.5", "work", id="other"),
        ],
        found,
      ),
      (
        "another mandate's work only",
        [timed("7200", "900", "work", id="other")],
        None,
      ),
    ] {
    let (name, rows, expected) = case
    // Where a steer or work of `m` decides, a row before it that nothing
    // can parse is never read: read, it would raise.
    let decided = rows
      .iter()
      .any(r => {
        r.0 == "m" &&
        r.2 &&
        (r.1.contains("\"steer\"") || r.1.contains("\"timing\":\"work\""))
      })
    let olds = if decided { [[], [("m", "not json", true)]] } else { [[]] }
    for old in olds {
      with_store(tx => {
        let all = [..old, ..rows]
        for i, row in all {
          tx.execute(
            "INSERT INTO history(id,key,at,request,brief) VALUES(?,?,?,?,?)",
            [
              Text(row.0),
              Text("k\{i}"),
              Int64(i.to_int64()),
              Text(row.1),
              if row.2 {
                Text("{}")
              } else {
                Null
              },
            ],
          )
        }
        assert_eq(
          measured_work(tx, "m").map(w => (w.before, w.after, w.quality)),
          expected,
          msg=name,
        )
      })
    }
  }
}

///|
test "names_word takes a word of two or more characters, bounded on both sides" {
  // One character is never a word: it would match inside any text.
  assert_false(names_word("run a case", "a"))
  assert_true(names_word("ran app bench", "app"))
  assert_true(names_word("app", "app"))
  // Part of a longer name, before or after, is no match.
  assert_false(names_word("apps bench", "app"))
  assert_false(names_word("webapp bench", "app"))
  assert_false(names_word("my-app_x", "app"))
  // "#7" alone, but not in "#70" nor as another checkout's "web#7".
  assert_true(names_word("checked #7 today", "#7"))
  assert_false(names_word("checked #70 today", "#7"))
  assert_false(names_word("checked web#7 today", "#7"))
  // A later occurrence still counts after an earlier part-word one.
  assert_true(names_word("apps then app", "app"))
}

///|
test "a runner question's reason is kept as why it was chosen" {
  let c : Candidate = {
    source: "runner",
    question: "q",
    why: "app#7 landed after its last optimization",
    said: None,
    problem: reconsider_key,
    evidence: "e",
    value: 1,
    cost: 1,
    renewed: false,
    novel: true,
    product: false,
    seen: 0L,
    serial: 0L,
    research: None,
    architecture: None,
    moved: "",
    unasked: false,
  }
  assert_true(
    asking(c, {})
    is { "why": String("app#7 landed after its last optimization"), .. },
  )
  // Without a reason, nothing is said.
  assert_false(asking({ ..c, why: "", }, {}).contains("why"))
}

///|
/// Queue `c`, whatever becomes of it.
fn queue(tx : @db.Tx, id : String, c : Candidate) -> Unit raise {
  take(tx, id, c) |> ignore
}

///|
/// The questions report `json` proposes that the backlog takes.
fn leads_of(json : Json, at : Int64, criteria : Int32) -> Array[Candidate] {
  proposed(json, at, criteria).filter_map(r => {
    match r {
      Ok(c) => Some(c)
      Err(_) => None
    }
  })
}
