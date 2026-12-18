///|
test "only a person's or the watch's comment, or a worker's decision, is material" {
  let c = (by : String, text : String) => {
    Json::object({ "by": Json::string(by), "text": Json::string(text) })
  }
  assert_true(material_comment(c("owner", "please check the cut")))
  assert_true(material_comment(c("watch", "answered: go ahead")))
  assert_false(material_comment(c("factorium", "review-growth: 16.2")))
  assert_false(material_comment(c("worker w1", "Reproduced; working on it")))
  assert_true(
    material_comment(
      Json::object({
        "by": "worker w1",
        "text": "Decided: keep it",
        "decided": Json::object({}),
      }),
    ),
  )
  assert_false(material_comment(c("owner", "x\nmoontractor-action: 12")))
  assert_true(routine("landing") && routine("parked"))
  assert_false(routine("waiting_for_human") || routine("closed"))
}

///|
test "an installed await is met at its version, and a --version with no dotted version is never met" {
  assert_eq(installed("installed:tool>=1.2"), Some(("tool", false, [1, 2])))
  assert_eq(installed("installed:tool>1.2"), Some(("tool", true, [1, 2])))
  assert_eq(installed("installed:../tool>=1"), None)
  assert_eq(installed("installed:tool>=1.x"), None)
  assert_eq(printed_version("tool v1.2.0 (abc)"), Some([1, 2, 0]))
  assert_eq(printed_version("tool built today"), None)
  assert_true(reaches([1, 2, 0], [1, 2], false))
  assert_false(reaches([1, 2, 0], [1, 2], true))
  assert_true(reaches([1, 10], [1, 9, 9], true))
  assert_false(reaches([1, 1, 9], [1, 2], false))
}
