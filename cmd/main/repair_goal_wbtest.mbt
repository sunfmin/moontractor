///|
/// Mandate `ship`, bound to block:a's conversation and following `source`,
/// goal 7 of the app issue (`done` or open) set beside it, whose first turn
/// opened issue 1 of `fixes` and awaits `awaited`; the open app issue waits on `waits`.
async fn Trial::repair_beside(
  self : Trial,
  source : String,
  done~ : Bool = false,
  awaited~ : String = "linked",
  waits~ : Array[String] = [],
) -> Map[String, String] {
  if done {
    self.app(0, "closed", reason="landed as abc")
    self.goal_of(0, [("app#1", "finished")], state="done")
  } else {
    self.app(0, "working", waits~)
    self.goal_of(0, [("app#1", "under_way")])
  }
  self.conversation("block:a", "thread-a")
  let here = self.in_rex("block:a", "thread-a")
  self.create_in(here, "ship") |> ignore
  self.briefing(["follow", "ship", "--source", source, "--revision", "1"])
  |> ignore
  self.briefing(["tick"]) |> ignore
  self.once("delivered") |> ignore
  self.reply_to(here, "ship", self.queued("thread-a")[0], {
    "fact": "restart replays from zero",
    "next": "follow the repair",
    "status": "waiting",
    "await": Json::string(awaited),
  })
  |> ignore
  self.once("waiting") |> ignore
  self.archived_repair("ship", 1, "Retry loses the cursor on restart")
  assert_eq(self.following(), ["fixes#1"])
  here
}

///|
/// The repairs `ship` follows beside its source.
async fn Trial::following(self : Trial) -> Array[String] {
  guard self.briefing(["show", "ship"]) is { "repairs": repairs, .. } else {
    fail("no repairs")
  }
  let repairs : Map[String, Array[String]] = @json.from_json(repairs)
  repairs.get("ship").unwrap_or([])
}

///|
/// How often one briefing tick, a process of its own, reads issue 1 of `fixes`.
async fn Trial::tick_reads(self : Trial) -> Int32 {
  let path = self.db + ".tracker"
  @fs.write_text(path, "")
  self.briefing(["tick"]) |> ignore
  @fs.read_text(path).split("\n").filter(l => l == "issue show fixes 1").count()
}

///|
/// Delivers the one wake due, the `n`th message, naming `topic`; `here`
/// answers that it waits on, and replays and restarts add no message.
async fn Trial::told_of(
  self : Trial,
  here : Map[String, String],
  n : Int32,
  topic : String,
  awaited~ : String = "linked",
) -> Unit {
  self.once("delivered") |> ignore
  assert_eq(self.messages(), n)
  let woke = self.queued("thread-a")[n - 1]
  assert_true(woke.contains(topic), msg=woke)
  self.reply_to(here, "ship", woke, {
    "fact": Json::string("read message \{n}"),
    "next": Json::string("verify what message \{n} leaves open"),
    "status": "waiting",
    "await": Json::string(awaited),
  })
  |> ignore
  self.once("waiting") |> ignore
  for _ in 0..<2 {
    self.briefing(["tick"]) |> ignore
    self.once("idle") |> ignore
  }
  assert_eq(self.messages(), n)
}

///|
async test "a repair beside a goal, open or done, or beside an issue wakes once when it closes, landed or not, and is then followed no more" {
  // Each source with and without work seen before the closure, and each of
  // the two ways to close both with such work and without: no case turns on
  // all three at once.
  trials(
    [
      ("goal:7", false, ["working"], "landed as abc"),
      ("goal:7", false, [], "superseded"),
      ("goal:7", true, ["working"], "superseded"),
      ("goal:7", true, [], "landed as abc"),
      ("app#1", false, ["working"], "landed as abc"),
      ("app#1", false, [], "superseded"),
    ],
    (t, c) => {
      let (source, done, before, reason) = c
      let here = t.repair_beside(source, done~)
      for status in before {
        t.repair_moves(1, status, "r1")
        assert_eq(t.tick_reads(), 1)
        t.once("idle") |> ignore
      }
      t.repair_moves(1, "closed", "r2", reason~)
      // Read twice alike before its pickup, each by a fresh process.
      assert_eq(t.tick_reads(), 1)
      assert_eq(t.tick_reads(), 1)
      assert_eq(t.messages(), 1)
      assert_eq(t.following(), ["fixes#1"])
      t.told_of(here, 2, "fixes#1")
      assert_eq(t.following(), [])
      t.repair_moves(1, "closed", "r3", reason~)
      assert_eq(t.tick_reads(), 0)
      t.once("idle") |> ignore
      assert_eq(t.messages(), 2)
    },
  )
}

///|
async test "a repair that is a goal's member too is read once a pass and wakes once as it lands, its cut adds nothing, and the goal done with it is one wake" {
  let landed_first = async fn(t : Trial) {
    let here = t.repair_beside("goal:7")
    t.goal_of(1, [("app#1", "under_way"), ("fixes#1", "under_way")])
    t.repair_moves(1, "working", "r1")
    assert_eq(t.tick_reads(), 1)
    t.once("idle") |> ignore
    t.goal_of(2, [("app#1", "under_way"), ("fixes#1", "cut")])
    // The goal read ahead of the issue, still open: not landed yet.
    t.repair_moves(1, "working", "r1b")
    assert_eq(t.tick_reads(), 1)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    t.repair_moves(1, "closed", "r2", reason="landed as abc")
    assert_eq(t.tick_reads(), 1)
    t.told_of(here, 2, "fixes#1")
    t.goal_of(3, [("app#1", "under_way"), ("fixes#1", "finished")])
    assert_eq(t.tick_reads(), 1)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    t.app(4, "closed", reason="landed as abc")
    t.goal_of(4, [("app#1", "finished"), ("fixes#1", "finished")], state="done")
    t.told_of(here, 3, "goal:7")
  }
  let landed_with = async fn(t : Trial) {
    let here = t.repair_beside("goal:7")
    t.app(1, "closed", reason="landed as abc")
    t.goal_of(1, [("app#1", "finished"), ("fixes#1", "finished")], state="done")
    t.repair_moves(1, "closed", "r1", reason="landed as abc")
    assert_eq(t.tick_reads(), 1)
    t.told_of(here, 2, "fixes#1")
  }
  trials([landed_first, landed_with], (t, body) => body(t))
}

///|
async test "beside a followed repair, work only a wait of a goal's member reaches wakes nothing as it lands, and the member wakes once" {
  trial(t => {
    t.api()
    let here = t.repair_beside("goal:7", awaited="each", waits=["api#2"])
    t.repair_moves(1, "working", "r1")
    t.once("idle") |> ignore
    // The stand-in's api issue, kept no more, has landed.
    @fs.remove(t.db + ".api")
    t.goal_of(1, [("app#1", "under_way")])
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    t.app(2, "closed", reason="landed as abc", waits=["api#2"])
    t.goal_of(2, [("app#1", "finished")])
    t.told_of(here, 2, "app#1")
    t.repair_moves(1, "closed", "r2", reason="landed as abc")
    t.told_of(here, 3, "fixes#1")
  })
}

///|
async test "while an installation is awaited beside a goal, a repair landing wakes nothing and the installation wakes once" {
  trials([false, true], (t, done) => {
    let t = t.with_tool()
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    let here = t.repair_beside("goal:7", done~, awaited="installed:tool>=1.2")
    t.repair_moves(1, "working", "r1")
    t.once("idle") |> ignore
    t.repair_moves(1, "closed", "r2", reason="landed as abc")
    assert_eq(t.tick_reads(), 1)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    @fs.write_text(t.db + ".tool-version", "1.2.0")
    t.told_of(here, 2, "tool 1.2.0")
  })
}
