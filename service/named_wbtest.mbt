///|
test "the issues a text names: its own checkout's as written, a bare number of the home checkout, each once, and words that are none left out" {
  let text = "Follow #578, then 跟进app.x#2，(#3) and #578. Done.#4 -#5 C# #0 #12345678901 x#"
  assert_eq(issues_in(text, Some("tide")), [
    "tide#578", "app.x#2", "tide#3", "tide#4",
  ])
  assert_eq(issues_in(text, None), ["app.x#2"])
  // A range names each issue in it, whatever stands between its ends.
  for range in ["Read #5 to #7", "#5-#7", "读tide#5 到 tide#7", "#5–tide#7"] {
    assert_eq(issues_in(range, Some("tide")), ["tide#5", "tide#6", "tide#7"])
  }
  // Not one that runs down, or that names more than a wait would.
  assert_eq(issues_in("#7 to #5", Some("tide")), ["tide#7", "tide#5"])
  assert_eq(issues_in("#1 to #900", Some("tide")), ["tide#1", "tide#900"])
}

///|
test "an await names issues by number or by how the next one's title begins, only of what is followed" {
  let named = (text : String, followed : Bool, goal : Bool) => {
    awaited_of(
      { "status": "waiting", "await": Json::string(text) },
      followed,
      goal~,
    )
    is Ok(Some(_))
  }
  for text in ["app#4", "app#4, next:app:QA trial of v", "each"] {
    assert_true(named(text, true, true), msg=text)
    assert_false(named(text, false, false), msg=text)
  }
  assert_true(named("app#4", true, false))
  assert_false(named("next:app:QA", true, false))
  for text in ["app", "app#4,", "next:app:", "next:a b:QA", "app#4; app#5"] {
    assert_false(named(text, true, true), msg=text)
  }
  let bears : Bears = { awaits: "app#4, next:app:QA Trial", named: ["app#9"], }
  assert_true(bears.on("app#4", "x") && bears.on("app#12", "qa trial of v3"))
  assert_false(bears.on("app#9", "x") || bears.on("api#12", "QA trial of v3"))
}
