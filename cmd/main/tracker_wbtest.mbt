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
/// The project recorded for this trial's origin, independent of the test host.
fn Trial::in_project(self : Trial, name~ : String = "fixes") -> Unit raise {
  self.store.write(dry_run=false, tx => {
    tx.execute("UPDATE origins SET checkout=? WHERE ended IS NULL", [Text(name)])
  })
  |> ignore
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
async test "a turn proposes a repair in its own project without filing or following it" {
  crew_trial(t => {
    t.enroll("index")
    // The origin is below the checkout root. Only Git knows its project.
    let repo = t.db + ".work/fixes"
    @fs.mkdir(repo + "/src", recursive=true)
    assert_eq(@process.run("git", ["init", "-q", repo]).exit_code, 0)
    t.store.write(dry_run=false, tx => {
      tx.execute("UPDATE origins SET dir=? WHERE id='index'", [
        Text(repo + "/src"),
      ])
    })
    |> ignore
    t.reply(opening())
    let answer = t.once("waiting")
    assert_true(
      answer
      is {
        "tracker": [
          { "status": "planned", "checkout": "fixes", "issue": Null, .. },
        ],
        ..
      },
      msg=answer.stringify(),
    )
    let prompt = @fs.read_text(t.db + ".prompt")
    assert_true(prompt.contains("tracker_title"))
    assert_true(prompt.contains("\"checkouts\":[\"fixes\"]"), msg=prompt)
    let body = t.export_tasks(["runner", "status"])
    assert_true(body.contains("printed 0 rows"), msg=body)
    assert_false(body.contains("moontractor-action:"), msg=body)
    assert_eq(t.rows("SELECT count(*) FROM following"), "0\n")
    assert_true(
      invoke(t.exe, t.db, ["show", "index"])
      is { "mandate": { "evidence": [], .. }, .. },
    )
  })
}

///|
async test "a write kept before a steer, a stop, a disable or a pause is never sent after" {
  trials(["steer", "stop", "disable", "pause"], (t, how) => {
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
    assert_eq(t.export_tasks(["runner", "status"]), "", msg=how)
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
async test "an interrupted old write stays uncertain, bars only its own proposal and is never retried" {
  trial(t => {
    t.enroll("index")
    t.in_project()
    t.keep("lost", "sending")
    t.reply(
      merged(opening(), {
        "tracker_writes": [opening(title="Kept by a runner now gone")],
      }),
    )
    let answer = t.once("waiting")
    assert_true(
      answer
      is {
        "tracker": [
          { "status": "planned", .. },
          { "status": "refused", "detail": String(why), .. },
        ],
        ..
      } &&
      why.contains("uncertain"),
      msg=answer.stringify(),
    )
    t.once("idle") |> ignore
    assert_eq(
      t.rows("SELECT status,marker,detail FROM actions WHERE key='lost'"),
      "uncertain|m-lost|its runner ended mid-call, never resent\n",
    )
    assert_eq(plan_names(t.export_tasks(["runner", "status"])).length(), 1)
    assert_false(@fs.exists(t.db + ".tracker"))
  })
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
    t.enroll("index", options=["--mode", "ongoing"])
    t.in_project()
    t.keep("earlier", "uncertain")
    t.sql("UPDATE actions SET title='Old work on cursors' WHERE key='earlier'")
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
    assert_eq(t.export_tasks(["runner", "status"]), "")
    assert_eq(
      t.rows("SELECT count(*) FROM actions WHERE status='refused'"),
      "7\n",
    )
  })
}

///|
async test "a rejected report keeps a refusal and proposes no work" {
  trial(t => {
    t.enroll("index")
    t.in_project()
    let reply = opening()
    if reply is Object(fields) {
      fields["status"] = "nonsense"
    }
    t.reply(reply)
    t.once("rejected") |> ignore
    assert_true(t.action() is { "status": "refused", .. })
    assert_eq(t.export_tasks(["runner", "status"]), "")
  })
}
