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
        comment: Some(("owner", "The fix is in R18.")),
      },
      { link: "app#2", state: Some("closed landed as abc"), comment: None, },
    ],
  )
  assert_true(moved("m", before, Some(before)).is_empty())
  assert_true(
    moved("m", "m app#2 ready", None)
    is [{ link: "app#2", state: Some("ready"), comment: None, }],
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
