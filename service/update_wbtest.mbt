///|
test "the turn command a conversation is shown names no home directory, and no default store" {
  let env = { "HOME": "/Users/someone" }
  let installed = "/Users/someone/homebrew/bin/moontractor"
  // Found on the PATH: by its name; the default store needs no --db.
  assert_eq(
    spelled(
      installed,
      Some(installed),
      "/Users/someone/.local/share/moontractor/moontractor.db",
      env,
    ),
    "moontractor runner",
  )
  // A dedicated store, and a build off the PATH: from the home.
  assert_eq(
    spelled(installed, None, "/Users/someone/work/a store.db", env),
    "~/homebrew/bin/moontractor --db ~/'work/a store.db' runner",
  )
  // The runner's own MOONTRACTOR_DB is no default the conversation has.
  env["MOONTRACTOR_DB"] = "/tmp/x.db"
  assert_eq(
    spelled(installed, Some(installed), "/tmp/x.db", env),
    "moontractor --db /tmp/x.db runner",
  )
}

///|
test "a linked change is each topic that moved past churn, and each new comment by its author, wherever it is" {
  let before = "m app#1 working — owner: First look.\nm app#2 ready"
  let now = "m app#1 landing — owner: The fix is in R18.\nm app#2 closed landed as abc"
  let topics = moved("m", now, Some(before))
  assert_true(
    topics
    is [
      {
        link: "app#1",
        state: None,
        comments: [("owner", "The fix is in R18.")],
        unshown: 0,
      },
      {
        link: "app#2",
        state: Some("closed landed as abc"),
        comments: [],
        unshown: 0,
      },
    ],
  )
  assert_true(moved("m", before, Some(before)).is_empty())
  assert_true(
    moved("m", "m app#2 ready", None)
    is [{ link: "app#2", state: Some("ready"), comments: [], unshown: 0, }],
  )
  assert_eq(spoken(true, 900L), "15 分钟")
  assert_eq(spoken(false, 3600L), "1 hour")
  assert_eq(spoken(false, 172800L), "2 days")
  assert_eq(sentence(true, "已装好"), "已装好。")
  assert_eq(sentence(false, "done."), "done.")
  assert_eq(sentence(false, "done"), "done.")
  assert_eq(quote(true, "R18"), "「R18」")
  assert_eq(quote(false, "R18"), "“R18”")
}

///|
test "the runner invoked by a bare name is the one on the PATH, a path is made absolute" {
  assert_eq(invoked("moontractor"), "moontractor")
  assert_eq(invoked("/opt/bin/moontractor"), "/opt/bin/moontractor")
  assert_true(invoked("./moontractor").has_suffix("/moontractor"))
  assert_true(invoked("./moontractor").has_prefix("/"))
}

///|
test "every comment a topic gained since the conversation's last update is told, in order, and those not shown are counted" {
  let said = [
    ("owner", "one"),
    ("owner", "two — and more"),
    ("felix", "three\nlines"),
    ("owner", "four"),
  ]
  let line = (n : Int32) => "m app#1 working" + noted(said[:n].to_owned(), 600)
  assert_eq(
    line(4),
    "m app#1 working — #2 owner: two — and more — #3 felix: three lines — #4 owner: four",
  )
  // Two comments in one wake: both, in order.
  assert_true(
    moved("m", line(3), Some(line(1)))
    is [
      {
        comments: [("owner", "two — and more"), ("felix", "three lines")],
        unshown: 0,
        ..
      },
    ],
  )
  // Four since the last update, three shown: the first is counted.
  assert_true(
    moved("m", line(4), Some("m app#1 working"))
    is [{ comments: [_, _, ("owner", "four")], unshown: 1, .. }],
  )
  // A line kept before places were: what follows its comment is new.
  assert_true(
    moved("m", line(4), Some("m app#1 working — felix: three lines"))
    is [{ comments: [("owner", "four")], unshown: 0, .. }],
  )
  // Bounded: the newest kept, cut, when nothing else fits.
  let tight = noted(said, 12)
  assert_eq(tight.iter().count(), 12)
  assert_true(tight.has_prefix(" — #4 owner"), msg=tight)
  let told = wrote(false, {
    link: "app#1",
    state: None,
    comments: [("owner", "a"), ("owner", "b"), ("felix", "c")],
    unshown: 2,
  })
  assert_eq(
    told, "the owner wrote on app#1: “a”, “b”, then felix: “c”, 2 earlier comments there not shown here (`factorium issue show app 1`)",
  )
}

///|
test "a line of linked evidence keeps its comments within its room, the head's characters taken from it" {
  // A newer comment that fits ends the line; an older one too long for
  // what is left is dropped, not cut.
  let said = [
    ("owner", "an older comment far too long to fit"),
    ("felix", "ok"),
  ]
  assert_eq(noted(said, 20), " — #2 felix: ok")
  // No room for a cut: nothing.
  assert_eq(noted(said, 1), "")
  // The head counts against the line's room: the comment is cut to fit.
  let head = String::make(590, 'x')
  let line = linked_line(head, [("owner", "hello there")])
  assert_eq(line.iter().count(), line_room)
  assert_true(line.has_suffix("…"), msg=line)
}

///|
test "a comment on a line kept before places were, the first the conversation hears of, counts none unshown" {
  assert_eq(unheard([(0, "felix", "hi")], None), ([(0, "felix", "hi")], 0))
  assert_eq(unheard([(3, "felix", "hi")], None), ([(3, "felix", "hi")], 2))
}
