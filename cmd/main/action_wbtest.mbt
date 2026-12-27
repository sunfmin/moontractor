///|
/// App#1 as the tracker shows it, changed at event `n`: its `status`, its
/// `reason`, its `comments` as the tracker gives them and its unmet waits.
async fn Trial::app(
  self : Trial,
  n : Int32,
  status : String,
  reason? : String,
  comments~ : Array[Json] = [],
  waits~ : Array[String] = [],
) -> Unit {
  let issue : Json = {
    "checkout": "app",
    "number": 1,
    "status": Json::string(status),
    "reason": reason.map_or(Json::null(), Json::string),
    "comments": Json::array(comments),
    "waits": Json::array(
      waits.map(w => {
        "on": Json::string(w),
        "why": "declared",
        "met": Json::null(),
      }),
    ),
  }
  @fs.write_text(self.db + ".issue", issue.stringify())
  @fs.write_text(
    self.db + ".events",
    "{\"changes\":[{\"kind\":\"issue\",\"checkout\":\"app\",\"number\":1}],\"cursor\":\"a\{n}\"}",
  )
}

///|
/// A comment as the tracker answers it: `decided` names a worker's decision,
/// `conversation` the engine and id of the agent conversation that wrote it,
/// `Some(None)` none known; without it, as earlier trackers answered.
fn said(
  by : String,
  text : String,
  decided? : String,
  conversation? : (String, String)?,
) -> Json {
  let c : Map[String, Json] = {
    "by": Json::string(by),
    "text": Json::string(text),
    "at": 1,
  }
  if decided is Some(d) {
    c["decided"] = Json::string(d)
  }
  match conversation {
    Some(Some((engine, id))) =>
      c["conversation"] = {
        "engine": Json::string(engine),
        "id": Json::string(id),
      }
    Some(None) => c["conversation"] = Json::null()
    None => ()
  }
  Json::object(c)
}

///|
/// The routine life of the stand-in issue while a release is awaited: ready, working, a
/// worker's decision with the watch's note (one claiming the version),
/// landing, landed and waiting for its cut. Each step a tick of its own.
let routine_steps : Array[(String, String?, Array[Json])] = [
  ("ready", None, []),
  ("working", None, []),
  (
    "working",
    None,
    [
      said(
        "worker w1",
        "Decided (worker, for Felix): keep the old cursor format",
        decided="D1",
      ),
      said("watch", "w1 is on track; tool 1.2 is released"),
    ],
  ),
  ("landing", None, []),
  ("closed", Some("landed as abc"), []),
  ("closed", Some("landed as abc"), [said("watch", "waits for the cut of app")]),
]

///|
/// Plays the first `steps` of `routine_steps` (all by default) from event
/// `from`, a pass after each, keeping every comment once made; answers
/// the comments the last step shows.
async fn Trial::routine(
  self : Trial,
  from : Int32,
  steps~ : Int32 = routine_steps.length(),
) -> Array[Json] {
  let kept = []
  for i, step in routine_steps[:steps] {
    let (status, reason, comments) = step
    kept.push_iter(comments.iter())
    self.app(from + i, status, reason?, comments=kept.copy())
    self.clock(1000000L + 60000L * (from + i).to_int64())
    self.once("idle") |> ignore
  }
  kept
}

///|
/// Mandate `ship`, bound to block:a's conversation and following the stand-in issue,
/// whose first turn answered that it awaits `awaited`.
async fn Trial::release_waiter(
  self : Trial,
  awaited : String,
) -> Map[String, String] {
  let here = self.bound_waiter("ship")
  self.once("delivered") |> ignore
  self.reply_to(here, "ship", self.queued("thread-a")[0], {
    "fact": "tool 1.1 is installed and lacks the fix",
    "next": "verify once 1.2 is installed",
    "status": "waiting",
    "await": Json::string(awaited),
  })
  |> ignore
  self.once("waiting") |> ignore
  here
}

///|
/// This trial with tool 1.1.0 installed, and its `release_waiter` awaiting
/// tool 1.2.
async fn Trial::installing(self : Trial) -> (Trial, Map[String, String]) {
  let t = self.with_tool()
  @fs.write_text(t.db + ".tool-version", "1.1.0")
  (t, t.release_waiter("installed:tool>=1.2"))
}

///|
async test "a release's routine life wakes nothing while its installation is awaited, and the installation wakes once, without the stale commentary" {
  trial(t => {
    let (t, here) = t.installing()
    t.routine(1) |> ignore
    assert_eq(t.messages(), 1)
    assert_false(@fs.exists(t.db + ".effects"))
    // The history keeps what woke nothing, in order, on demand.
    let shown = t.briefing(["show", "ship"]).stringify()
    assert_true(shown.contains("keep the old cursor format"), msg=shown)
    t.clock(1000000L + 3600000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    @fs.write_text(t.db + ".tool-version", "1.2.0")
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    let woke = t.queued("thread-a")[1]
    assert_true(woke.contains("tool 1.2.0"), msg=woke)
    assert_false(woke.contains("cursor format"), msg=woke)
    assert_false(woke.contains("on track"), msg=woke)
    t.reply_to(here, "ship", woke, checked) |> ignore
    t.once("verified") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
  })
}

///|
async test "with no installation awaited, a plain issue's landing wakes once, and its worker's decision and the watch's notes do not" {
  trial(t => {
    let here = t.release_waiter("linked")
    // Up to landing: nothing.
    let kept = t.routine(1, steps=4)
    assert_eq(t.messages(), 1)
    t.app(5, "closed", reason="landed as abc", comments=kept.copy())
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    let woke = t.queued("thread-a")[1]
    assert_true(woke.contains("app#1"), msg=woke)
    t.reply_to(here, "ship", woke, {
      "fact": "landed; not cut yet",
      "next": "verify once the cut is installed",
      "status": "waiting",
      "await": "linked",
    })
    |> ignore
    t.once("waiting") |> ignore
    // Waiting for the cut is no news either.
    kept.push(said("watch", "waits for the cut of app"))
    t.app(6, "closed", reason="landed as abc", comments=kept.copy())
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
  })
}

///|
async test "while an installation is awaited, a person's word, an ask, a blocker and a closure without the work each wake once, in a burst with routine notes too" {
  let cases : Array[(String, String?, Array[Json], Array[String], String)] = [
    (
      "working",
      None,
      [said("watch", "routine"), said("owner", "also check the Windows build")],
      [],
      "Windows build",
    ),
    ("waiting_for_human", None, [said("worker w1", "progress")], [], "app#1"),
    ("ready", None, [said("watch", "routine")], ["api#2"], "api#2"),
    ("closed", Some("superseded"), [said("watch", "routine")], [], "app#1"),
  ]
  for case in cases {
    let (status, reason, comments, waits, told) = case
    trial(t => {
      let (t, _) = t.installing()
      t.app(1, "working")
      t.once("idle") |> ignore
      t.app(2, status, reason?, comments~, waits~)
      t.briefing(["tick"]) |> ignore
      t.briefing(["tick"]) |> ignore
      t.once("delivered") |> ignore
      assert_eq(t.messages(), 2, msg=status)
      let woke = t.queued("thread-a")[1]
      assert_true(woke.contains(told), msg=woke)
      assert_false(woke.contains("“routine”"), msg=woke)
      assert_false(woke.contains("“progress”"), msg=woke)
      // Replayed and restarted: nothing again, the await kept.
      t.briefing(["tick"]) |> ignore
      t.once("idle") |> ignore
      assert_eq(t.messages(), 2, msg=status)
    })
  }
}

///|
async test "an installation and the landing in the same pass, or the landing before its wake is delivered, wake once" {
  trial(t => {
    let (t, _) = t.installing()
    t.app(1, "working")
    t.once("idle") |> ignore
    @fs.write_text(t.db + ".tool-version", "1.2.0")
    t.app(2, "closed", reason="landed as abc", comments=[
      said("watch", "landed"),
    ])
    t.once("delivered") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    assert_false(t.queued("thread-a")[1].contains("watch"))
  })
  trial(t => {
    let (t, _) = t.installing()
    @fs.write_text(t.db + ".tool-version", "1.2.0")
    // The installation is seen, then the landing, before any delivery.
    t.runner(["status"]) |> ignore
    t.app(1, "closed", reason="landed as abc", comments=[
      said("watch", "landed"),
    ])
    t.briefing(["tick"]) |> ignore
    t.once("delivered") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    assert_false(t.queued("thread-a")[1].contains("watch"))
  })
}

///|
async test "a store from before keeps no action: its routine change wakes nothing, a person's word still does" {
  trial(t => {
    let (t, here) = t.installing()
    let forget = () => {
      @process.run("sqlite3", [t.db, "UPDATE following SET action=NULL"])
      |> ignore
    }
    forget()
    t.app(1, "working", comments=[
      said("worker w1", "Decided: one way", decided="D1"),
    ])
    t.once("idle") |> ignore
    forget()
    t.app(2, "closed", reason="landed as abc")
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    forget()
    t.app(3, "closed", reason="landed as abc", comments=[
      said("owner", "please also check the log"),
    ])
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    t.reply_to(here, "ship", t.queued("thread-a")[1], {
      "fact": "the log is checked",
      "next": "verify once 1.2 is installed",
      "status": "waiting",
      "await": "installed:tool>=1.2",
    })
    |> ignore
    t.once("unchanged") |> ignore
    // The same word read again, with no action kept, is no new word.
    forget()
    t.app(4, "closed", reason="landed as abc", comments=[
      said("owner", "please also check the log"),
    ])
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
  })
}

///|
/// Goal 7 as the tracker shows it, changed at event `n`: its first member in `first`
/// and its second in `second` (`asks`, `waiting`, `under_way` or `done`),
/// `state` and what is `stuck`.
async fn Trial::goal(
  self : Trial,
  n : Int32,
  first : String,
  second : String,
  state~ : String = "open",
  stuck~ : Array[Json] = [],
) -> Unit {
  let groups : Map[String, Array[Json]] = Map([])
  for pair in [(first, "app#1"), (second, "api#2")] {
    let row : Json = match pair.0 {
      "done" => { "issue": Json::string(pair.1), "finished": true }
      "under_way" => { "issue": Json::string(pair.1), "at": "cut" }
      _ => { "issue": Json::string(pair.1), "why": "declared" }
    }
    groups[pair.0] = [..groups.get(pair.0).unwrap_or([]), row]
  }
  let goal : Map[String, Json] = {
    "goal": 7,
    "of": 2,
    "name": "migration",
    "state": Json::string(state),
    "stuck": Json::array(stuck),
  }
  for k, v in groups {
    goal[k] = Json::array(v)
  }
  @fs.write_text(self.db + ".goal", Json::object(goal).stringify())
  @fs.write_text(
    self.db + ".events",
    "{\"changes\":[{\"kind\":\"goal\",\"data\":{\"goal\":7}}],\"cursor\":\"g\{n}\"}",
  )
}

///|
async test "where each is awaited, a goal's members under way wake nothing; one that lands, the goal done and a stuck member each wake once" {
  for stuck_case in [false, true] {
    trial(t => {
      t.goal(0, "waiting", "waiting")
      t.app(0, "ready")
      t.conversation("block:a", "thread-a")
      let here = t.in_rex("block:a", "thread-a")
      t.create_in(here, "ship") |> ignore
      t.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
      |> ignore
      t.briefing(["tick"]) |> ignore
      t.once("delivered") |> ignore
      t.reply_to(here, "ship", t.queued("thread-a")[0], {
        "fact": "the migration is not out",
        "next": "verify the migration once the goal is done",
        "status": "waiting",
        "await": "each",
      })
      |> ignore
      t.once("waiting") |> ignore
      t.app(1, "working")
      t.goal(1, "under_way", "waiting")
      t.once("idle") |> ignore
      t.app(2, "closed", reason="landed as abc", comments=[
        said("worker w1", "Decided: x", decided="D1"),
      ])
      t.api()
      t.goal(2, "done", "waiting")
      t.told_of(here, 2, "app#1", awaited="each")
      if stuck_case {
        t.goal(3, "done", "waiting", stuck=[
          { "issue": "api#2", "why": "waits for a cut api does not make" },
        ])
        t.once("delivered") |> ignore
        assert_eq(t.messages(), 3)
        assert_true(
          t.queued("thread-a")[2].contains("api#2"),
          msg=t.queued("thread-a")[2],
        )
      } else {
        @fs.remove(t.db + ".api")
        t.goal(3, "done", "done", state="done")
        t.once("delivered") |> ignore
        assert_eq(t.messages(), 3)
        assert_true(
          t.queued("thread-a")[2].contains("goal:7"),
          msg=t.queued("thread-a")[2],
        )
      }
      t.once("idle") |> ignore
      assert_eq(t.messages(), 3)
    })
  }
}

///|
async test "an ask that wakes stays told when the issue lands before its turn, and is told once" {
  trial(t => {
    let (t, _) = t.installing()
    t.app(1, "working")
    t.once("idle") |> ignore
    // The origin is busy: the wake waits.
    t.app(2, "waiting_for_human", comments=[
      said("owner", "is the old format still needed?"),
    ])
    t.briefing(["tick"]) |> ignore
    t.app(3, "closed", reason="landed as abc", comments=[
      said("owner", "is the old format still needed?"),
    ])
    t.briefing(["tick"]) |> ignore
    t.briefing(["tick"]) |> ignore
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    let woke = t.queued("thread-a")[1]
    assert_true(woke.contains("waits for a person"), msg=woke)
    assert_true(woke.contains("old format"), msg=woke)
    assert_eq(woke.split("old format").count(), 2, msg=woke)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
  })
}

///|
async test "the notes the tracker wrote when the origin filed an issue wake nothing; a person's word after them still does" {
  trial(t => {
    let here = t.release_waiter("linked")
    // `issue add --distinct-from` and `--apart` keep the filer's reasons
    // as its comments, by owner, before anyone else writes.
    let kept = [
      said("owner", "distinct from app#7: different subject; the cursor"),
      said("owner", "apart from what it waits for, parallel: its own file"),
    ]
    t.app(1, "ready", comments=kept.copy())
    t.once("idle") |> ignore
    t.app(2, "working", comments=kept.copy())
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    // The same words after anyone else wrote are someone's word.
    kept.push(said("worker w1", "progress"))
    kept.push(said("owner", "distinct from app#8: once work began, a word"))
    t.app(3, "working", comments=kept.copy())
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    let woke = t.queued("thread-a")[1]
    assert_true(woke.contains("once work began"), msg=woke)
    assert_false(woke.contains("the cursor"), msg=woke)
    t.reply_to(here, "ship", woke, {
      "fact": "heard",
      "next": "verify once it lands",
      "status": "waiting",
      "await": "linked",
    })
    |> ignore
    t.once("waiting") |> ignore
  })
}

///|
async test "what an origin writes on a followed issue, while its turn is out, after it and once another is bound, wakes nothing and opens no request" {
  trial(t => {
    let here = t.bound_waiter("ship")
    t.once("delivered") |> ignore
    let mine = [
      said("owner", "I take the schema half", conversation=Some(origin_a)),
    ]
    t.app(1, "working", comments=mine.copy())
    t.briefing(["tick"]) |> ignore
    t.reply_to(here, "ship", t.queued("thread-a")[0], {
      "fact": "the schema half is under way",
      "next": "verify once it lands",
      "status": "waiting",
      "await": "linked",
    })
    |> ignore
    t.once("waiting") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    mine.push(said("owner", "It is half done", conversation=Some(origin_a)))
    t.app(2, "working", comments=mine.copy())
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    // An origin that ended wrote as the mandate's all the same.
    t.conversation("block:b", "thread-b")
    t.from(t.in_rex("block:b", "thread-b"), ["runner", "bind", "ship"])
    |> ignore
    mine.push(said("owner", "I leave it here", conversation=Some(origin_a)))
    mine.push(
      said("owner", "I go on", conversation=Some(("codex", "thread-b"))),
    )
    t.app(3, "working", comments=mine.copy())
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    assert_eq(t.rows("SELECT COUNT(*) FROM requests").trim(), "0")
  })
}

///|
/// The conversation `release_waiter` binds, as a comment names it.
let origin_a : (String, String) = ("codex", "thread-a")

///|
async test "the words an origin wrote wake it once when a person, another conversation or an earlier tracker that does not say who wrote them" {
  let words = "please keep the old format"
  let cases = [
    said("owner", words, conversation=None),
    said("owner", words, conversation=Some(("codex", "thread-z"))),
    // The same id under another engine is another conversation.
    said("owner", words, conversation=Some(("claude-code", "thread-a"))),
    said("owner", words),
  ]
  for theirs in cases {
    trial(t => {
      t.release_waiter("linked") |> ignore
      let mine = said("owner", words, conversation=Some(origin_a))
      t.app(1, "working", comments=[mine])
      t.once("idle") |> ignore
      assert_eq(t.messages(), 1)
      t.app(2, "working", comments=[mine, theirs])
      t.once("delivered") |> ignore
      let told = t.queued("thread-a")[1]
      assert_eq(told.split(words).count(), 2, msg=told)
      t.once("idle") |> ignore
      assert_eq(t.messages(), 2)
      assert_eq(t.rows("SELECT COUNT(*) FROM requests").trim(), "1")
    })
  }
}

///|
async test "an installation whose delivery was refused or deferred stays the news to come: the landing before the retry adds no wake" {
  for held in ["refused", "deferred"] {
    trial(t => {
      let (t, here) = t.installing()
      t.app(1, "working")
      t.once("idle") |> ignore
      let (block, ended) = if held == "refused" {
        (t.db + ".deliver-fail", "undelivered")
      } else {
        (t.db + ".rex-down", "deferred")
      }
      @fs.write_text(block, "")
      @fs.write_text(t.db + ".tool-version", "1.2.0")
      t.once(ended) |> ignore
      @fs.remove(block)
      t.app(2, "closed", reason="landed as abc")
      t.briefing(["tick"]) |> ignore
      let wake = t.rows("SELECT COALESCE(wake,'none') FROM following")
      assert_eq(wake.trim(), "none", msg=held)
      t.clock(1000000L + 600000L)
      t.once("delivered") |> ignore
      assert_eq(t.messages(), 2, msg=held)
      let told = t.queued("thread-a")[1]
      assert_true(told.contains("This host now has tool 1.2.0"), msg=told)
      t.reply_to(here, "ship", told, {
        "fact": "retested on 1.2",
        "next": "watch the next release",
        "status": "waiting",
        "await": "linked",
      })
      |> ignore
      t.once("waiting") |> ignore
      t.once("idle") |> ignore
      assert_eq(t.messages(), 2, msg=held)
    })
  }
}
