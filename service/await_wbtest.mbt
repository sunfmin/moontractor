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

///|
test "only the owner's filing notes before anyone wrote are the filing; a word in their shape is kept" {
  let c = (by : String, text : String) => {
    Json::object({ "by": Json::string(by), "text": Json::string(text) })
  }
  let texts = (cs : Array[Json]) => cs.map(x => label(x, "text"))
  let note = c("owner", "distinct from app#7: different subject")
  assert_eq(
    texts(after_filing([note, c("owner", "apart from what it waits for, x")])),
    [],
  )
  // A person's word first ends the filing notes at once.
  assert_eq(texts(after_filing([c("owner", "please look"), note])), [
    "please look", "distinct from app#7: different subject",
  ])
  // Filing words from anyone else are their word.
  assert_eq(texts(after_filing([c("watch", "distinct from app#7: no")])), [
    "distinct from app#7: no",
  ])
  // Only both markers of --distinct-from make a filing note.
  assert_eq(texts(after_filing([c("owner", "distinct from before: redo")])), [
    "distinct from before: redo",
  ])
  assert_eq(texts(after_filing([c("owner", "see app#7 first")])), [
    "see app#7 first",
  ])
}
