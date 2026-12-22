///|
test "what people wrote since a read is what came after its count, the newest when one reads otherwise, and none when one is gone" {
  let people = [(1, "owner", "a"), (3, "felix", "b")]
  let kept = (texts : Array[String]) => action_of(people=texts, done=false)
  let now = kept(["a", "b"])
  assert_eq(since_kept(kept(["a"]), now, people), [(3, "felix", "b")])
  assert_eq(since_kept(kept([]), now, people), people)
  assert_eq(since_kept(Json::null(), now, people), people)
  assert_eq(since_kept(now, now, people), [])
  assert_eq(since_kept(kept(["a", "old"]), now, people), [(3, "felix", "b")])
  assert_eq(since_kept(kept(["a", "b", "c"]), now, people), [])
  assert_eq(since_kept(kept(["a"]), kept([]), []), [])
}

///|
test "handled is a list of issues, empty or not, and nothing else" {
  let of = (v : Json) => handled(reported({ "handled": v }))
  assert_true(handled({}) is Ok(None))
  assert_true(of([]) is Ok(Some([])))
  assert_true(of(["app#1", "api#2"]) is Ok(Some(["app#1", "api#2"])))
  for bad in ([["app"], [1], "app#1", { "app#1": true }] : Array[Json]) {
    assert_true(of(bad) is Err(_), msg=bad.stringify())
  }
}

///|
test "a message names at most five issues with open requests and counts the rest" {
  let six = ["a#1", "a#2", "a#3", "a#4", "a#5", "a#6"]
  assert_eq(
    requests_said(false, six[4:].to_owned(), "read"),
    "Requests are still open on a#5, a#6; `read` shows their words.",
  )
  assert_true(
    requests_said(false, six, "read").contains("a#4, a#5 and 1 more;"),
  )
  assert_true(requests_said(true, six, "read").contains("a#5 等 6 处"))
}
