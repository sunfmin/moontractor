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
    texts(
      after_filing([note, c("owner", "apart from what it waits for, must: x")]),
    ),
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
  // Every line of a note is whole, as factorium writes it.
  for
    text in [
      "distinct from app#7: other\ndistinct from my-app.x#12: a build: not it", "apart from what it waits for, parallel: its own file",
      "apart from what it waits for, sooner: of use alone", "apart from what it waits for, must: another checkout\nand a release",
    ] {
    assert_eq(texts(after_filing([c("owner", text)])), [], msg=text)
  }
  for
    text in [
      "see app#7 first", "distinct from before: redo", "distinct from yesterday, please check build #12",
      "distinct from build #12: redo", "distinct from app#x: redo", "distinct from app#7, redo",
      "distinct from app#7: ", "distinct from app#7: other\nplease look", "apart from what it waits for, please verify the export",
      "apart from what it waits for, later: redo", "apart from what it waits for, must: ",
      "apart from what it waits for, must be checked",
    ] {
    assert_eq(texts(after_filing([c("owner", text)])), [text])
  }
}

///|
test "a comment read again before one already told is told alone, whatever place the told one then has" {
  let x = "distinct from yesterday, check #12"
  let told = (1, "owner", "and the export")
  let moved_on = (2, "owner", "and the export")
  assert_eq(
    unheard([(1, "owner", x), moved_on], Some(told)),
    ([(1, "owner", x)], Some(0)),
  )
  assert_eq(
    unheard([(1, "owner", x), moved_on, (3, "owner", "more")], Some(told)),
    ([(1, "owner", x), (3, "owner", "more")], Some(0)),
  )
  // Two requests left out: both are new, wherever the told one is found.
  assert_eq(
    unheard(
      [(1, "owner", x), (2, "owner", "y"), (3, "owner", "and the export")],
      Some(told),
    ),
    ([(1, "owner", x), (2, "owner", "y")], Some(0)),
  )
  // Out of the line's room, it is counted.
  assert_eq(
    unheard([(3, "owner", "b"), (4, "owner", "c")], Some((3, "owner", "c"))),
    ([], Some(1)),
  )
  // Told cut, it is the same comment.
  assert_eq(
    unheard(
      [(1, "owner", x), moved_on],
      Some((1, "owner", "and the" + cut_mark)),
    ),
    ([(1, "owner", x)], Some(0)),
  )
  // The same words said once more are a new comment.
  assert_eq(unheard([told, moved_on], Some(told)), ([moved_on], Some(0)))
}
