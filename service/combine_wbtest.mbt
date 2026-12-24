///|
/// A lead about `problem`, as a report names it.
fn lead_on(problem : String, question : String, evidence : String) -> Candidate {
  {
    source: "agent",
    question,
    why: "",
    said: None,
    problem,
    evidence,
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
}

///|
test "a step works on a problem it names side by side or goes on with, never one its waiting report only happened to name" {
  let next = "Reproduce the Slow Status on a copy"
  assert_true(works_on(next, None, "slow status"))
  assert_false(works_on(next, None, "status slow"))
  assert_false(works_on(next, None, "slow stat"))
  // One word is too common to tie work by.
  assert_false(works_on(next, None, "status"))
  assert_true(names_problem("先复现状态变慢的问题", "状态变慢"))
  let last = (status : String, resolved : Bool) => {
    Json::object({
      "problem": "cold cache",
      "next": Json::string(next),
      "status": Json::string(status),
      "resolved": Json::boolean(resolved),
    })
  }
  assert_true(works_on(next, Some(last("ready", false)), "cold cache"))
  assert_false(works_on(next, Some(last("ready", true)), "cold cache"))
  assert_false(works_on(next, Some(last("waiting", false)), "cold cache"))
  assert_false(
    works_on("Another step", Some(last("ready", false)), "cold cache"),
  )
}

///|
test "only leads that name the same problem go together: no research, no unnamed one, none on another problem" {
  let c = { ..lead_on("p q", "one", "a"), serial: 1L, }
  let open = [
    c,
    { ..c, serial: 2L, },
    { ..c, serial: 3L, research: Some({}), },
    { ..c, serial: 4L, problem: "", },
    { ..c, serial: 5L, problem: "other", },
    { ..c, serial: 6L, source: "research", },
  ]
  assert_eq(beside(open, c).map(o => o.serial), [2L])
  assert_eq(beside(open, open[2]).length(), 0)
  assert_eq(beside(open, open[3]).length(), 0)
}

///|
async test "another question about a queued problem is kept beside it; once one was told, only new evidence adds one, and one left unanswered takes it in where it stands" {
  with_store(tx => {
    let count = () => open_questions(tx, "m").length()
    let first = lead_on("slow status", "whether history is read whole", "")
    let second = lead_on("slow status", "does the parser run per plan", "")
    queue(tx, "m", first)
    queue(tx, "m", second)
    queue(tx, "m", { ..second, question: "does the parser run each plan", })
    assert_eq(count(), 2)
    // One that asks for research cannot share a turn: merged, as ever.
    queue(tx, "m", {
      ..first,
      question: "how do others page theirs",
      research: Some({}),
    })
    assert_eq(count(), 2)
    tx.execute("UPDATE backlog SET state='shown'", [])
    // Reworded or another, on nothing new: told is told.
    queue(tx, "m", first)
    queue(tx, "m", { ..first, question: "is the socket reopened", })
    assert_eq(count(), 0)
    queue(tx, "m", { ..first, evidence: "40 MB read", })
    assert_eq(
      tx
      .query("SELECT state,evidence,renewed FROM backlog ORDER BY serial", [])
      .map(r => (r.text(0), r.text(1), r.int(2))),
      [("open", "40 MB read", 1), ("shown", "", 0)],
    )
    queue(tx, "m", {
      ..first,
      question: "is the socket reopened",
      evidence: "9 sockets",
    })
    assert_eq(count(), 2)
  })
}

///|
async test "a report settles only its own mandate's questions, by number, each once and on a fact of its own" {
  with_store(tx => {
    queue(tx, "m", lead_on("p q", "whether history is read whole", "a"))
    queue(tx, "other", lead_on("p q", "whether history is read whole", "a"))
    let given = (entries : Json) => {
      answers(tx, "m", Json::object({ "answered": entries }))
    }
    let refused = (entries : Json, why : String) => {
      match given(entries) {
        Err(said) => assert_true(said.contains(why), msg=said)
        Ok(_) => fail("taken: " + entries.stringify())
      }
    }
    refused([], "nonempty list")
    refused("all", "nonempty list")
    refused([{ "number": 1 }], "no number or no fact")
    refused([{ "number": 1, "fact": " " }], "no number or no fact")
    refused([{ "number": 2, "fact": "f" }], "no question 2")
    refused([{ "number": 1.5, "fact": "f" }], "no question 1.5")
    refused(
      [{ "number": 1, "fact": "f" }, { "number": 1, "fact": "g" }],
      "listed twice",
    )
    refused(
      [{ "number": 1, "fact": "f" }, { "number": 9, "fact": "f" }],
      "share one fact",
    )
    assert_true(answers(tx, "m", {}) is Ok(none) && none.is_empty())
    guard given([{ "number": 1, "fact": "f" }]) is Ok(one) else {
      fail("refused")
    }
    settle_answered(tx, one)
    assert_eq(open_questions(tx, "m").length(), 0)
    assert_eq(open_questions(tx, "other").length(), 1)
    let shown : Map[String, Json] = Map([])
    show_unanswered(tx, "m", shown)
    assert_true(shown.is_empty())
  })
}

///|
test "a message names three questions and says how many more the details hold, in the owner's language" {
  let t : Together = {
    problem: "slow status",
    questions: ["one?", "two", "three", "four", "five"].map(q => {
      ..lead_on("slow status", q, "seen in " + q),
      serial: 7L,
    }),
    aside: false,
  }
  let en = t.asked_alone(false)
  assert_true(
    en.contains("5 leads you named") &&
    en.contains(
      "question 7, one (seen in one?); question 7, two (seen in two); question 7, three (seen in three)",
    ) &&
    en.contains("and 2 more in the details"),
    msg=en,
  )
  assert_false(t.on_the_way(false).contains("seen in"))
  let zh = t.asked_alone(true)
  assert_true(zh.contains("5 条线索") && zh.contains("另有 2 个"), msg=zh)
  assert_true(t.on_the_way(true).contains("「slow status」"))
}
