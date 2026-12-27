///|
async fn Trial::briefing(
  self : Trial,
  args : Array[String],
  exit~ : Int32 = 0,
) -> Json {
  let (code, text, err) = run(
    ["--db", self.db, "briefing", ..args],
    exe=self.exe,
    env={ "TZ": "UTC", "PATH": self.path, "TRIAL": self.db },
  )
  assert_eq(code, exit, msg=text + err)
  let answer : @core.Answer = @json.from_json(@json.parse(text))
  assert_eq(ToJson::to_json(answer), @json.parse(text))
  @json.parse(text)
}

///|
async test "briefing reads leave acknowledgement and the local plan alone with no tracker" {
  trial(t => {
    let before = invoke(t.exe, t.db, create())
    let picture = t.briefing(["show"])
    assert_true(
      picture is { "mandates": [{ "id": "index", "missing": [_, _], .. }], .. },
      msg=picture.stringify(),
    )
    let changes = t.briefing(["changes", "--id", "index"])
    assert_true(changes is { "changes": [_], .. }, msg=changes.stringify())
    assert_eq(t.briefing(["changes"]), changes)
    assert_eq(invoke(t.exe, t.db, create()) is { "changed": false, .. }, true)
    assert_true(before is { "changed": true, .. })
    assert_true(invoke(t.exe, t.db, ["list"]) is { "cursor": "1", .. })
  })
}

///|
async fn Trial::link(self : Trial) -> Unit {
  @fs.write_text(
    self.db + ".issue",
    (
      #|{"checkout":"app","number":1,"status":"closed","reason":"discarded","comments":[],"waits":[{"on":"api#2@cut","met":null}]}
    ),
  )
  @fs.write_text(
    self.db + ".goal",
    (
      #|{"goal":7,"of":2,"name":"migration","state":"open","done":[{"issue":"app#1","finished":false}],"under_way":[{"issue":"api#2","at":"cut"}]}
    ),
  )
}

///|
async test "material release wakes one enrolled waiter once independently of a briefing" {
  trial(t => {
    t.enroll("verify")
    t.link()
    invoke(t.exe, t.db, [
      "report", "verify", "--key", "wait", "--revision", "1", "--fact", "awaiting build",
      "--next", "verify release", "--status", "waiting",
    ])
    |> ignore
    t.briefing(["follow", "verify", "--source", "goal:7", "--revision", "2"])
    |> ignore
    t.briefing(["tick"]) |> ignore
    t.once("idle") |> ignore
    let show = t.briefing(["show"]).stringify()
    assert_true(
      show.contains("unfinished") && show.contains("awaiting cut"),
      msg=show,
    )
    @fs.write_text(t.db + ".tracker", "")
    @fs.write_text(
      t.db + ".events",
      (
        #|{"changes":[{"kind":"issue","checkout":"elsewhere","number":5}],"cursor":"a"}
      ),
    )
    t.briefing(["tick"]) |> ignore
    t.once("idle") |> ignore
    assert_false(@fs.read_text(t.db + ".tracker").contains("issue show"))
    @fs.write_text(
      t.db + ".events",
      (
        #|{"changes":[{"kind":"line","checkout":"api","event":"CutMade"},{"kind":"line","checkout":"api","event":"CutMade"}],"cursor":"b"}
      ),
    )
    @fs.write_text(
      t.db + ".goal",
      (
        #|{"goal":7,"of":2,"name":"migration","state":"done","done":[{"issue":"app#1","finished":false},{"issue":"api#2","finished":true}]}
      ),
    )
    @fs.write_text(
      t.db + ".issue",
      (
        #|{"checkout":"app","number":1,"status":"closed","reason":"discarded","comments":[],"waits":[{"on":"api#2@cut","met":"cut v4"}]}
      ),
    )
    t.briefing(["acknowledge"]) |> ignore
    t.runner(["status"]) |> ignore
    t.reply(checked)
    t.once("verified") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("cut v4"))
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n")
    assert_false(@fs.read_text(t.db + ".tracker").contains("moontractor"))
  })
}

///|
async test "a morning tick reads no archived notice pages and a queued receipt never advances the digest" {
  trial(t => {
    invoke(t.exe, t.db, create()) |> ignore
    t.briefing([
      "follow", "index", "--source", "local", "--digest", "--revision", "1",
    ])
    |> ignore
    t.sql("INSERT INTO tracker VALUES(2,'previous',NULL)")
    t.sql(
      "WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<4001) INSERT INTO notices SELECT 'old:'||i FROM n",
    )
    t.sql(
      "INSERT INTO submissions VALUES('digest:1969-12-31','{}','[{\"id\":\"index\",\"topic\":\"local\",\"stamp\":\"old\"}]','queued')",
    )
    t.clock(28800000L)
    assert_true(t.briefing(["tick"]) is { "status": "planned", .. })
    assert_eq(
      t.rows("SELECT status FROM submissions ORDER BY rowid"),
      "retired\nplanned\n",
    )
    assert_eq(t.rows("SELECT COUNT(*) FROM acknowledged"), "0\n")
    assert_eq(t.rows("SELECT cursor FROM tracker WHERE slot=2"), "previous\n")
    assert_eq(t.rows("SELECT COUNT(*) FROM notices"), "4001\n")
    assert_false(@fs.exists(t.db + ".tracker"))
  })
}

///|
async test "one local morning digest keeps its key and content until acknowledged" {
  crew_trial(t => {
    invoke(t.exe, t.db, create()) |> ignore
    t.briefing([
      "follow", "index", "--source", "local", "--digest", "--revision", "1",
    ])
    |> ignore
    let tick = ["briefing", "tick"]
    t.clock(28799999L)
    assert_eq(t.export_tasks(tick), "")
    t.clock(28800000L)
    let digest = t.export_tasks(tick)
    assert_eq(plan_names(digest).length(), 1)
    assert_eq(t.export_tasks(tick), digest)
    t.clock(115200000L)
    assert_eq(t.export_tasks(tick), digest)
    assert_eq(
      t.rows("SELECT key,status FROM submissions"),
      "digest:1970-01-01|planned\n",
    )
    assert_true(t.briefing(["changes"]) is { "changes": [_], .. })
    t.briefing(["acknowledge"]) |> ignore
    assert_true(t.briefing(["changes"]) is { "changes": [], .. })
    invoke(t.exe, t.db, measured()) |> ignore
    t.clock(129600000L)
    assert_eq(t.export_tasks(tick), "")
    assert_eq(t.rows("SELECT status FROM submissions"), "acknowledged\n")
  })
}

///|
async test "alerts require consent and keep one local handoff per key and intent" {
  trial(t => {
    invoke(t.exe, t.db, create()) |> ignore
    let alert = [
      "alert", "index", "--revision", "1", "--key", "a7", "--text", "Choose", "--recommend",
      "hold", "--without", "delay", "--reason",
    ]
    t.briefing([..alert, "action"], exit=2) |> ignore
    t.briefing([
      "follow", "index", "--source", "local", "--alerts", "--revision", "1",
    ])
    |> ignore
    t.briefing([..alert, "progress"], exit=2) |> ignore
    t.briefing([..alert, "action", "--card", "ask:app#1@20"], exit=2) |> ignore
    for _ in 0..<2 {
      assert_true(
        t.briefing([..alert, "action"]) is { "status": "planned", .. },
      )
    }
    t.briefing([..alert, "requested"], exit=2) |> ignore
    let body = t.rows("SELECT payload FROM submissions WHERE key='alert:a7'")
    assert_true(
      @json.parse(body)
      is {
        "kind": "alert",
        "reason": "action",
        "id": "a7",
        "text": "Choose\nRecommend hold\nWithout an answer delay",
        ..
      },
    )
    assert_false(@fs.exists(t.db + ".tracker"))
  })
}

///|
async test "quiet ticks share overlapping goals and retry partial reads after advancing the cursor" {
  trial(t => {
    t.link()
    for id in ["first", "second"] {
      invoke(t.exe, t.db, [..research(id)[1:].to_owned(), "--notify-only"])
      |> ignore
      t.briefing(["follow", id, "--source", "goal:7", "--revision", "1"])
      |> ignore
    }
    @fs.write_text(t.db + ".tracker", "")
    for _ in 0..<3 {
      t.briefing(["tick"]) |> ignore
    }
    assert_eq(
      @fs.read_text(t.db + ".tracker"),
      "changes --since base --limit 500\n".repeat(3),
    )
    @fs.write_text(
      t.db + ".events",
      (
        #|{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"repeat"}
      ),
    )
    @fs.write_text(t.db + ".partial", "")
    assert_true(t.briefing(["tick"]) is { "unavailable": [_, _], .. })
    @fs.remove(t.db + ".partial")
    @fs.write_text(t.db + ".tracker", "")
    t.briefing(["tick"]) |> ignore
    t.once("idle") |> ignore
    let reads = "goal show 7\nissue show api 2\nissue show app 1\n"
    assert_eq(
      @fs.read_text(t.db + ".tracker"),
      "changes --since repeat --limit 500\n" +
      reads +
      "changes --since repeat --limit 500\n" +
      reads,
    )
    assert_false(@fs.exists(t.db + ".calls"))
  })
}

///|
async test "one unavailable mandate cannot block a healthy waiter or consume a later recovery" {
  trial(t => {
    t.link()
    @fs.write_text(
      t.db + ".issue",
      (
        #|{"checkout":"app","number":1,"status":"working","comments":[],"waits":[]}
      ),
    )
    for (id, source) in [("healthy", "app#1"), ("missing", "api#2")] {
      t.enroll(id)
      invoke(t.exe, t.db, [
        "report", id, "--key", "wait", "--revision", "1", "--fact", "waiting", "--next",
        "inspect build", "--status", "waiting",
      ])
      |> ignore
      t.briefing(["follow", id, "--source", source, "--revision", "2"])
      |> ignore
    }
    // Both links take their baseline; then the missing one changes, unreadable.
    t.briefing(["tick"]) |> ignore
    @fs.write_text(t.db + ".partial", "")
    @fs.write_text(
      t.db + ".events",
      (
        #|{"changes":[{"kind":"issue","checkout":"api","number":2}],"cursor":"a"}
      ),
    )
    @fs.write_text(t.db + ".tracker", "")
    for _ in 0..<3 {
      t.briefing(["tick"]) |> ignore
    }
    assert_false(@fs.read_text(t.db + ".tracker").contains("issue show app"))
    @fs.write_text(
      t.db + ".events",
      (
        #|{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"b"}
      ),
    )
    @fs.write_text(
      t.db + ".issue",
      (
        #|{"checkout":"app","number":1,"status":"closed","comments":[{"text":"R17"}],"waits":[]}
      ),
    )
    t.reply({
      "fact": "check pending",
      "status": "waiting",
      "next": "more evidence",
      "send": true,
      "command": "exit 1",
      "destination": "elsewhere",
    })
    t.briefing(["tick"]) |> ignore
    assert_true(t.once("waiting") is { "id": "healthy", .. })
    assert_true(@fs.read_text(t.db + ".prompt").contains("R17"))
    t.once("idle") |> ignore
    t.briefing(["acknowledge"]) |> ignore
    @fs.remove(t.db + ".partial")
    @fs.write_text(
      t.db + ".api",
      (
        #|{"checkout":"api","number":2,"status":"closed","reason":"landed as def","comments":[{"by":"owner","text":"def is the one to check"}],"waits":[]}
      ),
    )
    @fs.write_text(
      t.db + ".events",
      (
        #|{"changes":[],"cursor":"c"}
      ),
    )
    t.reply(checked)
    assert_true(t.once("verified") is { "id": "missing", .. })
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\neffect\n")
    assert_false(@fs.read_text(t.db + ".tracker").contains("moontractor"))
  })
}

///|
async test "a link unreadable at follow takes its first good read as its baseline" {
  trial(t => {
    t.enroll("verify")
    t.link()
    invoke(t.exe, t.db, [
      "report", "verify", "--key", "wait", "--revision", "1", "--fact", "awaiting build",
      "--next", "verify release", "--status", "waiting",
    ])
    |> ignore
    @fs.write_text(t.db + ".partial", "")
    t.briefing(["follow", "verify", "--source", "goal:7", "--revision", "2"])
    |> ignore
    assert_true(t.briefing(["tick"]) is { "unavailable": [_, ..], .. })
    @fs.remove(t.db + ".partial")
    t.briefing(["tick"]) |> ignore
    t.once("idle") |> ignore
    assert_false(
      @fs.exists(t.db + ".calls") &&
      @fs.read_text(t.db + ".calls").contains("run"),
    )
  })
}

///|
async test "steering withdraws the consented digest without changing any archived receipt" {
  crew_trial(t => {
    invoke(t.exe, t.db, create()) |> ignore
    t.sql("INSERT INTO submissions VALUES('old','{}','[]','covered')")
    t.briefing([
      "follow", "index", "--revision", "1", "--source", "local", "--digest", "--alerts",
    ])
    |> ignore
    t.clock(28800000L)
    assert_true(t.briefing(["tick"]) is { "status": "planned", .. })
    invoke(
      t.exe,
      t.db,
      [
        ..action("steer", 1, "redirect"),
        "--words",
        "new",
        "--scope",
        "local",
        "--outcome",
        "new",
        "--criterion",
        "verify",
        "--next",
        "go",
      ],
    )
    |> ignore
    assert_true(t.briefing(["show"]) is { "digest": [], "current": [_], .. })
    t.clock(115200000L)
    assert_eq(t.export_tasks(["briefing", "tick"]), "")
    assert_eq(
      t.rows("SELECT status FROM submissions ORDER BY rowid"),
      "covered\nwithdrawn\n",
    )
  })
}

///|
async test "digest prioritizes a deadline and carries overflow to another local day" {
  trial(t => {
    for id in ["a", "b", "c", "z"] {
      let deadline = if id == "z" { ["--deadline", "200000"] } else { [] }
      invoke(
        t.exe,
        t.db,
        [
          "create",
          id,
          "--key",
          "open",
          "--scope",
          "local",
          "--words",
          "test",
          "--outcome",
          "review",
          "--criterion",
          "check",
          "--next",
          "検".repeat(600),
          ..deadline,
        ],
      )
      |> ignore
      t.briefing([
        "follow", id, "--revision", "1", "--source", "local", "--digest",
      ])
      |> ignore
    }
    t.clock(28800000L)
    t.briefing(["tick"]) |> ignore
    let submitted = t.rows(
      "SELECT payload FROM submissions WHERE key='digest:1970-01-01'",
    )
    guard @json.parse(submitted)
      is {
        "changes": [{ "text": String(a), .. }, { "text": String(b), .. }],
        ..
      } else {
      fail(submitted)
    }
    assert_true(
      a.has_prefix("z ready due") && @utf8.encode(a + b).length() <= 4096,
    )
    // A store upgraded after delivery has marks for the lines that fit.
    t.sql(
      "INSERT INTO acknowledged SELECT json_extract(value,'$.id'),json_extract(value,'$.topic'),json_extract(value,'$.stamp') FROM submissions,json_each(marks)",
    )
    t.sql("UPDATE submissions SET status='delivered'")
    assert_true(t.briefing(["changes"]) is { "changes": [_, _], .. })
    assert_eq(t.export_tasks(["briefing", "tick"]), "")
    t.clock(115200000L)
    assert_true(t.briefing(["tick"]) is { "status": "planned", .. })
    assert_eq(
      t.rows(
        "SELECT json_array_length(marks) FROM submissions WHERE status='planned'",
      ),
      "2\n",
    )
    assert_eq(
      t.rows(
        "SELECT COUNT(*) FROM submissions,json_each(marks) WHERE json_extract(value,'$.id')='z'",
      ),
      "1\n",
    )
    t.briefing(["acknowledge"]) |> ignore
    assert_true(t.briefing(["changes"]) is { "changes": [], .. })
  })
}

///|
async test "a missed cut is found on refresh and a full change page takes a fresh fence" {
  trial(t => {
    t.link()
    t.enroll("check")
    invoke(t.exe, t.db, [
      "report", "check", "--revision", "1", "--key", "pending", "--fact", "landed",
      "--status", "waiting", "--next", "verify installed work",
    ])
    |> ignore
    t.briefing(["follow", "check", "--revision", "2", "--source", "goal:7"])
    |> ignore
    @fs.write_text(
      t.db + ".goal",
      (
        #|{"goal":7,"name":"migration","of":2,"state":"done","done":[{"issue":"app#1","finished":false},{"issue":"api#2","finished":true}]}
      ),
    )
    t.once("idle") |> ignore
    t.clock(1900000L)
    t.reply({
      "status": "waiting",
      "fact": "partial verification",
      "next": "await evidence",
    })
    t.once("waiting") |> ignore
    let prompt = @fs.read_text(t.db + ".prompt")
    assert_true(
      prompt.contains("api#2 finished in tracker") &&
      prompt.contains("app#1 unfinished"),
    )
    @fs.write_text(t.db + ".tracker", "")
    let backlog : Json = {
      "changes": Json::array(Array::make(500, { "kind": "other" })),
      "cursor": "page",
    }
    @fs.write_text(t.db + ".events", backlog.stringify())
    t.once("idle") |> ignore
    assert_eq(
      @fs.read_text(t.db + ".tracker"),
      "changes --since base --limit 500\nchanges --limit 0\ngoal show 7\nissue show api 2\nissue show app 1\n",
    )
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n")
  })
}

///|
async test "a linked change supplies fresh evidence without shortening a not-before" {
  trial(t => {
    t.link()
    t.enroll("index")
    t.briefing(["follow", "index", "--source", "app#1", "--revision", "1"])
    |> ignore
    t.reply({
      "fact": "still settling",
      "next": "Start",
      "status": "waiting",
      "wake_seconds": 5,
      "not_before": true,
    })
    t.once("unchanged") |> ignore
    @fs.write_text(
      t.db + ".events",
      (
        #|{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"next"}
      ),
    )
    @fs.write_text(
      t.db + ".issue",
      (
        #|{"checkout":"app","number":1,"status":"closed","comments":[{"text":"new sample"}],"waits":[]}
      ),
    )
    t.reply(checked)
    t.clock(1004999L)
    t.once("idle") |> ignore
    t.clock(1005000L)
    t.once("verified") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("new sample"))
  })
}
