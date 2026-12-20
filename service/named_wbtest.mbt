///|
test "the issues a text names: its own checkout's as written, a bare number of the home checkout, each once, and words that are none left out" {
  let text = "Follow #578, then 跟进app.x#2，(#3) and #578. Done.#4 -#5 C# #0 #12345678901 x#"
  assert_eq(issues_in(text, Some("tide")), [
    "tide#578", "app.x#2", "tide#3", "tide#4",
  ])
  assert_eq(issues_in(text, None), ["app.x#2"])
}
