///|
/// Synthetic replays of the owner's acceptance trials.
async fn Trial::revision(self : Trial, id : String) -> String {
  guard invoke(self.exe, self.db, ["show", id])
    is { "mandate": { "revision": Number(r, ..), .. }, .. } else {
    fail("no revision")
  }
  r.to_int().to_string()
}

///|
async fn Trial::goal_done(self : Trial, finished : Bool) -> Unit {
  let goal : Json = {
    "goal": 7,
    "of": 2,
    "name": "migration",
    "state": "done",
    "done": [
      { "issue": "app#1", "finished": false },
      { "issue": "api#2", "finished": Json::boolean(finished) },
    ],
  }
  @fs.write_text(self.db + ".goal", goal.stringify())
  @fs.write_text(
    self.db + ".events",
    (
      #|{"changes":[{"kind":"goal","data":{"goal":7}},{"kind":"goal","data":{"goal":7}}],"cursor":"done"}
    ),
  )
}

///|
async test "an interrupted migration writes once and succeeds only after its regression is rechecked" {
  trial(t => {
    t.enroll("migrate", options=["--criterion", "Release is clean"])
    t.link()
    invoke(t.exe, t.db, [
      "report", "migrate", "--key", "wait", "--revision", "1", "--fact", "members under way",
      "--next", "verify landings", "--status", "waiting",
    ])
    |> ignore
    t.briefing(["follow", "migrate", "--source", "goal:7", "--revision", "2"])
    |> ignore
    t.briefing(["tick"]) |> ignore
    t.once("idle") |> ignore
    // The tracker calls the goal done while one member closed unfinished, and the
    // event arrives twice: one turn, and a claim from tracker state is no success.
    t.goal_done(false)
    t.briefing(["tick"]) |> ignore
    t.briefing(["tick"]) |> ignore
    t.reply({
      "fact": "goal 7 done",
      "next": "wait",
      "status": "waiting",
      "finish": true,
    })
    t.once("waiting") |> ignore
    t.once("idle") |> ignore
    let finish = ["finish", "migrate", "--key", "early", "--revision"]
    invoke(t.exe, t.db, [..finish, t.revision("migrate")], exit=21) |> ignore
    // Its delivery is lost after its effect: held, nothing committed, no
    // redispatch.
    t.reply({
      "fact": "members leased from the pool",
      "check": 1,
      "validation": "test",
      "reference": "api#2",
      "next": "check release",
      "status": "ready",
    })
    @fs.write_text(t.db + ".deliver-silent", "")
    t.goal_done(true)
    t.briefing(["tick"]) |> ignore
    t.once("uncertain") |> ignore
    @fs.remove(t.db + ".deliver-silent")
    t.once("idle") |> ignore
    assert_true(
      invoke(t.exe, t.db, ["show", "migrate"])
      is { "mandate": { "evidence": [], .. }, .. },
    )
    // A replacement agent reconciles from the store; its retry writes nothing more.
    let reconcile = [
      "report",
      "migrate",
      "--key",
      "reconcile",
      "--revision",
      t.revision("migrate"),
      "--fact",
      "checked by hand: members leased from the pool",
      "--check",
      "1",
      "--validation",
      "test",
      "--reference",
      "api#2",
      "--next",
      "check release",
    ]
    assert_true(invoke(t.exe, t.db, reconcile) is { "changed": true, .. })
    assert_true(invoke(t.exe, t.db, reconcile) is { "changed": false, .. })
    t.runner(["resolve", "2"]) |> ignore
    // A regression on the second criterion needs another action before success.
    t.reply({
      "fact": "a released simulator kept photos",
      "failed": "release kept state",
      "check": 2,
      "validation": "test",
      "reference": "pool",
      "next": "wait for the pool fix",
      "status": "ready",
      "finish": true,
    })
    t.once("unchanged") |> ignore
    invoke(t.exe, t.db, [..finish, t.revision("migrate")], exit=21) |> ignore
    t.clock(1120000L)
    t.reply({
      "fact": "released simulator came back empty",
      "check": 2,
      "validation": "test",
      "reference": "recheck",
      "next": "done",
      "status": "ready",
      "finish": true,
    })
    t.once("verified") |> ignore
    assert_true(
      invoke(t.exe, t.db, ["show", "migrate"])
      is { "mandate": { "status": "completed", .. }, .. },
    )
    // Four turns reached its conversation; the lost one was never answered.
    assert_eq(t.queued("thread-main").length(), 4)
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n".repeat(3))
    assert_false(@fs.read_text(t.db + ".tracker").contains("moontractor"))
  })
}

///|
async test "contradicting evidence revises a cited belief while its history keeps the prior" {
  with_store(db => {
    let exe = binary()
    invoke(exe, db, create()) |> ignore
    for
      row in [
        ("prior", "1", "Ship B: warm runs favour it", "Measure cold"),
        (
          "revised", "2", "Reversed, ship A: cold.csv:4-15 favours it", "Owner decides",
        ),
      ] {
      let (key, revision, fact, next) = row
      invoke(exe, db, [
        "report", "index", "--key", key, "--revision", revision, "--fact", fact,
        "--reference", "run1.csv:3-8", "--next", next, "--status", "blocked",
      ])
      |> ignore
    }
    assert_true(
      invoke(exe, db, ["show", "index"])
      is {
        "mandate": {
          "status": "blocked",
          "next": "Owner decides",
          "findings": {
            "fact": "Reversed, ship A: cold.csv:4-15 favours it",
            ..
          },
          ..
        },
        ..
      },
    )
    let history = invoke(exe, db, ["history", "index"]).stringify()
    assert_true(history.contains("Ship B: warm runs favour it"), msg=history)
    invoke(exe, db, action("finish", 3, "done"), exit=21) |> ignore
  })
}
