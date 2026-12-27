///|
test "linked evidence keeps whole lines within its room, a topic's newest before its oldest, and names what it leaves out" {
  let line = (n : Int32, size : Int32) => {
    let head = "m app#\{n} "
    head + String::make(size - head.length(), '事')
  }
  let topics = (last : Int32) => {
    let all = Map([])
    for n in 1..<=6 {
      all["app#\{n}"] = [line(n, if n == 6 { last } else { 599 })]
    }
    all
  }
  // Five lines of 599 and their line ends are 3000: 599 more just fit.
  let fits = within_room(topics(599))
  assert_eq(fits.iter().count(), evidence_room - 1)
  assert_eq(whole_lines(fits).1, true)
  let over = within_room(topics(600))
  assert_true(over.iter().count() < evidence_room)
  let (kept, whole) = whole_lines(over)
  assert_false(whole)
  assert_eq(kept, [1, 2, 3, 4, 5].map(n => line(n, 599)))
  assert_true(
    over.has_suffix(
      "part: app#6; `moontractor briefing show` reads current evidence]",
    ),
    msg=over,
  )
  // A topic that moved seven times loses its oldest states, and says so.
  let states = [1, 2, 3, 4, 5, 6, 7].map(n => line(n, 599))
  let moving = within_room({ "app#1": states })
  assert_eq(whole_lines(moving).0, states[2:].to_owned())
  assert_true(moving.contains("part: app#1;"), msg=moving)
  // Too many to name: some, and how many more.
  let many = Map([])
  for n in 1..<=100 {
    many["warehouse#\{n}"] = [line(n, 599)]
  }
  let named = within_room(many)
  assert_true(named.iter().count() < evidence_room)
  assert_true(named.contains(" more; `moontractor"), msg=named)
}

///|
test "an older build's cut leaves its last line out unless its comments had begun" {
  let cut = (last : String) => {
    let first = "m app#1 " + String::make(3600 - 9 - last.length(), 'x')
    whole_lines(first + "\n" + last).0.length()
  }
  assert_eq(cut("m app#10"), 1)
  assert_eq(cut("m app#100 finished in tracker lan"), 1)
  assert_eq(
    cut("m app#100 finished in tracker landed as abc — #1 owner: he"),
    2,
  )
  // The lines last shown, of several turns, are whole however long.
  let shown = "m app#1 " + String::make(3600, 'x') + "\nm app#2 closed"
  assert_true(moved("m", "m app#2 closed", Some(shown)).is_empty())
}
