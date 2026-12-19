///|
async fn Trial::briefing(
  self : Trial,
  args : Array[String],
  exit~ : Int32 = 0,
) -> Json {
  let result = @process.run(
    self.exe,
    ["--db", self.db, "briefing", ..args],
    extra_env=outside_rex({ "TZ": "UTC", "PATH": self.path, "TRIAL": self.db }),
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  let text = result.stdout_text()
  assert_eq(result.exit_code, exit, msg=text + result.stderr_text())
  let answer : @core.Answer = @json.from_json(@json.parse(text))
  assert_eq(ToJson::to_json(answer), @json.parse(text))
  @json.parse(text)
}

///|
async test "briefing reads leave acknowledgement and the local plan alone without Factorium" {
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
async fn Trial::receipt(self : Trial, key : String, status : String) -> Unit {
  let answer : Json = {
    "key": Json::string(key),
    "status": Json::string(status),
    "duplicate": false,
  }
  @fs.write_text(self.db + ".receipt", answer.stringify())
}

///|
async test "one morning digest survives a lost reply and only delivery advances its marks" {
  trial(t => {
    invoke(t.exe, t.db, create()) |> ignore
    t.briefing([
      "follow", "index", "--source", "local", "--digest", "--revision", "1",
    ])
    |> ignore
    t.clock(28799999L)
    t.briefing(["tick"]) |> ignore
    assert_false(@fs.exists(t.db + ".tracker"))
    let key = "digest:1970-01-01"
    t.receipt(key, "queued")
    t.clock(28800000L)
    @fs.write_text(t.db + ".crash", "")
    assert_true(t.briefing(["tick"]) is { "status": "prepared", .. })
    let frozen = @fs.read_text(t.db + ".accepted")
    assert_true(
      @json.parse(frozen)
      is {
        "kind": "digest",
        "date": "1970-01-01",
        "changes": [{ "text": String(_), .. }],
        ..
      },
    )
    @fs.remove(t.db + ".crash")
    t.briefing(["tick"]) |> ignore
    assert_true(
      t.briefing(["changes"])
      is { "changes": [_], "receipts": [{ "status": "queued", .. }], .. },
    )
    t.receipt(key, "delivered")
    t.briefing(["tick"]) |> ignore
    assert_true(
      t.briefing(["changes"])
      is { "changes": [], "receipts": [{ "status": "delivered", .. }], .. },
    )
    t.clock(115200000L)
    t.briefing(["tick"]) |> ignore
    assert_eq(@fs.read_text(t.db + ".queue"), "accepted\n")
    assert_eq(
      @fs.read_text(t.db + ".tracker"),
      "moontractor submit\nmoontractor submit\nmoontractor receipt " +
      key +
      "\n",
    )
    invoke(t.exe, t.db, measured()) |> ignore
    t.clock(129600000L)
    t.briefing(["tick"]) |> ignore
    assert_eq(@fs.read_text(t.db + ".submitted"), frozen)
  })
}

///|
async test "alerts require consent and preserve exact card coverage and intent" {
  trial(t => {
    invoke(t.exe, t.db, create()) |> ignore
    let alert = [
      "alert", "index", "--revision", "1", "--key", "a7", "--text", "Choose", "--recommend",
      "hold", "--without", "delay", "--card", "ask:app#1@20", "--reason",
    ]
    t.briefing([..alert, "action"], exit=2) |> ignore
    t.briefing([
      "follow", "index", "--source", "local", "--alerts", "--revision", "1",
    ])
    |> ignore
    t.briefing([..alert, "progress"], exit=2) |> ignore
    t.receipt("alert:a7", "covered")
    for _ in 0..<2 {
      assert_true(
        t.briefing([..alert, "action"]) is { "status": "covered", .. },
      )
    }
    t.briefing([..alert, "requested"], exit=2) |> ignore
    let body = @fs.read_text(t.db + ".accepted")
    assert_true(
      @json.parse(body)
      is {
        "kind": "alert",
        "reason": "action",
        "id": "a7",
        "card": "ask:app#1@20",
        "text": "Choose\nRecommend hold\nWithout an answer delay",
        ..
      },
    )
    assert_eq(@fs.read_text(t.db + ".tracker"), "moontractor submit\n")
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
async test "existing goal cards cover only matching changes and steering retires consent" {
  trial(t => {
    invoke(t.exe, t.db, create()) |> ignore
    t.link()
    t.briefing([
      "follow", "index", "--revision", "1", "--source", "goal:7", "--digest", "--alerts",
    ])
    |> ignore
    t.briefing(["acknowledge"]) |> ignore
    @fs.write_text(
      t.db + ".goal",
      (
        #|{"goal":7,"of":2,"name":"migration","state":"done","done":[{"issue":"app#1","finished":false},{"issue":"api#2","finished":true}]}
      ),
    )
    @fs.write_text(
      t.db + ".cards",
      (
        #|{"changes":[{"event":"Queued","data":{"key":"goal-done:7/1"}},{"event":"NoticeSent","data":{"key":"goal-done:7/2"}}],"cursor":"c"}
      ),
    )
    t.clock(28800000L)
    t.receipt("digest:1970-01-01", "covered")
    assert_true(t.briefing(["tick"]) is { "status": "covered", .. })
    let accepted = @json.parse(@fs.read_text(t.db + ".accepted"))
    assert_true(
      accepted
      is {
        "changes": [
          { "card": "goal-done:7/2", .. },
          { "card": "goal-done:7/2", .. },
        ],
        ..
      },
      msg=accepted.stringify(),
    )
    assert_true(t.briefing(["changes"]) is { "changes": [], .. })
    assert_true(
      invoke(t.exe, t.db, ["show", "index"])
      is { "mandate": { "missing": [_, _], "revision": 1, .. }, .. },
    )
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
    @fs.write_text(t.db + ".tracker", "")
    t.clock(115200000L)
    t.briefing(["tick"]) |> ignore
    assert_eq(@fs.read_text(t.db + ".tracker"), "")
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
    t.receipt("digest:1970-01-01", "delivered")
    t.briefing(["tick"]) |> ignore
    let submitted = @fs.read_text(t.db + ".accepted")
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
    assert_true(t.briefing(["changes"]) is { "changes": [_, _], .. })
    t.briefing(["tick"]) |> ignore
    @fs.remove(t.db + ".accepted")
    t.clock(115200000L)
    t.receipt("digest:1970-01-02", "delivered")
    t.briefing(["tick"]) |> ignore
    assert_true(t.briefing(["changes"]) is { "changes": [], .. })
    assert_eq(@fs.read_text(t.db + ".queue"), "accepted\naccepted\n")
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

///|
/// One page of Factorium's notice stream: `name` is "" for the read from the
/// log's start, else ".<cursor>" for the read after that cursor.
async fn Trial::notices(
  self : Trial,
  name : String,
  keys : Array[String],
  cursor : String,
) -> Unit {
  let page : Json = {
    "changes": Json::array(
      keys.map(k => {
        let event : Json = {
          "event": "Queued",
          "data": { "key": Json::string(k) },
        }
        event
      }),
    ),
    "cursor": Json::string(cursor),
  }
  @fs.write_text(self.db + ".cards" + name, page.stringify())
}

///|
/// Other repos' asks filling a page, none of them this mandate's.
fn crowd() -> Array[String] {
  Array::makei(500, i => "ask:demo#\{i + 1}@123")
}

///|
/// A local mandate following an issue that waits for the owner, with its
/// digest due at 08:00 and an independent local change beside the ask.
async fn Trial::asking(self : Trial) -> Unit {
  invoke(self.exe, self.db, create()) |> ignore
  @fs.write_text(
    self.db + ".issue",
    (
      #|{"checkout":"app","number":1,"status":"waiting_for_human","reason":"","comments":[],"waits":[]}
    ),
  )
  self.briefing([
    "follow", "index", "--source", "app#1", "--digest", "--revision", "1",
  ])
  |> ignore
  self.clock(28800000L)
  self.receipt("digest:1970-01-01", "queued")
  @fs.write_text(self.db + ".tracker", "")
}

///|
/// The digest Factorium accepted holds the ask, covered by its card, and the
/// uncovered local change, once.
async fn Trial::covered_once(self : Trial) -> Unit {
  let accepted = @json.parse(@fs.read_text(self.db + ".accepted"))
  assert_true(
    accepted
    is {
      "kind": "digest",
      "changes": [
        { "card": "ask:app#1@123", "text": String(ask), .. },
        { "text": String(mine), .. } as plain,
      ],
      ..
    } &&
    ask.has_prefix("index app#1 waiting_for_human") &&
    mine.has_prefix("index ") &&
    !(plain is { "card": _, .. }),
    msg=accepted.stringify(),
  )
  assert_eq(@fs.read_text(self.db + ".queue"), "accepted\n")
}

///|
fn reads(tracker : String, of : String) -> Array[String] {
  tracker
  .split("\n")
  .filter(l => l.contains(of))
  .map(l => l.to_owned())
  .collect()
}

///|
async test "a notice log of exactly one full page still finds a card queued after it" {
  trial(t => {
    t.asking()
    t.notices("", crowd(), "p1")
    t.notices(".p1", ["ask:app#1@123"], "p2")
    assert_true(t.briefing(["tick"]) is { "status": "queued", .. })
    t.covered_once()
    t.briefing(["tick"]) |> ignore
    assert_eq(@fs.read_text(t.db + ".queue"), "accepted\n")
    let tracker = @fs.read_text(t.db + ".tracker")
    assert_eq(reads(tracker, "notices"), [
      "changes --kind notices --limit 500", "changes --kind notices --since p1 --limit 500",
    ])
    assert_eq(reads(tracker, "moontractor").length(), 2, msg=tracker)
  })
}

///|
async test "notice catch-up is bounded and resumes after a stuck or failed page without a repeat" {
  trial(t => {
    t.asking()
    // The card comes first, so the pass that submits finds it among the
    // keys an earlier pass kept.
    t.notices("", ["ask:app#1@123", ..crowd()[1:]], "c1")
    for i in 1..<9 {
      t.notices(".c\{i}", crowd(), "c\{i + 1}")
    }
    let behind = t.briefing(["tick"])
    assert_true(
      behind is { "unavailable": ["notices:behind"], .. },
      msg=behind.stringify(),
    )
    t.notices(".c8", crowd(), "c8")
    let stuck = t.briefing(["tick"])
    assert_true(
      stuck is { "unavailable": ["notices"], .. },
      msg=stuck.stringify(),
    )
    @fs.remove(t.db + ".cards.c8")
    assert_true(t.briefing(["tick"]) is { "unavailable": ["notices"], .. })
    assert_false(@fs.exists(t.db + ".accepted"))
    t.notices(".c8", [], "c9")
    assert_true(t.briefing(["tick"]) is { "status": "queued", .. })
    t.covered_once()
    t.briefing(["tick"]) |> ignore
    let tracker = @fs.read_text(t.db + ".tracker")
    let notices = reads(tracker, "notices")
    assert_eq(notices.length(), 11, msg=tracker)
    assert_eq(notices.filter(l => !l.contains("--since")).length(), 1)
    assert_eq(notices.filter(l => l.contains("--since c8")).length(), 3)
  })
}

///|
async test "a notice cursor the log refuses drops the keys kept with it" {
  trial(t => {
    t.asking()
    t.notices("", ["ask:app#1@123", ..crowd()[1:]], "k1")
    assert_true(t.briefing(["tick"]) is { "unavailable": ["notices"], .. })
    @fs.write_text(
      t.db + ".cards.k1",
      (
        #|{"error":{"code":"bad_cursor","message":"no cursor of this log"}}
      ),
    )
    t.notices("", [], "k2")
    assert_true(t.briefing(["tick"]) is { "status": "queued", .. })
    let accepted = @fs.read_text(t.db + ".accepted")
    assert_false(accepted.contains("card"), msg=accepted)
    assert_eq(reads(@fs.read_text(t.db + ".tracker"), "notices"), [
      "changes --kind notices --limit 500", "changes --kind notices --since k1 --limit 500",
      "changes --kind notices --since k1 --limit 500", "changes --kind notices --limit 500",
    ])
  })
}
