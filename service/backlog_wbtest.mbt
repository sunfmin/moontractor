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
    research: None,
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
