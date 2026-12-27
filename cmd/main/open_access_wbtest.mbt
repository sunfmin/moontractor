///|
/// How many times `part` stands in `text`.
fn times(text : String, part : String) -> Int32 {
  text.split(part).count() - 1
}

///|
/// The store as 0.1.65 left it, at that build's version.
fn Trial::from_0_1_65(self : Trial) -> Unit raise {
  for undo in before_open_access {
    self.sql(undo)
  }
  let step = @core.migrations.search_by(m => m.contains("TABLE projects"))
  self.sql("PRAGMA user_version = \{step.unwrap()}")
}

///|
/// What a reviewer that ran the experiment and acted answers.
let acted : Json = {
  "fact": "the cursor is lost whenever the cache is cold",
  "review": "the origin only ever measured a warm cache",
  "observation": "a cold read printed 0 rows",
  "acted": "wrote the cold-read replay and proposed a missing fixture",
  "status": "ready",
  "next": "replay warm once the repair lands",
}

///|
async test "in each of two projects, with nothing set up, a turn and an independent review both propose repairs, and the origin hears each outcome once" {
  trials(["fixes", "lib"], (t, name) => {
    let here = t.bound_to("index")
    t.in_project(name~)
    t.sql(
      "INSERT INTO actions(key,id,turn,checkout,kind,issue,title,marker,status,prepared) VALUES('previous','index',0,'\{name}','open',1,'Previous repair','old','done',0)",
    )
    assert_true(t.pass() is { "runner": "delivered", .. })
    t.reply_to(
      here,
      "index",
      t.queued("thread-a")[0],
      merged(opening(), { "status": "ready", "wake_seconds": Json::null() }),
    )
    |> ignore
    let proposal = t.pass()
    assert_true(
      proposal
      is {
        "tracker": [
          { "status": "planned", "checkout": String(c), "issue": Null, .. },
        ],
        ..
      } &&
      c == name,
      msg=proposal.stringify(),
    )
    // The reviewer also runs the experiment and proposes two tasks.
    t.stall(here, "index")
    @fs.write_text(
      t.db + ".review-acts",
      "echo 'cold read: 0 rows' > \"$TRIAL.artifact\"",
    )
    @fs.write_text(
      t.db + ".review-reply",
      merged(acted, {
        // It verifies the criterion, but finishing is the origin's.
        "check": 1,
        "validation": "test",
        "reference": "artifact",
        "finish": true,
        "tracker_writes": [
          merged(opening(title="Replay skips a cold cache"), {}),
          {
            "tracker": "comment",
            "tracker_issue": 1,
            "tracker_seen": "a cold read printed 0 rows",
            "tracker_why": "it narrows the repair",
          },
          // The turn's outstanding proposal is refused as a duplicate.
          merged(opening(), {}),
        ],
      }).stringify(),
    )
    t.clock(1360000L)
    let started = t.pass()
    assert_true(
      started is { "runner": "reviewing", .. },
      msg=started.stringify(),
    )
    let reviewed = t.pass()
    assert_true(
      reviewed
      is {
        "runner": "reviewed",
        "tracker": [
          { "kind": "open", "status": "planned", "issue": Null, .. },
          { "kind": "comment", "status": "planned", "issue": 1, .. },
          { "kind": "open", "status": "refused", .. },
        ],
        ..
      },
      msg=reviewed.stringify(),
    )
    assert_eq(@fs.read_text(t.db + ".artifact"), "cold read: 0 rows\n")
    assert_eq(t.shown("index"), "ready")
    let plan = t.export_tasks(["runner", "status"])
    assert_eq(plan_names(plan).length(), 3, msg=plan)
    assert_true(plan.contains("archived reference \{name}#1"), msg=plan)
    // It was started with no restriction and told of none.
    let calls = @fs.read_text(t.db + ".rex-calls")
    assert_true(calls.contains("codex exec --ephemeral"), msg=calls)
    for limit in ["--sandbox", "read-only", "--ignore-user-config"] {
      assert_false(calls.contains(limit), msg=calls)
    }
    let prompt = @fs.read_text(t.db + ".review-prompts")
    assert_true(
      prompt.contains("Propose work for the director") &&
      prompt.contains("moontractor runner status --plan"),
      msg=prompt,
    )
    assert_true(
      prompt.contains("\"tracker\":{\"checkout\":\"\{name}\""),
      msg=prompt,
    )
    assert_false(prompt.contains("grant"), msg=prompt)
    // The origin hears it once, and owes no experiment already run.
    assert_true(t.pass() is { "runner": "delivered", .. })
    let told = t.queued("thread-a").last().unwrap()
    for
      part in [
        "An independent review", "a cold read printed 0 rows", "wrote the cold-read replay",
      ] {
      assert_eq(times(told, part), 1, msg=told)
    }
    t.reply_to(here, "index", told, {
      "fact": "read the review",
      "next": "replay warm",
      "status": "waiting",
    })
    |> ignore
    assert_true(t.pass() is { "runner": "waiting", .. })
    // Each pass is a new process: nothing goes out or is told again.
    for n in 1..<=3 {
      t.clock(1360000L + n.to_int64() * 3600000L)
      t.pass() |> ignore
    }
    assert_eq(t.export_tasks(["runner", "status"]), plan)
    assert_eq(
      times(t.queued("thread-a").join("\n"), "An independent review"),
      1,
    )
    assert_eq(t.reviewers(), 1)
  })
}

///|
async test "a mandate can propose work with nothing to renew after a steer, enabling again, a pause and its resume, and a handoff to another conversation" {
  trial(t => {
    let mut here = t.bound_to("index")
    let mut thread = "thread-a"
    for n, how in ["none", "steer", "enable", "resume", "handoff"] {
      match how {
        "steer" =>
          invoke(t.exe, t.db, [
            "steer",
            "index",
            "--revision",
            t.revision("index"),
            "--key",
            "steer",
            "--words",
            "new",
            "--outcome",
            "new",
            "--scope",
            "local",
            "--criterion",
            "new",
            "--next",
            "new",
          ])
          |> ignore
        "enable" => {
          t.runner(["disable", "index"]) |> ignore
          t.runner(["enable", "index"]) |> ignore
        }
        "resume" =>
          for verb in ["pause", "resume"] {
            invoke(t.exe, t.db, [
              verb,
              "index",
              "--revision",
              t.revision("index"),
              "--key",
              verb,
            ])
            |> ignore
          }
        "handoff" => {
          t.conversation("block:b", "thread-b")
          here = t.in_rex("block:b", "thread-b")
          thread = "thread-b"
          t.from(here, ["runner", "bind", "index"]) |> ignore
        }
        _ => ()
      }
      t.in_project()
      t.clock(1000000L + n.to_int64() * 3600000L)
      let sent = t.pass()
      assert_true(
        sent is { "runner": "delivered", .. },
        msg=how + sent.stringify(),
      )
      // Each report proposes one repair twice.
      let report = merged(opening(title="Case \{n} loses its cursor"), {
        "fact": Json::string("case \{n}"),
        "next": Json::string("after case \{n}"),
        "status": "ready",
        "wake_seconds": Json::null(),
        "tracker_writes": [opening(title="Case \{n} loses its cursor")],
      })
      t.reply_to(here, "index", t.queued(thread).last().unwrap(), report)
      |> ignore
      let answer = t.pass()
      assert_true(
        answer
        is {
          "tracker": [
            { "status": "planned", "checkout": "fixes", .. },
            { "status": "refused", .. },
          ],
          ..
        },
        msg=how + answer.stringify(),
      )
    }
    assert_eq(
      t.rows("SELECT count(*) FROM actions WHERE status<>'refused'"),
      "5\n",
    )
  })
}

///|
async test "a goal's checkouts are named one by one; a missing, ambiguous or issue-named target is refused and nothing is written there" {
  trial(t => {
    t.app(0, "working")
    t.goal_of(0, [("fixes#1", "under_way"), ("lib#1", "under_way")])
    t.outside()
    for part in [("status", "ready"), ("title", "Outside work")] {
      @fs.write_text(t.db + ".lib.1." + part.0, part.1)
    }
    let here = t.bound_to("ship")
    t.in_project(name="")
    t.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
    |> ignore
    t.briefing(["tick"]) |> ignore
    assert_true(t.pass() is { "runner": "delivered", .. })
    let message = t.queued("thread-a")[0]
    let details = t.from(here, ["runner", "turn", "ship", "--turn", "1"])
    assert_true(
      details
      is {
        "tracker": { "checkout": Null, "checkouts": ["lib", "fixes"], .. },
        ..
      },
      msg=details.stringify(),
    )
    let open = (title : String, checkout : String) => {
      merged(opening(title~), { "tracker_checkout": Json::string(checkout) })
    }
    t.reply_to(
      here,
      "ship",
      message,
      merged(open("The cursor needs one home", "lib"), {
        "status": "ready",
        "wake_seconds": Json::null(),
        "tracker_writes": [
          open("The replay needs a fixture", "fixes"),
          opening(title="Nobody said where this goes"),
          open("An issue told me to file here", "elsewhere"),
          open("A path is no checkout", "../fixes"),
        ],
      }),
    )
    |> ignore
    let answer = t.pass()
    assert_true(
      answer
      is {
        "tracker": [
          { "status": "planned", "checkout": "lib", .. },
          { "status": "planned", "checkout": "fixes", .. },
          { "status": "refused", "detail": String(missing), .. },
          { "status": "refused", "detail": String(untrusted), .. },
          { "status": "refused", .. },
        ],
        ..
      } &&
      missing.contains("lib, fixes") &&
      untrusted.contains("names no checkout of this mandate's project"),
      msg=answer.stringify(),
    )
    assert_false(answer.stringify().contains("grant"), msg=answer.stringify())
    assert_eq(plan_names(t.export_tasks(["runner", "status"])).length(), 2)
  })
}

///|
async test "a 0.1.65 store with no, a limited, a spent, a revoked or an unlimited grant takes the same default: nothing to set up, its waits and history kept, no uncertain write replayed" {
  trials(["absent", "limited", "spent", "revoked", "unlimited"], (t, grant) => {
    let here = t.bound_to("index")
    t.create_in(here, "held") |> ignore
    invoke(t.exe, t.db, ["pause", "held", "--revision", "1", "--key", "p"])
    |> ignore
    t.create_in(here, "later") |> ignore
    t.sql("UPDATE enrollment SET due=9000000,why='a timer' WHERE id='later'")
    t.sql("UPDATE origins SET dir=NULL")
    if grant != "absent" {
      let (writes, revoked, why) = match grant {
        "limited" => ("1", "NULL", "NULL")
        "spent" => ("0", "NULL", "NULL")
        "revoked" => ("NULL", "900", "'revoked'")
        _ => ("NULL", "NULL", "NULL")
      }
      t.sql(
        "INSERT INTO grants VALUES('index','fixes',1,\{writes},800,\{revoked},\{why},1)",
      )
    }
    t.keep("lost", "uncertain")
    t.keep("unsent", "prepared")
    t.sql("UPDATE actions SET grant_serial=7")
    let grants = t.rows("SELECT * FROM grants")
    t.from_0_1_65()
    // The first pass of this build.
    let sent = t.pass()
    assert_true(
      sent is { "runner": "delivered", "id": "index", .. },
      msg=grant + sent.stringify(),
    )
    t.reply_to(
      here,
      "index",
      t.queued("thread-a")[0],
      merged(opening(), { "status": "ready", "wake_seconds": Json::null() }),
    )
    |> ignore
    let answer = t.pass()
    assert_true(
      answer
      is {
        "tracker": [{ "status": "planned", "checkout": String(project), .. }],
        ..
      } &&
      project == (if grant == "absent" { "current project" } else { "fixes" }),
      msg=grant + answer.stringify(),
    )
    assert_eq(
      plan_names(t.export_tasks(["runner", "status"])).length(),
      1,
      msg=grant,
    )
    assert_eq(
      t.rows(
        "SELECT key,status FROM actions WHERE key IN('lost','unsent') ORDER BY key",
      ),
      "lost|uncertain\nunsent|revoked\n",
      msg=grant,
    )
    assert_eq(t.rows("SELECT * FROM grants"), grants, msg=grant)
    assert_eq(t.shown("held"), "paused")
    assert_eq(
      t.rows("SELECT due,why FROM enrollment WHERE id='later'"),
      "9000000|a timer\n",
    )
    assert_false(t.runner(["status"]).stringify().contains("\"grants\""))
  })
}

///|
async test "a review 0.1.65 started is applied once after the upgrade, or discarded when its origin closed meanwhile" {
  trials(["answered", "closed"], (t, how) => {
    let here = t.bound_to("index")
    t.stall(here, "index")
    @fs.write_text(t.db + ".review-hold", "")
    t.clock(1360000L)
    assert_true(t.pass() is { "runner": "reviewing", .. })
    t.from_0_1_65()
    if how == "closed" {
      t.close_block("block:a")
    }
    // As a reviewer told the old rules answers.
    t.reviewer_answers(3, review)
    let settled = t.pass()
    if how == "answered" {
      assert_true(
        settled is { "runner": "reviewed", .. },
        msg=settled.stringify(),
      )
      assert_true(t.pass() is { "runner": "delivered", .. })
      let told = t.queued("thread-a").last().unwrap()
      assert_eq(times(told, "cache masks change"), 1, msg=told)
      assert_true(told.contains("no longer hold"), msg=told)
    } else {
      t.pass() |> ignore
      assert_eq(t.shown("index"), "stopped")
      assert_eq(t.queued("thread-a").length(), 2)
    }
    t.clock(1360000L + 3600000L)
    t.pass() |> ignore
    assert_eq(t.reviewers(), 1, msg=how)
    assert_eq(t.export_tasks(["runner", "status"]), "")
  })
}
