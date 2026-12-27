///|
/// The live path, with a read-only stand-in and no historical tracker.
async fn crew_trial(body : async (Trial) -> Unit) -> Unit {
  trial(
    t => {
      @fs.write_text(t.db + ".fence", "{\"cursor\":\"start\",\"changes\":[]}")
      t.crew_change("start", "Other crew")
      t.crew("working", "")
      body(t)
      assert_false(@fs.exists(t.db + ".tracker"))
    },
    replay=false,
  )
}

///|
async fn Trial::crew(self : Trial, state : String, result : String) -> Unit {
  let log : Json = {
    "crew": "Test crew",
    "workers": [
      {
        "crew": "Test crew",
        "worker": "15",
        "name": "checks",
        "state": Json::string(state),
        "result": if result == "" {
          Json::null()
        } else {
          Json::string(result)
        },
        "run": { "seconds": 12 },
      },
    ],
    "answers": [],
    "edits": [],
  }
  @fs.write_text(self.db + ".crew", log.stringify())
}

///|
async fn Trial::crew_change(
  self : Trial,
  cursor : String,
  crew : String,
) -> Unit {
  let changes : Json = {
    "cursor": Json::string(cursor),
    "changes": [
      {
        "kind": "worker",
        "id": "15",
        "from": Json::null(),
        "to": { "crew": Json::string(crew), "worker": "15" },
      },
    ],
  }
  @fs.write_text(self.db + ".changes", changes.stringify())
}

///|
async fn Trial::follow_crew(self : Trial, id : String) -> Json {
  self.enroll(id)
  invoke(self.exe, self.db, [
    "report", id, "--key", "wait", "--revision", "1", "--fact", "awaiting build",
    "--next", "verify the build", "--status", "waiting",
  ])
  |> ignore
  self.briefing(["follow", id, "--source", "crew:Test crew", "--revision", "2"])
}

///|
async test "a crew baseline and unrelated changes spend no turn, a report wakes once even after acknowledgement" {
  crew_trial(t => {
    let calls = t.db + ".ringmaster-calls"
    t.clock(28799000L)
    t.sql("INSERT INTO tracker VALUES(1,'old-issue',0),(2,'old-card',NULL)")
    assert_eq(t.follow_crew("index"), { "changed": true })
    assert_eq(
      @fs.read_text(calls),
      "changes --json\nlog --crew Test crew --json\n",
    )
    t.sql("UPDATE following SET digest=1 WHERE id='index'")
    t.crew_change("c1", "Other crew")
    @fs.write_text(calls, "")
    t.briefing(["tick"]) |> ignore
    assert_eq(@fs.read_text(calls), "changes --since start --json\n")
    // With no relevant event and only a second elapsed, the morning
    // digest itself requires a fresh log exactly once.
    t.clock(28800000L)
    @fs.write_text(calls, "")
    assert_true(t.briefing(["tick"]) is { "status": "planned", .. })
    t.briefing(["tick"]) |> ignore
    assert_eq(
      @fs.read_text(calls),
      "changes --since c1 --json\nlog --crew Test crew --json\nchanges --since c1 --json\n",
    )
    t.once("idle") |> ignore
    t.crew_change("c2", "Test crew")
    t.crew("done", "built and checked\nreport #1")
    t.briefing(["acknowledge"]) |> ignore
    assert_eq(t.rows("SELECT cursor FROM tracker WHERE slot=3"), "c1\n")
    t.briefing(["tick"]) |> ignore
    assert_eq(
      t.rows("SELECT wake FROM following WHERE id='index'"),
      "28800000\n",
    )
    assert_eq(t.rows("SELECT count(*) FROM gathered WHERE id='index'"), "0\n")
    t.reply({
      "fact": "checked the build",
      "next": "install",
      "status": "waiting",
      "await": "linked",
    })
    t.once("waiting") |> ignore
    let prompt = @fs.read_text(t.db + ".prompt")
    assert_true(prompt.contains("built and checked"))
    assert_true(prompt.contains("\"crew\":\"Test crew\""))
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n")
    assert_eq(
      t.rows("SELECT cursor FROM tracker ORDER BY slot"),
      "old-issue\nold-card\nc2\n",
    )
  })
}

///|
async test "an incomplete log or a rejected checkpoint cannot advance evidence, a recovered worker wakes once" {
  crew_trial(t => {
    t.follow_crew("index") |> ignore
    let read = () => t.rows("SELECT retry,wake IS NULL FROM following")
    t.crew_change("c1", "Test crew")
    t.crew("silent", "check the pane")
    @fs.write_text(t.db + ".partial", "")
    assert_true(
      t.briefing(["tick"]) is { "unavailable": ["crew:Test crew"], .. },
    )
    assert_eq(read(), "1|1\n")
    @fs.remove(t.db + ".partial")
    // Neither duplicate worker ids nor a partial row can establish a
    // new baseline, even after a complete row.
    let done : Json = {
      "crew": "Test crew",
      "name": "builder",
      "worker": "1",
      "state": "done",
      "result": "built\nchecked\u001bthe sample",
    }
    let log = (workers : Array[Json]) => {
      let answer : Json = {
        "crew": "Test crew",
        "workers": Json::array(workers),
      }
      answer.stringify()
    }
    for
      bad in [
        done,
        {
          "worker": "2",
          "crew": "Test crew",
          "name": "missing result",
          "state": "working",
        },
      ] {
      @fs.write_text(t.db + ".crew", log([done, bad]))
      let tick = t.briefing(["tick"])
      assert_true(
        tick is { "unavailable": ["crew:Test crew"], .. },
        msg=tick.stringify(),
      )
      assert_eq(read(), "1|1\n")
    }
    t.crew("silent", "check the pane")
    @fs.write_text(
      t.db + ".changes",
      "{\"changes\":[],\"cursor\":\"discard\",\"error\":\"incomplete\"}",
    )
    assert_true(
      t.briefing(["tick"]) is { "unavailable": ["ringmaster changes"], .. },
    )
    assert_eq(t.rows("SELECT cursor FROM tracker WHERE slot=3"), "c1\n")
    assert_eq(read(), "0|0\n")
    t.crew_change("c2", "Test crew")
    t.reply({
      "fact": "checked the pane",
      "next": "wait for result",
      "status": "waiting",
      "await": "linked",
    })
    t.once("waiting") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("check the pane"))
    t.once("idle") |> ignore
    t.crew("working", "")
    t.once("idle") |> ignore
    assert_eq(read(), "0|1\n")
    // An event that names no crew requires a complete read. An ask and
    // trouble come before routine news regardless of the log's order.
    @fs.write_text(
      t.db + ".changes",
      "{\"cursor\":\"c3\",\"changes\":[{\"kind\":\"unknown\"}]}",
    )
    @fs.write_text(
      t.db + ".crew",
      log([
        done,
        merged(done, { "worker": "2", "state": "asking", "result": "where?" }),
        merged(done, {
          "worker": "3",
          "state": "blocked",
          "result": "needs input",
        }),
      ]),
    )
    let tick = t.briefing(["tick"])
    assert_true(
      tick
      is {
        "unavailable": [],
        "changes": [
          { "text": "index worker:2 asking builder where?", .. },
          { "text": "index worker:3 blocked builder needs input", .. },
          { "mark": { "topic": "local", .. }, .. },
          { "text": "index worker:1 done builder built checked the sample", .. },
        ],
        ..
      },
      msg=tick.stringify(),
    )
  })
}

///|
async test "an old job and its evidence still read, old submissions and issue cursors never reach a crew" {
  crew_trial(t => {
    invoke(t.exe, t.db, create()) |> ignore
    // A recorded answer, at the fixture path used by the old builds.
    let receipt = @fs.read_text("tests/standins/factorium")
    t.store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO jobs(command,status,answer) VALUES('{\"runner\":\"once\"}','done',?)",
        [Text(receipt)],
      )
    })
    |> ignore
    t.sql(
      "INSERT INTO following(id,source,digest,alerts,evidence,retry) VALUES('index','app#42',1,1,'index app#42 working',1)",
    )
    t.sql("INSERT INTO tracker VALUES(1,'legacy',0),(2,'card',NULL)")
    t.sql(
      "INSERT INTO submissions VALUES('alert:old','{}','[]','prepared'),('digest:old','{}','[]','queued'),('alert:past','{}','[]','delivered')",
    )
    t.sql(
      "INSERT INTO actions(key,id,turn,checkout,kind,issue,marker,status,prepared) VALUES('runner-1','index',1,'app','comment',42,'mark','prepared',1),('runner-2','index',2,'app','open',NULL,'mark2','sending',2)",
    )
    let step = @core.migrations
      .search_by(m => m.contains("UPDATE submissions SET status='retired'"))
      .unwrap()
    t.sql("PRAGMA user_version=\{step}")
    assert_true(
      answered(["job", "show", "1", "--db", t.db])
      is {
        "status": "done",
        "answer": { "tracker": [{ "issue": 42, "status": "done", .. }], .. },
        ..
      },
    )
    let tick = t.briefing(["tick"])
    assert_true(tick is { "unavailable": [], .. }, msg=tick.stringify())
    let kept = t.briefing(["show"])
    assert_true(
      kept is { "archived": { "index": "index app#42 working", .. }, .. },
      msg=kept.stringify(),
    )
    assert_false(@fs.exists(t.db + ".ringmaster-calls"))
    assert_eq(
      t.rows("SELECT status FROM submissions ORDER BY rowid"),
      "retired\nretired\ndelivered\n",
    )
    assert_eq(
      t.rows("SELECT status FROM actions ORDER BY rowid"),
      "withdrawn\nuncertain\n",
    )
    t.briefing(
      ["follow", "index", "--source", "app#42", "--revision", "1"],
      exit=2,
    )
    |> ignore
    t.briefing([
      "follow", "index", "--source", "crew:Test crew", "--revision", "1",
    ])
    |> ignore
    assert_eq(
      @fs.read_text(t.db + ".ringmaster-calls"),
      "changes --json\nlog --crew Test crew --json\n",
    )
    let live = t.briefing(["show"])
    assert_true(
      live
      is {
        "archived"? : None,
        "sources": { "index": "crew:Test crew", .. },
        ..
      },
      msg=live.stringify(),
    )
  })
}

///|
async test "a failed crew read retries on a quiet tick and a lost cursor refreshes shared crews once" {
  crew_trial(t => {
    @fs.write_text(t.db + ".crew", "{\"crew\":\"Other crew\",\"workers\":[]}")
    let unread = t.follow_crew("index")
    assert_true(
      unread
      is {
        "unread": String(_),
        "fix": "check the crew with `ringmaster log --crew TITLE --json` on this host, or follow the right source",
        ..
      },
      msg=unread.stringify(),
    )
    assert_eq(t.rows("SELECT retry,observed IS NULL FROM following"), "1|1\n")
    t.crew("done", "already done")
    t.briefing(["tick"]) |> ignore
    assert_eq(t.rows("SELECT retry,wake IS NULL FROM following"), "0|1\n")
    t.follow_crew("another") |> ignore
    t.crew("asking", "choose a target")
    let calls = t.db + ".ringmaster-calls"
    @fs.write_text(calls, "")
    @fs.write_text(t.db + ".expired", "")
    @fs.write_text(t.db + ".fence", "{\"cursor\":\"new\",\"changes\":[]}")
    t.briefing(["tick"]) |> ignore
    assert_eq(
      @fs.read_text(calls),
      "changes --since start --json\nchanges --json\nlog --crew Test crew --json\n",
    )
    assert_eq(
      t.rows("SELECT COUNT(*) FROM following WHERE wake IS NOT NULL"),
      "2\n",
    )
    assert_eq(t.rows("SELECT cursor FROM tracker WHERE slot=3"), "new\n")
    @fs.remove(t.db + ".expired")
    @fs.write_text(calls, "")
    @fs.write_text(t.db + ".changes", "malformed")
    assert_true(
      t.briefing(["tick"]) is { "unavailable": ["ringmaster changes"], .. },
    )
    assert_eq(
      @fs.read_text(calls),
      "changes --since new --json\nlog --crew Test crew --json\n",
    )
    assert_eq(t.rows("SELECT cursor FROM tracker WHERE slot=3"), "new\n")
  })
}
