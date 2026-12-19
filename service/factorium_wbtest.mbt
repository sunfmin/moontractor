///|
test "an ask, a stuck or a trouble that stays what it was gains nothing" {
  let asking = action_of(ask="approve the cut", done=false)
  assert_false(gained(asking, asking, progress=true))
  assert_true(gained(Json::null(), asking, progress=true))
  assert_false(gained(asking, action_of(done=false), progress=true))
}

///|
test "factorium source validators, link helpers and gained transitions" {
  assert_true(positive("1") && positive("42"))
  assert_false(
    positive("") || positive("0") || positive("01") || positive("1a"),
  )
  assert_eq(issue_ref("my-repo.v2#12"), Some(("my-repo.v2", "12")))
  assert_true(
    issue_ref("-bad#1") is None &&
    issue_ref("app#0") is None &&
    issue_ref("app") is None,
  )
  assert_true(
    valid_source("local") && valid_source("goal:7") && valid_source("app#3"),
  )
  assert_false(valid_source("goal:0") || valid_source("bad"))
  assert_eq(wait_link("app", "#4@cut"), "app#4")
  assert_eq(wait_link("app", "other#5@cut"), "other#5")
  assert_eq(wait_link("app", "#9"), "app#9")
  assert_eq(reference({ "issue": "app#2" }), "app#2")
  assert_eq(reference({ "checkout": "app", "number": 3 }), "app#3")
  let one = action_of(people=["hi"], done=false)
  let two = action_of(people=["hi", "more"], done=false)
  assert_true(gained(one, two, progress=false))
  assert_false(gained(two, one, progress=false))
  let wait1 = action_of(blocked=["#1"], done=false)
  let wait2 = action_of(blocked=["#1", "#2"], done=false)
  assert_true(gained(wait1, wait2, progress=false))
  assert_false(gained(wait2, wait1, progress=false))
  let done = action_of(done=true)
  assert_true(gained(action_of(done=false), done, progress=true))
  assert_false(gained(action_of(done=false), done, progress=false))
}
