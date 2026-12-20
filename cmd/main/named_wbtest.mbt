///|
/// Mandate `ship`, bound to block:a's conversation and following goal 7 of
/// the app issue, under way, with writes to `fixes` granted, whose first turn
/// answered `next` and awaits `awaited`; the first issue of `fixes` is open, outside the goal.
async fn Trial::beside_goal(
  self : Trial,
  next : String,
  awaited~ : String = "linked",
) -> Map[String, String] {
  self.outside()
  self.app(0, "working")
  self.goal_of(0, [("app#1", "under_way")])
  self.conversation("block:a", "thread-a")
  let here = self.in_rex("block:a", "thread-a")
  self.create_in(here, "ship") |> ignore
  self.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
  |> ignore
  self.runner(["grant", "ship", "--checkout", "fixes", "--revision", "1"])
  |> ignore
  self.briefing(["tick"]) |> ignore
  self.once("delivered") |> ignore
  self.answer_next(here, 0, next, awaited~)
  here
}

///|
/// `here` answers message `n` that it waits, its next step `next`.
async fn Trial::answer_next(
  self : Trial,
  here : Map[String, String],
  n : Int32,
  next : String,
  awaited~ : String = "linked",
) -> Unit {
  self.reply_to(here, "ship", self.queued("thread-a")[n], {
    "fact": Json::string("read message \{n}"),
    "next": Json::string(next),
    "status": "waiting",
    "await": Json::string(awaited),
  })
  |> ignore
  self.once("waiting") |> ignore
}

///|
/// Two more ticks and passes, each a fresh process, deliver nothing past
/// message `n`.
async fn Trial::quiet_at(self : Trial, n : Int32) -> Unit {
  for _ in 0..<2 {
    self.briefing(["tick"]) |> ignore
    self.once("idle") |> ignore
  }
  assert_eq(self.messages(), n)
}

///|
async test "an issue outside the goal that the last report's next step names wakes once within a pass after it closes, landed or not" {
  for next in ["Follow #1, then verify", "跟进fixes#1，合入后复测"] {
    for reason in ["landed as abc", "superseded"] {
      trial(t => {
        let here = t.beside_goal(next)
        t.quiet_at(1)
        let status = t.runner(["status"]).stringify()
        assert_true(status.contains("goal:7 and fixes#1"), msg=status)
        t.repair_moves(1, "working", "r1")
        t.once("idle") |> ignore
        t.repair_moves(1, "closed", "r2", reason~)
        t.once("delivered") |> ignore
        assert_eq(t.messages(), 2)
        let woke = t.queued("thread-a")[1]
        assert_true(woke.contains("fixes#1"), msg=woke)
        // Named again, closed as it is, it is no news.
        t.answer_next(here, 1, "fixes#1 is closed: verify the next trial")
        t.quiet_at(2)
      })
    }
  }
}

///|
async test "a named issue that closes before its first read wakes once; one closed before it was named, and one that does not exist, wake nothing and hold nothing up" {
  trial(t => {
    // Its closure is in the stream when the report that names it is applied.
    t.beside_goal("verify the app") |> ignore
    @process.run("sqlite3", [t.db, "UPDATE following SET wake=1"]) |> ignore
    t.once("delivered") |> ignore
    let here = t.in_rex("block:a", "thread-a")
    t.repair_moves(1, "closed", "r1", reason="landed as abc")
    t.answer_next(here, 1, "Follow fixes#1, then verify")
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 3)
    assert_true(t.queued("thread-a")[2].contains("fixes#1"))
  })
  trial(t => {
    let here = t.beside_goal("verify the app")
    t.repair_moves(1, "closed", "r1", reason="landed as abc")
    t.briefing(["tick"]) |> ignore
    @fs.write_text(t.db + ".events", "{\"changes\":[],\"cursor\":\"r2\"}")
    t.app(2, "working", comments=[said("owner", "look at the log")])
    t.once("delivered") |> ignore
    t.answer_next(here, 1, "as fixes#1 and fixes#99 and PR#4 did, verify app#1")
    t.quiet_at(2)
    // The goal is read on as before.
    t.app(3, "closed", reason="landed as abc")
    t.goal_of(3, [("app#1", "cut")])
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 3)
  })
}

///|
async test "while an installation is awaited, a named issue's landing and a goal member's wake nothing" {
  trial(t => {
    let t = t.with_tool()
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    let here = t.beside_goal(
      "Once fixes#1 is out, verify",
      awaited="installed:tool>=1.2",
    )
    t.quiet_at(1)
    t.repair_moves(1, "closed", "r1", reason="landed as abc")
    t.quiet_at(1)
    t.app(2, "closed", reason="landed as abc")
    t.goal_of(2, [("app#1", "cut")])
    t.quiet_at(1)
    @fs.write_text(t.db + ".tool-version", "1.2.0")
    t.told_of(here, 2, "tool 1.2.0")
  })
}

///|
async test "a goal member that lands wakes a waiting mandate once, its cut adding nothing, and members under way wake nothing" {
  trial(t => {
    t.api(comments=[])
    let here = t.beside_goal("verify the migration")
    t.app(1, "landing")
    t.goal_of(1, [("app#1", "under_way"), ("api#2", "waiting")])
    t.quiet_at(1)
    t.app(2, "closed", reason="landed as abc")
    t.goal_of(2, [("app#1", "cut"), ("api#2", "under_way")])
    t.told_of(here, 2, "app#1")
    t.goal_of(3, [("app#1", "finished"), ("api#2", "under_way")])
    t.quiet_at(2)
  })
}
