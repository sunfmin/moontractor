///|
/// Goal 7 as the tracker shows it at event `n`: each member's issue and its
/// group (`asks`, `waiting`, `under_way`, `done`, or `cut` for one under way
/// that waits for its cut and `finished` for one done with its work), its
/// `state` and what is `stuck`; the app and api issues changed with it.
async fn Trial::goal_of(
  self : Trial,
  n : Int32,
  members : Array[(String, String)],
  state~ : String = "open",
  stuck~ : Array[Json] = [],
) -> Unit {
  let goal : Map[String, Json] = {
    "goal": 7,
    "of": Json::number(members.length().to_double()),
    "name": "migration",
    "state": Json::string(state),
    "stuck": Json::array(stuck),
  }
  let groups : Map[String, Array[Json]] = Map([])
  for m in members {
    let (issue, group) = m
    let (group, row) : (String, Json) = match group {
      "under_way" => (group, { "issue": Json::string(issue), "at": "working" })
      "cut" => ("under_way", { "issue": Json::string(issue), "at": "cut" })
      "done" => (group, { "issue": Json::string(issue), "finished": false })
      "finished" => ("done", { "issue": Json::string(issue), "finished": true })
      _ => (group, { "issue": Json::string(issue), "why": "declared" })
    }
    groups[group] = [..groups.get(group).unwrap_or([]), row]
  }
  for k, v in groups {
    goal[k] = Json::array(v)
  }
  @fs.write_text(self.db + ".goal", Json::object(goal).stringify())
  @fs.write_text(
    self.db + ".events",
    "{\"changes\":[{\"kind\":\"goal\",\"data\":{\"goal\":7}},{\"kind\":\"issue\",\"checkout\":\"app\",\"number\":1},{\"kind\":\"issue\",\"checkout\":\"api\",\"number\":2}],\"cursor\":\"f\{n}\"}",
  )
}

///|
/// Api#2 as the tracker shows it: working, with `comments`.
async fn Trial::api(self : Trial, comments~ : Array[Json] = []) -> Unit {
  let issue : Json = {
    "checkout": "api",
    "number": 2,
    "status": "working",
    "reason": Json::null(),
    "comments": Json::array(comments),
    "waits": [],
  }
  @fs.write_text(self.db + ".api", issue.stringify())
}

///|
/// Fixes#1, work outside goal 7, open.
async fn Trial::outside(self : Trial) -> Unit {
  @fs.write_text(self.db + ".fixes.1.status", "ready")
  @fs.write_text(self.db + ".fixes.1.title", "Outside work")
}

///|
/// The note that split the app issue out of the api issue, as the owner
/// wrote it.
let split_note : String = "split from api#2: the schema half goes first"

///|
/// Mandate `ship` in block:a's conversation, following goal 7 of the api issue
/// alone, working (with `api_comments`), whose first turn awaits tool
/// 1.2 with tool 1.1.0 installed.
async fn Trial::goal_waiter(
  self : Trial,
  api_comments~ : Array[Json] = [],
) -> (Trial, Map[String, String]) {
  let t = self.with_tool()
  @fs.write_text(t.db + ".tool-version", "1.1.0")
  t.outside()
  t.api(comments=api_comments)
  t.goal_of(0, [("api#2", "under_way")])
  t.conversation("block:a", "thread-a")
  let here = t.in_rex("block:a", "thread-a")
  t.create_in(here, "ship") |> ignore
  t.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
  |> ignore
  t.briefing(["tick"]) |> ignore
  t.clock(1000000L)
  t.once("delivered") |> ignore
  t.still_waiting(
    here, 0, "tool 1.1 is installed and lacks the migration", "waiting",
  )
  (t, here)
}

///|
/// Answers message `n` to `here` as a conversation that still waits for
/// tool 1.2 having seen `fact`; the next pass applies it as `outcome`.
async fn Trial::still_waiting(
  self : Trial,
  here : Map[String, String],
  n : Int32,
  fact : String,
  outcome : String,
) -> Unit {
  self.reply_to(here, "ship", self.queued("thread-a")[n], {
    "fact": Json::string(fact),
    "next": "verify once 1.2 is installed",
    "status": "waiting",
    "await": "installed:tool>=1.2",
  })
  |> ignore
  self.once(outcome) |> ignore
}

///|
async test "a goal's new member wakes nothing for the order it was filed in or a note already heard, and once for a word or an ask; a new blocker, stuck or closure without its work is told with the next message" {
  let note = said("owner", split_note)
  let cases : Array[
    (String, String, Array[String], Array[Json], Array[Json], Int32),
  ] = [
    ("plain", "ready", [], [], [], 1),
    ("a wait on a member", "ready", ["api#2"], [], [], 1),
    ("a wait on a member's cut", "ready", ["api#2@cut"], [], [], 1),
    ("a note already heard", "ready", [], [note], [], 1),
    ("both", "ready", ["api#2"], [note], [], 1),
    ("a wait outside the goal", "ready", ["fixes#1"], [], [], 1),
    (
      "a word not heard",
      "ready",
      ["api#2"],
      [note, said("owner", "also check the Windows build")],
      [],
      2,
    ),
    ("an ask", "waiting_for_human", ["api#2"], [note], [], 2),
    (
      "stuck",
      "ready",
      ["api#2"],
      [note],
      [{ "issue": "app#1", "why": "waits for a cut app does not make" }],
      1,
    ),
    ("closed without its work", "closed", [], [note], [], 1),
  ]
  for case in cases {
    let (name, status, waits, comments, stuck, expected) = case
    trial(t => {
      let (t, here) = t.goal_waiter(api_comments=[said("owner", split_note)])
      t.clock(1060000L)
      t.app(
        1,
        status,
        reason?=if status == "closed" { Some("superseded") } else { None },
        comments~,
        waits~,
      )
      let group = match status {
        "waiting_for_human" => "asks"
        "closed" => "done"
        _ => "waiting"
      }
      t.goal_of(1, [("api#2", "under_way"), ("app#1", group)], stuck~)
      let first = t.pass()
      assert_eq(t.messages(), expected, msg=name + first.stringify())
      if expected == 2 {
        t.still_waiting(here, 1, "seen", "unchanged")
      }
      // Read again, by a process of its own, it is told no more.
      t.clock(1120000L)
      t.briefing(["tick"]) |> ignore
      t.once("idle") |> ignore
      assert_eq(t.messages(), expected, msg=name)
      // Its evidence is kept whether it woke or not.
      let shown = t.briefing(["show", "ship"]).stringify()
      assert_true(shown.contains("app#1"), msg=name + shown)
      // The installation is awaited still, and wakes once.
      @fs.write_text(t.db + ".tool-version", "1.2.0")
      t.clock(1180000L)
      t.once("delivered") |> ignore
      assert_eq(t.messages(), expected + 1, msg=name)
      assert_true(
        t.queued("thread-a")[expected].contains("tool 1.2.0"),
        msg=name,
      )
      if ["a wait outside the goal", "stuck", "closed without its work"].contains(
          name,
        ) {
        assert_true(t.queued("thread-a")[expected].contains("app#1"), msg=name)
      }
    })
  }
}

///|
async test "after a new member's quiet first read, a later wait on it is told with the owner's request, which wakes once" {
  trial(t => {
    let (t, here) = t.goal_waiter(api_comments=[said("owner", split_note)])
    let note = said("owner", split_note)
    let members = [("api#2", "under_way"), ("app#1", "waiting")]
    t.clock(1060000L)
    t.app(1, "ready", comments=[note], waits=["api#2"])
    t.goal_of(1, members)
    t.once("idle") |> ignore
    t.clock(1120000L)
    t.app(2, "ready", comments=[note], waits=["api#2", "fixes#1"])
    t.goal_of(2, members)
    t.once("idle") |> ignore
    t.clock(1180000L)
    t.app(3, "ready", comments=[note, said("owner", "also check Windows")], waits=[
      "api#2", "fixes#1",
    ])
    t.goal_of(3, members)
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    let told = t.queued("thread-a")[1]
    assert_true(
      told.contains("also check Windows") && told.contains("fixes#1"),
      msg=told,
    )
    t.still_waiting(here, 1, "app#1 waits for fixes#1 too", "unchanged")
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
  })
}

///|
async test "a store from before keeps no action: a worker's decision beside a wait it named, or a wait met beside a note it heard, wakes nothing; a new wait or word does" {
  let note = said("owner", split_note)
  let decision = said(
    "worker w1",
    "Decided (worker, for Felix): keep the old cursor format",
    decided="D1",
  )
  let cases : Array[(String, Array[String], Array[Json], Int32)] = [
    ("a decision beside the wait", ["api#2"], [note, decision], 2),
    ("the wait met beside the note", [], [note], 2),
    ("a new wait", ["api#2", "fixes#1"], [note], 3),
    ("a new word", ["api#2"], [note, said("owner", "check the log too")], 3),
  ]
  for case in cases {
    let (name, waits, comments, expected) = case
    trial(t => {
      let (t, here) = t.installing()
      t.outside()
      // Read by the build from before: the wait and the note woke it once.
      t.app(1, "working", comments=[note], waits=["api#2"])
      t.once("delivered") |> ignore
      t.still_waiting(here, 1, "app#1 waits for api#2", "unchanged")
      @process.run("sqlite3", [t.db, "UPDATE following SET action=NULL"])
      |> ignore
      t.app(2, "working", comments~, waits~)
      t.once(if expected == 2 { "idle" } else { "delivered" }) |> ignore
      assert_eq(t.messages(), expected, msg=name)
      t.once("idle") |> ignore
      assert_eq(t.messages(), expected, msg=name)
    })
  }
}

///|
async test "an owner's request that only starts like a filing note wakes once, told once, before the installation; a note in full, of any kind, wakes nothing" {
  let notes = [
    "distinct from app#7: the cursor", "distinct from app#7: the cursor\ndistinct from app#8: the export",
    "apart from what it waits for, parallel: its own file", "apart from what it waits for, sooner: of use alone",
    "apart from what it waits for, must: another checkout",
  ]
  let requests = [
    "distinct from yesterday, please check build #12", "apart from what it waits for, please verify the export",
  ]
  for text in [..notes, ..requests] {
    let woken = if requests.contains(text) { 1 } else { 0 }
    trial(t => {
      let (t, here) = t.goal_waiter()
      let members = [("api#2", "under_way"), ("app#1", "waiting")]
      t.clock(1060000L)
      t.app(1, "ready", comments=[said("owner", text)], waits=["api#2"])
      t.goal_of(1, members)
      t.pass() |> ignore
      assert_eq(t.messages(), 1 + woken, msg=text)
      if woken == 1 {
        t.still_waiting(here, 1, "heard", "unchanged")
      }
      t.clock(1120000L)
      t.briefing(["tick"]) |> ignore
      t.once("idle") |> ignore
      assert_eq(t.messages(), 1 + woken, msg=text)
      @fs.write_text(t.db + ".tool-version", "1.2.0")
      t.clock(1180000L)
      t.once("delivered") |> ignore
      let messages = t.queued("thread-a")
      assert_eq(messages.length(), 2 + woken, msg=text)
      assert_eq(messages.join("\n").split(text).count(), 1 + woken, msg=text)
    })
  }
}

///|
async test "a request an earlier build took for a filing note is told once, and the one it did deliver is not told again" {
  trial(t => {
    let (t, here) = t.goal_waiter()
    let members = [("api#2", "under_way"), ("app#1", "waiting")]
    let delivered = said("owner", "also check Windows")
    // What the earlier build kept: the request after the dropped one alone.
    t.clock(1060000L)
    t.app(1, "ready", comments=[delivered], waits=["api#2"])
    t.goal_of(1, members)
    t.once("delivered") |> ignore
    t.still_waiting(here, 1, "heard", "unchanged")
    let dropped = "distinct from yesterday, please check build #12"
    t.clock(1120000L)
    t.app(2, "ready", comments=[said("owner", dropped), delivered], waits=[
      "api#2",
    ])
    t.goal_of(2, members)
    t.once("delivered") |> ignore
    let woke = t.queued("thread-a")[2]
    assert_true(woke.contains(dropped), msg=woke)
    assert_false(woke.contains("also check Windows"), msg=woke)
    t.still_waiting(here, 2, "heard both", "unchanged")
    t.clock(1180000L)
    t.briefing(["tick"]) |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), 3)
  })
}
