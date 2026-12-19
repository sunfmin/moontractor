///|
test "an ask, a stuck or a trouble that stays what it was gains nothing" {
  let asking = action_of(ask="approve the cut", done=false)
  assert_false(gained(asking, asking, progress=true))
  assert_true(gained(Json::null(), asking, progress=true))
  assert_false(gained(asking, action_of(done=false), progress=true))
}
