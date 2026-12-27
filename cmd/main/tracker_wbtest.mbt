///|
/// Issue `n` of the stand-in's checkout `fixes`, as the tracker holds it.
async fn Trial::seed(
  self : Trial,
  n : Int32,
  title : String,
  status~ : String = "ready",
) -> Unit {
  let f = "\{self.db}.fixes.\{n}"
  @fs.write_text(f + ".title", title)
  @fs.write_text(f + ".status", status)
  @fs.write_text(f + ".body", "seeded")
}

///|
/// This test's own directory, the origin's, is checkout `name` of
/// the replayed list, by the repository it is a worktree of: the project a
/// mandate made here is in, with nothing set up in Moon Tractor.
async fn Trial::in_project(self : Trial, name~ : String = "fixes") -> Unit {
  let path = @process.run(
      "git",
      ["rev-parse", "--path-format=absolute", "--git-common-dir"],
      stdout=Collect,
    )
    .stdout_text()
    .trim()
    .to_owned()
  let root = path.strip_suffix("/.git").map_or(path, p => p.to_owned())
  let list : Json = [
    { "name": "elsewhere", "path": "/nowhere/elsewhere" },
    { "name": Json::string(name), "path": Json::string(root) },
  ]
  @fs.write_text(self.db + ".checkouts", list.stringify())
}

///|
/// What the stand-in tracker did: one line per issue added or comment made.
async fn Trial::effects(self : Trial) -> String {
  let path = self.db + ".effects.tracker"
  if @fs.exists(path) {
    @fs.read_text(path)
  } else {
    ""
  }
}

///|
/// The runner's answer to `args`, whatever its exit code.
async fn Trial::refused(self : Trial, args : Array[String]) -> Json {
  let (code, out, _) = run(["--db", self.db, "runner", ..args], exe=self.exe)
  assert_true(code != 0, msg=out)
  @json.parse(out)
}

///|
fn opening(
  title~ : String = "Retry loses the cursor on restart",
  fact~ : String = "restart replays from zero",
  next~ : String = "follow the repair",
) -> Json {
  {
    "fact": Json::string(fact),
    "next": Json::string(next),
    "status": "waiting",
    "wake_seconds": 60,
    "tracker": "open",
    "tracker_title": Json::string(title),
    "tracker_seen": "moontractor changes --since 4 printed 0 rows after restart",
    "tracker_do": "keep the cursor across restarts",
    "tracker_check": "a restarted runner answers the rows after 4",
    "tracker_why": "the mandate cannot verify without it",
  }
}

///|
/// The write `t.runner(["status"])` lists first.
async fn Trial::action(self : Trial) -> Json {
  let state = self.runner(["status"])
  guard state is { "actions": [first, ..], .. } else {
    fail("no write: " + state.stringify())
  }
  first
}

///|
async test "with nothing set up, a turn opens one evidence-backed issue in its project's checkout and follows it" {
  trial(t => {
    t.seed(1, "Old work", status="closed")
    t.in_project()
    t.enroll("index")
    t.reply(opening())
    let answer = t.once("waiting")
    assert_true(
      answer
      is {
        "tracker": [{ "status": "done", "checkout": "fixes", "issue": 2, .. }],
        ..
      },
      msg=answer.stringify(),
    )
    let prompt = @fs.read_text(t.db + ".prompt")
    assert_true(prompt.contains("Old work"), msg=prompt)
    assert_true(prompt.contains("tracker_title"))
    assert_true(prompt.contains("\"checkouts\":[\"fixes\"]"), msg=prompt)
    assert_eq(t.effects(), "added 2\n")
    let body = @fs.read_text(t.db + ".fixes.2.body")
    for
      part in [
        "printed 0 rows", "keep the cursor", "answers the rows after 4", "cannot verify",
        "moontractor-action: ", "validates no criterion",
      ] {
      assert_true(body.contains(part), msg=body)
    }
    let state = t.runner(["status"])
    assert_true(
      state is { "origins": [{ "checkout": "fixes", .. }], .. } &&
      !state.stringify().contains("\"grants\""),
      msg=state.stringify(),
    )
    assert_true(
      invoke(t.exe, t.db, ["show", "index"])
      is { "mandate": { "evidence": [], .. }, .. },
    )
    let (_, dump, _) = run(["--db", t.db, "db", "export"], exe=t.exe)
    assert_true(
      @json.parse(dump)
      is {
        "tables": {
          "following": [{ "id": "index", "source": "fixes#2", .. }],
          ..
        },
        ..
      },
      msg=dump,
    )
  })
}

///|
async test "a write kept before a steer, a stop, a disable or a pause is never sent after" {
  trials(["steer", "stop", "disable", "pause"], (t, how) => {
    t.in_project()
    t.enroll("index")
    t.keep("kept", "prepared")
    match how {
      "steer" =>
        invoke(t.exe, t.db, [
          "steer", "index", "--revision", "1", "--key", "k", "--words", "new", "--outcome",
          "new", "--scope", "local", "--criterion", "new", "--next", "new",
        ])
        |> ignore
      "disable" => t.runner(["disable", "index"]) |> ignore
      _ =>
        invoke(t.exe, t.db, [how, "index", "--revision", "1", "--key", "k"])
        |> ignore
    }
    // A pass, whatever it delivers, settles what was kept.
    t.pass() |> ignore
    let kept = t.action()
    assert_true(
      kept is { "key": "kept", "status": "withdrawn", .. },
      msg=how + kept.stringify(),
    )
    assert_eq(t.effects(), "", msg=how)
  })
}

///|
/// A write of `index` to `fixes` as a runner now gone left it, `status`.
fn Trial::keep(self : Trial, key : String, status : String) -> Unit raise {
  self.store.write(dry_run=false, tx => {
    tx.execute(
      "INSERT INTO actions(key,id,turn,checkout,kind,title,body,marker,status,job,runner,prepared) VALUES(?1,'index',0,'fixes','open','Kept by a runner now gone','body','m-'||?1,?2,'gone',0,1)",
      [Text(key), Text(status)],
    )
  })
  |> ignore
}

///|
async test "a lost reply is found by its marker and never sent again" {
  trial(t => {
    t.enroll("index", options=["--mode", "ongoing"])
    t.in_project()
    @fs.write_text(t.db + ".lose", "")
    t.reply(opening())
    assert_true(
      t.once("waiting") is { "tracker": [{ "status": "uncertain", .. }], .. },
    )
    @fs.remove(t.db + ".lose")
    // The next pass reads the tracker first: the marker settles it.
    t.once("idle") |> ignore
    assert_true(
      t.action() is { "status": "done", "issue": 1, .. },
      msg=t.action().stringify(),
    )
    assert_eq(t.effects(), "added 1\n")
    // A comment whose reply is lost and whose effect never landed is held.
    t.clock(1300000L)
    @fs.write_text(t.db + ".lose", "")
    t.reply({
      "fact": "still replays",
      "next": "wait",
      "status": "waiting",
      "wake_seconds": 60,
      "tracker": "comment",
      "tracker_issue": 1,
      "tracker_seen": "second restart replayed again",
      "tracker_why": "the repair is not in yet",
    })
    t.once("waiting") |> ignore
    assert_eq(t.effects(), "added 1\ncommented 1\n")
    @fs.remove(t.db + ".lose")
    @fs.remove(t.db + ".fixes.1.comments")
    t.once("idle") |> ignore
    let held = t.action()
    assert_true(
      held is { "status": "uncertain", "turn": 2, .. },
      msg=held.stringify(),
    )
    t.clock(1900000L)
    t.reply({
      "fact": "again",
      "next": "wait longer",
      "status": "waiting",
      "wake_seconds": 60,
      "tracker": "comment",
      "tracker_issue": 1,
      "tracker_seen": "a third replay",
      "tracker_why": "still broken",
    })
    // Another evidence goes on; the uncertain one is never sent again.
    assert_true(
      t.once("waiting") is { "tracker": [{ "status": "done", .. }], .. },
    )
    assert_eq(t.effects(), "added 1\ncommented 1\ncommented 1\n")
    t.clock(2600000L)
    t.reply({
      "fact": "and again",
      "next": "wait on",
      "status": "waiting",
      "wake_seconds": 60,
      "tracker": "comment",
      "tracker_issue": 1,
      "tracker_seen": "second restart replayed again",
      "tracker_why": "the repair is not in yet",
    })
    assert_true(
      t.once("waiting") is { "tracker": [{ "status": "refused", .. }], .. },
    )
    assert_eq(t.effects(), "added 1\ncommented 1\ncommented 1\n")
    t.runner(["resolve", "2"]) |> ignore
    let resolved = t.runner(["status"])
    assert_true(
      resolved
      is {
        "actions": [
          { "status": "refused", .. },
          { "status": "done", .. },
          { "status": "resolved", .. },
          ..,
        ],
        ..
      },
      msg=resolved.stringify(),
    )
  })
}

///|
async test "a runner killed mid-write is reconciled after restart without a second send" {
  trial(t => {
    t.enroll("index")
    t.in_project()
    t.reply(opening())
    t.answer_due("index")
    @fs.write_text(t.db + ".slow", "")
    let id = queued_id(t.runner(["once"]))
    @async.with_timeout(10000, () => {
      while !t.action_status("sending") {
        @async.sleep(20)
      }
    })
    let store = t.store
    let pid = store.read(tx => {
      tx.query("SELECT runner FROM jobs WHERE id=?", [Text(id)])[0].int(0)
    })
    @process.run("kill", ["-KILL", pid.to_string()]) |> ignore
    @fs.remove(t.db + ".slow")
    @async.with_timeout(10000, () => {
      while t.effects() == "" {
        @async.sleep(20)
      }
    })
    t.clock(1020000L)
    t.once("idle") |> ignore
    assert_true(t.action() is { "status": "done", "issue": 1, .. })
    assert_eq(t.effects(), "added 1\n")
    // The next runner takes the killed job, lost, after ours: it ends before
    // the store's directory goes.
    @async.with_timeout(10000, () => {
      while status(t.db, id) is ("running" | "lost" | "queued") {
        @async.sleep(20)
      }
    })
  })
}

///|
async fn Trial::action_status(self : Trial, status : String) -> Bool {
  let state = self.runner(["status"])
  state is { "actions": [{ "status": String(s), .. }, ..], .. } && s == status
}

///|
fn comment(issue : Json, seen : String) -> Json {
  {
    "fact": "seen",
    "next": "wait",
    "status": "waiting",
    "wake_seconds": 60,
    "tracker": "comment",
    "tracker_issue": issue,
    "tracker_seen": Json::string(seen),
    "tracker_why": "it matters",
  }
}

///|
async test "duplicates, unfollowed issues, other checkouts and leaks are refused and never retried" {
  trial(t => {
    t.seed(1, "Old work on cursors", status="closed")
    t.seed(2, "Open elsewhere")
    t.enroll("index", options=["--mode", "ongoing"])
    t.in_project()
    let cases : Array[Json] = [
      opening(title=" old work on CURSORS"),
      comment(2, "not followed"),
      comment("other#3", "another checkout"),
      opening(title="Leak ghp_abcdefghijklmnopqrstuvwxyz0123"),
      opening(title="two\nlines here"),
      opening(title="- Resume loses a row after interrupt"),
      comment(1, String::make(1201, 'x')),
    ]
    for i, reply in cases {
      t.clock(1000000L + (i.to_int64() + 1L) * 600000L)
      if reply is Object(fields) {
        fields["fact"] = Json::string("case \{i}")
        fields["next"] = Json::string("next \{i}")
      }
      t.reply(reply)
      let answer = t.once("waiting")
      assert_true(
        answer
        is {
          "tracker": [{ "status": "refused", "detail": String(why), .. }],
          ..
        } &&
        (i != cases.length() - 1 || why.contains("at most 1200")),
        msg=answer.stringify(),
      )
    }
    t.once("idle") |> ignore
    assert_eq(t.effects(), "")
    // None was sent.
    assert_true(
      !@fs.exists(t.db + ".tracker") ||
      !@fs.read_text(t.db + ".tracker").contains("issue add"),
    )
  })
}

///|
/// The checkout's open #1, filed by a worker just now, that the replay takes
/// any open for (`.dup`) until it is answered.
async fn Trial::busy(self : Trial) -> Unit {
  self.seed(1, "Localise the settings screen")
  self.seed(2, "QA trial of 0.1.22")
  @fs.write_text(self.db + ".dup", "")
  self.enroll("index", options=["--mode", "ongoing"])
  self.in_project()
}

///|
async fn Trial::adds(self : Trial) -> Array[String] {
  @fs.read_text(self.db + ".tracker")
  .split("\n")
  .filter(l => l.has_prefix("issue add"))
  .map(l => l.to_owned())
  .collect()
}

///|
async test "an open with tracker_distinct passes --distinct-from for each and is filed" {
  trial(t => {
    t.busy()
    let reply = opening()
    if reply is Object(fields) {
      fields["tracker_distinct"] = [
        { "issue": 1, "why": "localisation, not the cursor" },
        { "issue": 2, "why": "a release trial, not this bug" },
      ]
    }
    t.reply(reply)
    let answer = t.once("waiting")
    assert_true(
      answer is { "tracker": [{ "status": "done", "issue": 3, .. }], .. },
      msg=answer.stringify(),
    )
    let adds = t.adds()
    assert_eq(adds.length(), 1)
    assert_true(
      adds[0].contains("--distinct-from 1: localisation, not the cursor") &&
      adds[0].contains("--distinct-from 2: a release trial, not this bug"),
      msg=adds[0],
    )
    assert_eq(t.effects(), "added 3\n")
  })
}

///|
async test "an open held as a possible duplicate comes back with its issues and is sent once after the answer" {
  trial(t => {
    t.busy()
    t.reply(opening())
    let first = t.once("waiting")
    assert_true(
      first
      is { "tracker": [{ "status": "held", "detail": String(why), .. }], .. } &&
      why.contains("#1") &&
      why.contains("Old work"),
      msg=first.stringify(),
    )
    assert_eq(t.effects(), "")
    // The next turn is shown it, with the issue to answer.
    t.clock(1100000L)
    t.reply({
      "fact": "looked",
      "next": "answer it",
      "status": "waiting",
      "wake_seconds": 60,
      "tracker": "answer",
      "tracker_distinct": [{ "issue": 2, "why": "a release trial" }],
    })
    let partial = t.once("waiting")
    assert_true(
      partial
      is { "tracker": [{ "status": "refused", "detail": String(why), .. }], .. } &&
      why.contains("#1 not answered"),
      msg=partial.stringify(),
    )
    let prompt = @fs.read_text(t.db + ".prompt")
    assert_true(
      prompt.contains("\"held\":[{") && prompt.contains("\"answer\":[1]"),
      msg=prompt,
    )
    assert_eq(t.adds().length(), 1)
    t.clock(1200000L)
    t.reply({
      "fact": "answered",
      "next": "follow it",
      "status": "waiting",
      "wake_seconds": 60,
      "tracker": "answer",
      "tracker_distinct": [
        { "issue": 1, "why": "localisation, not the cursor" },
      ],
    })
    let sent = t.once("waiting")
    assert_true(
      sent is { "tracker": [{ "status": "done", "issue": 3, .. }], .. },
      msg=sent.stringify(),
    )
    let adds = t.adds()
    assert_eq(adds.length(), 2)
    assert_true(
      adds[1].contains("--distinct-from 1: localisation, not the cursor"),
      msg=adds[1],
    )
    assert_eq(t.effects(), "added 3\n")
    // Sent once: a later turn sends nothing more.
    t.clock(1300000L)
    t.reply({ "fact": "quiet", "next": "wait", "status": "waiting" })
    t.once("waiting") |> ignore
    assert_eq(t.adds().length(), 2)
  })
}

///|
async test "a rejected report sends none of its tracker request" {
  trial(t => {
    t.enroll("index")
    t.in_project()
    let reply = opening()
    if reply is Object(fields) {
      fields["status"] = "nonsense"
    }
    t.reply(reply)
    t.once("rejected") |> ignore
    assert_eq(t.effects(), "")
  })
}

///|
/// The pass at `at` whose reply comments `seen` on issue 2 of the stand-in
/// checkout, whatever it makes of the report.
async fn Trial::comment_turn(self : Trial, at : Int64, seen : String) -> Json {
  self.clock(at)
  self.reply(comment(2, seen))
  self.answer_due("index")
  self.pass()
}

///|
async test "a comment needs its followed issue open" {
  trial(t => {
    t.seed(1, "Open elsewhere")
    t.enroll("index", options=["--mode", "ongoing"])
    t.in_project()
    t.reply(opening())
    t.once("waiting") |> ignore
    assert_eq(t.effects(), "added 2\n")
    @fs.write_text(t.db + ".fixes.2.status", "closed")
    let closed = t.comment_turn(1600000L, "replayed while closed")
    assert_true(
      closed
      is { "tracker": [{ "status": "refused", "detail": String(why), .. }], .. } &&
      why.contains("closed or not listed"),
      msg=closed.stringify(),
    )
    @fs.write_text(t.db + ".fixes.2.status", "ready")
    t.comment_turn(2200000L, "replayed once more") |> ignore
    assert_eq(t.effects(), "added 2\ncommented 2\n")
  })
}

///|
async test "a pass beside a live runner's write leaves that write to it" {
  trial(t => {
    t.enroll("index")
    t.in_project()
    t.reply(opening())
    t.answer_due("index")
    @fs.write_text(t.db + ".slow", "")
    let id = queued_id(t.runner(["once"]))
    @async.with_timeout(10000, () => {
      while !t.action_status("sending") {
        @async.sleep(20)
      }
    })
    t.runner(["once", "--wait", "--timeout", "15"]) |> ignore
    assert_true(t.action_status("sending"), msg=t.action().stringify())
    @fs.remove(t.db + ".slow")
    let (code, out, _) = run(
      ["--db", t.db, "job", "wait", id, "--timeout", "10"],
      exe=t.exe,
    )
    assert_eq(code, 0, msg=out)
    assert_true(
      t.action() is { "status": "done", "issue": 1, .. },
      msg=t.action().stringify(),
    )
    assert_eq(t.effects(), "added 1\n")
  })
}

///|
async test "a write whose sender died before its effect is held, its marker found nowhere" {
  trial(t => {
    t.enroll("index")
    t.in_project()
    t.keep("dead", "sending")
    // Settled before the pass's turn, whatever that turn comes to.
    t.runner(["once", "--wait", "--timeout", "15"]) |> ignore
    let held = t.action()
    assert_true(
      held
      is { "key": "dead", "status": "uncertain", "detail": String(why), .. } &&
      why.contains("no issue carries its marker"),
      msg=held.stringify(),
    )
    assert_eq(t.effects(), "")
  })
}
