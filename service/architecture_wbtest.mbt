///|
/// A lead about `problem`'s architecture, as a report names it.
fn upkeep_lead(
  problem : String,
  evidence : String,
  value~ : Int32,
) -> Candidate {
  {
    ..lead_on(problem, "one home for \{problem}", evidence),
    value,
    architecture: Some("change the rule and run the export test"),
    moved: "",
    unasked: false,
  }
}

///|
/// The question mandate `m`, proactive, is asked next.
fn asked_next(tx : @db.Tx) -> String? raise {
  next_question(
    tx,
    waiting_brief("m"),
    open_questions(tx, "m"),
    proactive=true,
    slowed=false,
  ).map(q => q.0.question)
}

///|
test "an architecture lead without its problem, cost, evidence or check is dropped, whatever its rating" {
  let whole : Map[String, Json] = {
    "question": "give the rounding rule one home",
    "kind": "architecture",
    "problem": "rounding rule",
    "why": "a new currency is three edits",
    "evidence": "csv, json and pdf each round",
    "verify": "add a currency in one place",
    "value": "high",
  }
  let kept = (lead : Map[String, Json]) => {
    leads_of({ "leads": Json::array([Json::object(lead)]) }, 0L, 1)
  }
  assert_eq(kept(whole).map(c => (c.architecture, c.value)), [
    (Some("add a currency in one place"), 2),
  ])
  for missing in ["problem", "why", "evidence", "verify"] {
    let lead = whole.copy()
    lead[missing] = " "
    assert_eq(kept(lead).length(), 0, msg=missing)
  }
}

///|
async test "an ordinary architecture lead is never asked alone and hides no other question; a high one is asked only after every other, queued or grounded" {
  with_store(tx => {
    let grounded = asked_next(tx)
    queue(tx, "m", upkeep_lead("rounding rule", "three copies", value=1))
    assert_eq(asked_next(tx), grounded)
    tell_grounded(tx, "m")
    assert_eq(asked_next(tx), None)
    queue(tx, "m", upkeep_lead("clock seam", "no test sets the hour", value=2))
    assert_eq(asked_next(tx), Some("one home for clock seam"))
    let plain = lead_on("slow status", "is the socket reopened", "9 sockets")
    queue(tx, "m", { ..plain, cost: 2, })
    assert_eq(asked_next(tx), Some("is the socket reopened"))
  })
  // One the mandate's own evidence grounds goes before it too.
  with_store(tx => {
    for i in 0..<10 {
      tx.execute("INSERT INTO history(id,key,at,request) VALUES('m',?,?,?)", [
        Text("k\{i}"),
        Int64(i.to_int64() * 400L),
        Text("a request".repeat(20)),
      ])
    }
    queue(tx, "m", upkeep_lead("clock seam", "no test sets the hour", value=2))
    let first = asked_next(tx)
    assert_true(first is Some(q) && !q.contains("clock seam"))
    tell_grounded(tx, "m")
    assert_eq(asked_next(tx), Some("one home for clock seam"))
  })
}

///|
async test "a full backlog drops an architecture lead before any other question, however either is rated" {
  with_store(tx => {
    queue(tx, "m", upkeep_lead("clock seam", "no test sets the hour", value=2))
    let topics = [
      "parser", "encoder", "journal", "socket", "digest", "terminal", "timer", "queue",
      "grant", "worker", "briefing", "notice",
    ]
    for t in topics {
      queue(tx, "m", { ..lead_on(t, "whether \{t} stalls", t), cost: 2, })
    }
    let open = open_questions(tx, "m")
    assert_eq(open.length(), OPEN_KEPT)
    assert_true(open.all(c => c.architecture is None))
  })
}

///|
async test "an architecture lead comes back only on materially new evidence: not reworded, counted again or rated higher" {
  with_store(tx => {
    let seen = "csv.py json.py and pdf.py each round half up, touched 12 times"
    let lead = upkeep_lead("rounding rule", seen, value=1)
    let row = () => {
      let r = tx.query(
          "SELECT state,value,architecture IS NOT NULL FROM backlog",
          [],
        )[0]
      (r.text(0), r.int(1), r.int(2))
    }
    queue(tx, "m", lead)
    let recounted = "touched 13 times: csv.py, json.py and pdf.py each round half up"
    queue(tx, "m", { ..lead, value: 2, evidence: recounted, })
    assert_eq(row(), ("open", 1, 1))
    tx.execute("UPDATE backlog SET state='shown'", [])
    queue(tx, "m", { ..lead, value: 2, evidence: recounted, })
    assert_eq(row(), ("shown", 1, 1))
    // Asked as an ordinary lead too, a told one stays what it was.
    queue(tx, "m", { ..lead, architecture: None, })
    assert_eq(row(), ("shown", 1, 1))
    let fresh = "adding JPY missed the pdf total: invoice 12 was off by one yen"
    queue(tx, "m", { ..lead, value: 2, evidence: fresh, })
    assert_eq(row(), ("open", 2, 1))
    // Queued, it goes as an ordinary lead once it is asked as one.
    queue(tx, "m", { ..lead, architecture: None, })
    assert_eq(row(), ("open", 2, 0))
    queue(tx, "m", lead)
    assert_eq(row(), ("open", 2, 0))
  })
}
