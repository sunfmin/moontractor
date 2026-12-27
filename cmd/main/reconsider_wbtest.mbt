///|
const DAY : Int64 = 86400000L

///|
/// Mandate `self`, proactive, following the stand-in issue and waiting for `awaited`, by
/// default the tool past 1.0.0, which never comes: its first turn reports an optimization of the
/// case `reference`, 2.0 s to 1.4 s, its criterion verified, the
/// compatibility path left untested; every later answer says nothing new,
/// after the landing `says` when given. App#1 lands at `landing` ms as
/// `sha`, unless None; two hours after, when `fillers` is above 0, the owner
/// reports that many waits naming nothing, and it lands again as
/// abcdef012345, the answer naming nothing. Passes every 15 minutes for the first 2 hours
/// and the 2 after it lands, every hour to the 12th, else every 3 hours, to day 9: a question's pace
/// is 15 minutes to 6 hours, so one due is told whichever pass comes next. Answers the messages typed to the origin.
async fn Trial::optimized(
  self : Trial,
  reference~ : String = "app bench healthy, 37 turns",
  landing? : Int64,
  says? : String,
  awaited~ : String = "installed:tool>1.0.0",
  sha~ : String = "96ed321c7cc8",
  fillers~ : Int32 = 0,
) -> Array[String] {
  let t = self.with_tool()
  t.explorer("self", policy="proactive", criteria=["The batch is faster"])
  @fs.write_text(t.db + ".tool-version", "1.0.0")
  let waits = merged(nothing, { "await": Json::string(awaited) })
  t.reply(
    merged(waits, {
      "fact": "batched the reads: 2.0 s to 1.4 s at equal quality",
      "check": 1,
      "validation": "measurement",
      "reference": Json::string(reference),
      "before": "2.0",
      "after": "1.4",
      "timing": "work",
      "quality": "equal",
      "unknowns": "the fallback path without rex do",
      "unchanged": false,
    }),
  )
  t.once("waiting") |> ignore
  t.reply(waits)
  let mut at = 1000000L + 900000L
  let mut landed = false
  let mut filled = false
  while at <= 1000000L + 9L * DAY {
    if !landed && landing is Some(l) && at >= l {
      t.app(1, "landing")
      t.clock(at)
      t.once("idle") |> ignore
      t.app(2, "closed", reason="landed as \{sha}")
      if says is Some(fact) {
        t.reply(merged(waits, { "fact": Json::string(fact) }))
      }
      landed = true
    }
    if !filled && landing is Some(l) && at >= l + 2L * HOUR {
      for i in 0..<fillers {
        invoke(t.exe, t.db, [
          "report",
          "self",
          "--key",
          "filler-\{i}",
          "--revision",
          t.revision("self"),
          "--fact",
          "nothing new: the check still waits",
          "--next",
          "run the check once it can",
          "--status",
          "waiting",
        ])
        |> ignore
      }
      if fillers > 0 {
        t.reply(waits)
        t.app(3, "landing")
        t.through(at, at)
        t.app(4, "closed", reason="landed as abcdef012345")
      }
      filled = true
    }
    t.through(at, at)
    let since = at -
      (match landing {
        Some(l) if at >= l => l
        _ => 1000000L
      })
    at = at +
      (if since < 2L * HOUR {
        15L * MINUTE
      } else if since < 12L * HOUR {
        HOUR
      } else {
        3L * HOUR
      })
  }
  assert_false(@fs.exists(t.db + ".launches"))
  t.queued("thread-a")
}

///|
/// Of `messages`, those reconsidering the last optimization.
fn reconsidered(messages : Array[String]) -> Array[String] {
  messages.filter(m => m.contains("Its last optimization took"))
}

///|
async test "a change that lands after an optimization, present at exhaustion, after a long quiet spell or waking a turn that does not name it, gets one concrete question in nine days" {
  trials(
    [
      (1000000L + HOUR, "installed:tool>1.0.0"),
      (1000000L + 4L * DAY, "installed:tool>1.0.0"),
      (1000000L + HOUR, "linked"),
    ],
    (t, case) => {
      let told = t.optimized(landing=case.0, awaited=case.1)
      let asks = reconsidered(told)
      assert_eq(asks.length(), 1, msg=told.join("\n----\n"))
      assert_true(
        asks[0].contains("app#1 (96ed321)") &&
        asks[0].contains("the fallback path without rex do") &&
        asks[0].contains("Rerun the same case"),
        msg=asks[0],
      )
    },
  )
}

///|
async test "no landing, a covered one, one in a checkout neither granted nor named, nine days of the same evidence: no question" {
  // (when it lands, what is awaited, the answer after, the case named)
  let cases : Array[(Int64?, String, String?, String)] = [
    (None, "installed:tool>1.0.0", None, "app bench healthy, 37 turns"),
    (
      Some(1000000L + HOUR),
      "linked",
      Some("checked app#1: 1.4 s still"),
      "app bench healthy, 37 turns",
    ),
    (Some(1000000L + HOUR), "installed:tool>1.0.0", None, "web bench healthy"),
  ]
  trials(cases, (t, case) => {
    let (landing, awaited, says, reference) = case
    let told = t.optimized(landing?, awaited~, says?, reference~)
    assert_eq(reconsidered(told), [])
  })
}

///|
async test "an answer naming another issue or a longer hash sharing its digits leaves the landing reconsidered once; its own commit in full covers it" {
  let full = "96ed321c7cc8f2c97bacc14d4270c0e5f3090ea6"
  trials(
    [
      ("checked app#10, web#1 and #10 with the batch", 1),
      ("reran on 96ed321feed0f2c97bacc14d4270c0e5f3090ea6", 1),
      ("reran on \{full}: 1.4 s still", 0),
    ],
    (t, case) => {
      let told = t.optimized(
        landing=1000000L + HOUR,
        awaited="linked",
        says=case.0,
        sha=full,
      )
      let asks = reconsidered(told)
      assert_eq(asks.length(), case.1, msg=case.0)
      assert_true(
        asks.iter().all(a => a.contains("since then app#1 (96ed321) landed")),
        msg=asks.join("\n"),
      )
    },
  )
}

///|
async test "a landing its answer covered stays covered after 48 to 51 later reports, by name or full commit: only the later commit is asked, once" {
  let full = "96ed321c7cc8f2c97bacc14d4270c0e5f3090ea6"
  let cases = []
  // Each count once, each way of naming it at two of them.
  for fillers in [48, 49, 50, 51] {
    let says = if fillers % 2 == 0 { "app#1" } else { full }
    cases.push(("checked \{says}: 1.4 s still", fillers))
  }
  trials(cases, (t, case) => {
    let (says, fillers) = case
    let told = t.optimized(
      landing=1000000L + HOUR,
      awaited="linked",
      says~,
      sha=full,
      fillers~,
    )
    let asks = reconsidered(told)
    assert_eq(
      asks.length(),
      1,
      msg="\{fillers} after “\{says}”: " + asks.join("\n"),
    )
    assert_true(
      asks[0].contains("since then app#1 (abcdef0) landed") &&
      !asks[0].contains("96ed321"),
      msg="\{fillers}: \{asks[0]}",
    )
  })
}

///|
/// The three issues of `landings_of_two` as the tracker shows them at event
/// `n`, under way in `goal:7`, but those of `landed` finished, each with the
/// commit it landed as, beside `others` more of `fixes`, numbered from 100
/// and finished as `finished` says.
async fn Trial::checkouts(
  self : Trial,
  n : Int32,
  landed : Array[(String, String)],
  others~ : Int32 = 0,
  finished~ : Bool = true,
) -> Unit {
  let more = Array::makei(others, i => i + 100)
  let landed = if finished {
    [
      ..landed,
      ..more.map(i => ("fixes#\{i}", "\{i}".repeat(14)[:40].to_owned())),
    ]
  } else {
    landed
  }
  let reason = issue => {
    landed.iter().find_first(l => l.0 == issue).map(l => "landed as \{l.1}")
  }
  let status = issue => if reason(issue) is None { "working" } else { "closed" }
  self.app(n, status("app#1"), reason?=reason("app#1"))
  for i in [1, 3, ..more] {
    self.repair_moves(
      i,
      status("fixes#\{i}"),
      "r\{n}",
      reason?=reason("fixes#\{i}"),
    )
    @fs.write_text("\{self.db}.fixes.\{i}.title", "Work \{i}")
  }
  self.goal_of(
    n,
    ["app#1", "fixes#1", "fixes#3", ..more.map(i => "fixes#\{i}")].map(issue => {
      (issue, if reason(issue) is None { "under_way" } else { "finished" })
    }),
  )
}

///|
/// Three issues of two checkouts, the first two of one number, and the
/// commits they land as.
let landings_of_two : Array[(String, String)] = [
  ("app#1", "abcdef1233333333333333333333333333333333"),
  ("fixes#1", "abcdef2433333333333333333333333333333333"),
  ("fixes#3", "96ed321c7cc8f2c97bacc14d4270c0e5f3090ea6"),
]

///|
/// Mandate `self`, following goal 7 of two checkouts and waiting for the
/// tool past 1.0.0, its case naming both, two hours after its optimization,
/// every later answer saying nothing new. With `others` more issues of
/// `fixes` under way, `before` landed ahead of the optimization.
async fn Trial::batched(
  self : Trial,
  others~ : Int32 = 0,
  before~ : Array[(String, String)] = [],
) -> Trial {
  let t = self.with_tool()
  t.explorer(
    "self",
    policy="proactive",
    criteria=["The batch is faster"],
    follow=false,
  )
  @fs.write_text(t.db + ".tool-version", "1.0.0")
  t.checkouts(0, [], others~, finished=false)
  t.briefing(["follow", "self", "--source", "goal:7", "--revision", "1"])
  |> ignore
  t.briefing(["tick"]) |> ignore
  if !before.is_empty() {
    t.checkouts(1, before, others~, finished=false)
    t.briefing(["tick"]) |> ignore
  }
  t.optimizes("app fixes bench")
  t
}

///|
/// The turn out reports an optimization of the case `reference`, 2.0 s to
/// 1.4 s, waiting for the tool past 1.0.0; every later answer says nothing
/// new, for two hours of passes.
async fn Trial::optimizes(self : Trial, reference : String) -> Unit {
  self.reply(
    merged(tool_waits, {
      "fact": "batched the reads: 2.0 s to 1.4 s at equal quality",
      "check": 1,
      "validation": "measurement",
      "reference": Json::string(reference),
      "before": "2.0",
      "after": "1.4",
      "timing": "work",
      "quality": "equal",
      "unchanged": false,
    }),
  )
  self.once("waiting") |> ignore
  self.reply(tool_waits)
  self.through(1000000L + 900000L, 1000000L + 2L * HOUR)
}

///|
/// An answer saying nothing new, waiting for the tool past 1.0.0.
let tool_waits : Json = merged(nothing, { "await": "installed:tool>1.0.0" })

///|
/// Mandate `self` as `batched` leaves it: the first of `landings_of_two`
/// lands at day 4, the answer saying `first`, then the second at day 6, the answer to the question that
/// lists what is open saying `says`. The clock is left at day 6.
async fn Trial::landed_in_two(
  self : Trial,
  says : String,
  first~ : String = "nothing new",
) -> Trial {
  let t = self.batched()
  t.reply(merged(tool_waits, { "fact": Json::string(first) }))
  t.lands(landings_of_two[:1].to_owned(), 1, 4L)
  t.reply(merged(tool_waits, { "fact": Json::string(says) }))
  t.lands(landings_of_two[:2].to_owned(), 2, 6L)
  t.reply(tool_waits)
  t
}

///|
/// `landed` have landed by day `day`, as event `n` shows, `others` more
/// under way: passes for three quarters of an hour from then.
async fn Trial::lands(
  self : Trial,
  landed : Array[(String, String)],
  n : Int32,
  day : Int64,
  others~ : Int32 = 0,
) -> Unit {
  self.checkouts(n, landed, others~, finished=false)
  let at = 1000000L + day * DAY
  self.through(at, at + 45L * MINUTE)
}

///|
/// The landings the last reconsideration of `messages` lists.
fn listed(messages : Array[String]) -> Array[String] {
  guard reconsidered(messages).last() is Some(m) else { return [] }
  landings_of_two.map(l => l.0).filter(topic => m.contains("\{topic} ("))
}

///|
/// The tool is installed at day 10: the wait it kept is told once, and
/// nothing after, the answer waiting for the next version.
async fn Trial::installed_once(self : Trial) -> Unit {
  let before = self.messages()
  @fs.write_text(self.db + ".tool-version", "1.1.0")
  self.reply(merged(nothing, { "await": "installed:tool>1.1.0" }))
  let at = 1000000L + 10L * DAY
  self.clock(at)
  self.once("unchanged") |> ignore
  for _ in 0..<2 {
    self.once("idle") |> ignore
  }
  assert_eq(self.messages(), before + 1)
  assert_true(self.queued("thread-a").last().unwrap().contains("tool 1.1.0"))
}

///|
async test "a bare number two checkouts landed covers neither: the next landing lists all three; a commit named beside it covers its own, an issue covered before still counts; the install wait is told once" {
  trials(
    [
      (
        "nothing new",
        "已验证#1，仍是 1.4 秒",
        ["app#1", "fixes#1", "fixes#3"],
      ),
      (
        "nothing new",
        "Verified #1 on \{landings_of_two[1].1}",
        ["app#1", "fixes#3"],
      ),
      ("Verified app#1", "Verified #1", ["fixes#1", "fixes#3"]),
    ],
    (t, case) => {
      let t = t.landed_in_two(case.1, first=case.0)
      let told = t.queued("thread-a")
      let open = if case.0 == "nothing new" {
        ["app#1", "fixes#1"]
      } else {
        ["fixes#1"]
      }
      assert_eq(listed(told), open, msg=told.join("\n----\n"))
      t.lands(landings_of_two, 3, 9L)
      let told = t.queued("thread-a")
      assert_eq(reconsidered(told).length(), 3, msg=told.join("\n----\n"))
      assert_eq(listed(told), case.2, msg=case.1)
      t.installed_once()
    },
  )
}

///|
async test "a store a build from before covered both checkouts by a bare number in lists all three at the next landing, once across restarts, its history as it was" {
  trial(t => {
    let t = t.landed_in_two("Verified #1: 1.4 s still")
    // As the build from before left it.
    t.sql(
      "UPDATE landings SET covered=(SELECT MAX(at) FROM history WHERE request LIKE '%Verified #1%')",
    )
    let step = @core.migrations
      .search_by(m => m.contains("o.covered BETWEEN 1"))
      .unwrap()
    for undo in before_rules {
      t.sql(undo)
    }
    t.sql("PRAGMA user_version = \{step}")
    let kept = t.rows("SELECT * FROM history ORDER BY seq")
    let before = t.messages()
    for _ in 0..<3 {
      t.once("idle") |> ignore
    }
    assert_eq(t.messages(), before)
    assert_eq(t.rows("SELECT * FROM history ORDER BY seq"), kept)
    t.lands(landings_of_two, 3, 9L)
    let told = t.queued("thread-a")
    assert_eq(reconsidered(told).length(), 3, msg=told.join("\n----\n"))
    assert_eq(listed(told), ["app#1", "fixes#1", "fixes#3"])
    assert_true(t.rows("SELECT * FROM history ORDER BY seq").has_prefix(kept))
    t.installed_once()
  })
}

///|
/// `landed`'s first two land in one second in `t`, an answer that `says` it
/// verified the first applied `report` ms into it and the second seen
/// `landing` ms into it. The store, its coverage then as `judged` left it at
/// the version before the step whose text has `part`, is upgraded: the next
/// two questions list `open`, then the third landing too, the history kept
/// and the install wait told once.
async fn upgraded(
  t : Trial,
  landed : Array[(String, String)],
  says : String,
  report : Int64,
  landing : Int64,
  judged : String,
  part : String,
  open : Array[String],
) -> Unit {
  let second = 1000000L + 4L * DAY
  let t = t.batched()
  t.clock(second)
  t.checkouts(1, landed[:1].to_owned())
  t.reply(merged(tool_waits, { "fact": Json::string(says) }))
  t.answer_due("self")
  let lands = async fn() {
    t.clock(second + landing)
    t.checkouts(2, landed[:2].to_owned())
    t.briefing(["tick"]) |> ignore
  }
  if landing < report {
    lands()
  }
  t.clock(second + report)
  t.pass() |> ignore
  if landing > report {
    lands()
  }
  t.sql(judged)
  let step = @core.migrations.search_by(m => m.contains(part))
  // Only a step before docs/adr/0056's has that one to run again; each has
  // docs/adr/0061's and docs/adr/0063's.
  let undone = if step.unwrap() <=
    @core.migrations.search_by(m => m.contains("left_choices")).unwrap() {
    before_rules
  } else {
    ["ALTER TABLE enrollment DROP COLUMN acknowledged", ..before_landings_stay]
  }
  for undo in undone {
    t.sql(undo)
  }
  t.sql("PRAGMA user_version = \{step.unwrap()}")
  let kept = t.rows("SELECT * FROM history ORDER BY seq")
  let before = reconsidered(t.queued("thread-a")).length()
  t.reply(tool_waits)
  t.through(second + DAY, second + DAY + 45L * MINUTE)
  let told = t.queued("thread-a")
  if open.is_empty() {
    assert_eq(reconsidered(told).length(), before, msg=told.join("\n----\n"))
  } else {
    assert_eq(listed(told), open)
  }
  t.checkouts(3, landed)
  t.through(second + 2L * DAY, second + 2L * DAY + 45L * MINUTE)
  let told = t.queued("thread-a")
  assert_eq(listed(told), [..open, "fixes#3"])
  assert_eq(
    reconsidered(told).length(),
    before + (if open.is_empty() { 1 } else { 2 }),
    msg=told.join("\n----\n"),
  )
  assert_true(t.rows("SELECT * FROM history ORDER BY seq").has_prefix(kept))
  t.installed_once()
}

///|
async test "a store 0.1.48 took a verified landing's coverage from, another commit sharing its digits landed after the report in the same second, asks of that commit alone, then with the next, across restarts; with both there at the report, of both; the install wait is told once" {
  let landed = [
    ("app#1", "abcdef1233333333333333333333333333333333"),
    ("fixes#1", "abcdef1433333333333333333333333333333333"),
    ("fixes#3", "96ed321c7cc8f2c97bacc14d4270c0e5f3090ea6"),
  ]
  // (ms of the report, of the second landing, what is asked of)
  // As 0.1.48 judged them, by whole seconds.
  trials(
    [
      (100L, 700L, ["fixes#1"]),
      (998L, 999L, ["fixes#1"]),
      (700L, 100L, ["app#1", "fixes#1"]),
    ],
    (t, case) => {
      upgraded(
        t,
        landed,
        "Verified abcdef1",
        case.0,
        case.1,
        "UPDATE landings SET covered=0",
        "a.ended<o.at",
        case.2,
      )
    },
  )
}

///|
async test "a store 0.1.49 took a bare number's coverage from, another checkout's landing of it verified by name later that second, asks only of the next landing, across restarts, 0.1.50 between or not; with both there at the report, of both; the install wait is told once" {
  // As 0.1.49 judged them, the second verified by its own name or not.
  let judged = "UPDATE landings SET covered=CASE topic WHEN 'fixes#1' THEN at/1000 ELSE 0 END"
  // (ms of the report, of the second landing, how judged, the first step to
  // take, what is asked of)
  trials(
    [
      (100L, 400L, judged, "a.ended<o.at", []),
      (997L, 998L, judged, "=substr(landings.topic,", []),
      (
        400L,
        100L,
        "UPDATE landings SET covered=0",
        "=substr(landings.topic,",
        ["app#1", "fixes#1"],
      ),
    ],
    (t, case) => {
      upgraded(
        t,
        landings_of_two,
        "Verified #1",
        case.0,
        case.1,
        case.2,
        case.3,
        case.4,
      )
    },
  )
}

///|
/// What `query` answers on the trial's store.
async fn Trial::rows(self : Trial, query : String) -> String {
  @process.run(
    "sqlite3",
    ["-cmd", ".timeout 10000", self.db, query],
    stdout=Collect,
  ).stdout_text()
}

///|
/// Land the first two of `landings_of_two` in `t`, `together` or each in
/// its turn, `reversed` or not, name `named` of them in the answer to the
/// question that shows both, then land the third: the reconsiderations each
/// step adds, over days of passes, each a process of its own. With `chosen`,
/// an earlier build had chosen what the answer left open, due in 6 hours,
/// before this one took the store over.
async fn narrowed(
  t : Trial,
  named : Array[String],
  together~ : Bool,
  reversed~ : Bool,
  chosen~ : Bool = false,
) -> Unit {
  let t = t.batched()
  let both = landings_of_two[:2].to_owned()
  if reversed {
    both.rev_in_place()
  }
  if !together {
    t.lands([both[0]], 1, 3L)
  }
  t.reply(
    merged(tool_waits, {
      "fact": Json::string("verified " + named.join(" and ")),
    }),
  )
  t.lands(both, 2, 4L)
  t.reply(tool_waits)
  let asked = if together { 1 } else { 2 }
  let msg = "named \{named.join(" ")}, together \{together}, reversed \{reversed}"
  assert_eq(listed(t.queued("thread-a")), ["app#1", "fixes#1"], msg~)
  if chosen {
    let left = both.filter(l => !named.contains(l.0)).map(l => l.1).join(" ")
    t.sql(
      "UPDATE enrollment SET due=\{1000000L + 4L * DAY + 6L * HOUR},phase='explore',why='an exploration of another direction in the mandate''s scope, a question the runner chose: q',wake_kind='chosen',wake_ref='',chosen=(SELECT json_object('source','runner','key',problem,'evidence',substr(evidence,1,instr(evidence,' '))||'\{left}','said',json_object('en','Its last optimization took','zh','')) FROM backlog WHERE problem='runner:reconsider' ORDER BY serial DESC LIMIT 1)",
    )
  }
  let before = t.messages()
  // What is left was shown: quiet, restart after restart.
  for day in 5L..<9L {
    let at = 1000000L + day * DAY
    t.through(at, at + 30L * MINUTE)
  }
  assert_eq(t.messages(), before, msg~)
  assert_eq(reconsidered(t.queued("thread-a")).length(), asked, msg~)
  // A fresh commit: one question, with what is still open.
  t.lands(landings_of_two, 3, 9L)
  let told = t.queued("thread-a")
  assert_eq(reconsidered(told).length(), asked + 1, msg~)
  assert_eq(
    listed(told),
    landings_of_two.map(l => l.0).filter(i => !named.contains(i)),
    msg~,
  )
  t.installed_once()
}

///|
async test "two changes landed together, one, the other, both or neither named in the answer: no second question for what is left, one for the next landing, the install wait told once" {
  trials([["app#1"], ["fixes#1"], ["app#1", "fixes#1"], []], (t, named) => {
    narrowed(t, named, together=true, reversed=false)
  })
}

///|
async test "two changes landed one after the other, in either order, one named in the answer: no second question for what is left, one for the next landing, the install wait told once" {
  let cases = [
    (["app#1"], false),
    (["app#1"], true),
    (["fixes#1"], false),
    (["fixes#1"], true),
  ]
  trials(cases, (t, case) => {
    narrowed(t, case.0, together=false, reversed=case.1)
  })
}

///|
async test "a question an earlier build chose for what a partial answer left open, both changes shown before, is never told; the next landing and the install wait are, once each" {
  trials([["app#1"], ["fixes#1"]], (t, named) => {
    narrowed(t, named, together=true, reversed=false, chosen=true)
  })
}

///|
async test "a bare number or digits an older landing shares cover neither among 20 landings or 22, the older one verified: the next landing lists the later one; the install wait is told once" {
  let twins = [
    ("app#1", "abcdef1233333333333333333333333333333333"),
    ("fixes#1", "abcdef1433333333333333333333333333333333"),
    landings_of_two[2],
  ]
  // (what lands, landings beside the first two, the answer)
  let cases = [
    (landings_of_two, 18, "Verified #1"),
    (landings_of_two, 20, "已验证#1"),
    (twins, 20, "Verified abcdef1"),
  ]
  trials(cases, (t, case) => {
    let (landed, others, says) = case
    let t = t.batched()
    let lands = async fn(count, finished, n, day) {
      t.checkouts(n, landed[:count].to_owned(), others~, finished~)
      let at = 1000000L + day * DAY
      t.through(at, at + 45L * MINUTE)
    }
    lands(0, false, 1, 2L)
    t.reply(merged(tool_waits, { "fact": "Verified app#1" }))
    lands(1, false, 2, 3L)
    t.reply(tool_waits)
    lands(1, true, 3, 4L)
    t.reply(merged(tool_waits, { "fact": Json::string(says) }))
    lands(2, true, 4, 6L)
    t.reply(tool_waits)
    lands(3, true, 5, 9L)
    let told = t.queued("thread-a")
    assert_eq(
      listed(told),
      ["fixes#1", "fixes#3"],
      msg="\{others}, \{says}\n" + told.join("\n----\n"),
    )
    t.installed_once()
  })
}

///|
/// The commits of `landed`, its fourth `checkouts`' first other issue.
fn commits_of(landed : Array[String]) -> Array[String] {
  landed.map(topic => {
    landings_of_two
    .iter()
    .find_first(l => l.0 == topic)
    .map_or("100".repeat(14)[:40].to_owned(), l => l.1)
  })
}

///|
/// The last reconsideration told in `t` shows `shown`, first to last, and
/// what is kept of it says the same: its message, the question told, the
/// reason its turn was due, and its evidence, those shown first and then
/// `unseen`, which its message counts and its turn's details name.
async fn Trial::told_whole(
  self : Trial,
  shown : Array[String],
  unseen~ : Array[String] = [],
) -> Unit {
  let commits = commits_of(shown)
  let changes = shown
    .mapi((i, topic) => "\{topic} (\{commits[i][:7]})")
    .join(", ")
  let said = "since then \{changes} landed and no report has named it"
  let message = reconsidered(self.queued("thread-a")).last().unwrap()
  assert_true(message.contains(said), msg="\{said}\n\{message}")
  let kept = self.rows(
    "SELECT b.evidence||'|'||(instr(b.question,'\{said}')>0)||'|'||(instr(a.wake,b.question)>0) FROM backlog b JOIN attempts a ON a.turn=b.turn WHERE problem='runner:reconsider' ORDER BY b.serial DESC LIMIT 1",
  )
  let all = [..commits, ..commits_of(unseen)].join(" ")
  assert_true(kept.trim().has_suffix(": \{all}|1|1"), msg="\{all}\n\{kept}")
  // What it leaves out is counted, and named by its turn, as of then too.
  let more = "\{unseen.length()} more such change"
  assert_eq(message.contains("more such change"), !unseen.is_empty())
  assert_true(unseen.is_empty() || message.contains(more), msg=message)
  let left = commits_of(unseen).mapi((i, sha) => {
    Json::object({
      "issue": Json::string(unseen[i]),
      "commit": Json::string(sha),
    })
  })
  assert_eq(
    left_out(self.runner(["turn", "self", "--turn", named(message)])),
    if left.is_empty() {
      Json::null()
    } else {
      Json::array(left)
    },
  )
}

///|
async test "a reconsideration its busy block deferred is typed, on time, once, with each change read since, apart or on the due pass, confirmed or not: restarts repeat nothing, a later landing asks once more, the install wait is told once" {
  let day = 1000000L + 4L * DAY
  // (what lands beside the first, when each is read in s after the question is
  // chosen, what the answer says)
  let cases = [
    ([], [], "verified app#1"),
    (["fixes#1"], [120L], "nothing new"),
    (
      ["fixes#1", "fixes#3"],
      [120L, 300L],
      "verified app#1, fixes#1 and fixes#3",
    ),
  ]
  trials(cases, (t, case) => {
    let (beside, read, says) = case
    let msg = "\{beside.join(" ")} read at \{read.map(s => s.to_string()).join(" ")}, \{says}"
    let t = t.batched()
    let before = reconsidered(t.queued("thread-a")).length()
    @fs.write_text(t.db + ".rex-state.block:a", "working")
    t.clock(day)
    t.checkouts(1, landings_of_two[:1].to_owned())
    t.once("deferred") |> ignore
    assert_eq(t.due_at("self"), day + 300000L, msg~)
    for i, s in read {
      t.clock(day + s * 1000L)
      t.checkouts(i + 2, landings_of_two[:i + 2].to_owned())
      if s < 300L {
        t.once("idle") |> ignore
      }
    }
    @fs.write_text(t.db + ".rex-state.block:a", "idle")
    t.reply(merged(tool_waits, { "fact": Json::string(says) }))
    t.clock(day + 300000L)
    t.once("unchanged") |> ignore
    let told = reconsidered(t.queued("thread-a"))
    assert_eq(told.length(), before + 1, msg~)
    t.told_whole([..beside.rev(), "app#1"])
    t.reply(tool_waits)
    t.through(day + DAY, day + DAY + 15L * MINUTE)
    assert_eq(reconsidered(t.queued("thread-a")).length(), before + 1, msg~)
    if beside.length() < 2 {
      t.lands(landings_of_two, 8, 6L)
      assert_eq(reconsidered(t.queued("thread-a")).length(), before + 2, msg~)
    }
    assert_false(@fs.exists(t.db + ".launches"))
    t.installed_once()
  })
}

///|
async test "two changes read apart while a reconsideration waits out its pace are typed in one message when the first was due, and confirmed together" {
  trial(t => {
    let t = t.batched()
    let day = 1000000L + 4L * DAY
    t.clock(day)
    t.checkouts(1, landings_of_two[:1].to_owned())
    t.reply(merged(tool_waits, { "fact": "verified app#1" }))
    t.once("unchanged") |> ignore
    t.told_whole(["app#1"])
    let before = t.messages()
    t.clock(day + 100000L)
    t.checkouts(2, landings_of_two[:2].to_owned())
    t.once("idle") |> ignore
    let due = t.due_at("self")
    assert_true(due > day + 220000L)
    t.clock(day + 220000L)
    t.checkouts(3, landings_of_two)
    t.once("idle") |> ignore
    assert_eq(t.due_at("self"), due)
    t.clock(due - 1L)
    t.once("idle") |> ignore
    t.clock(due)
    t.reply(merged(tool_waits, { "fact": "verified fixes#1 and fixes#3" }))
    t.once("unchanged") |> ignore
    assert_eq(t.messages(), before + 1)
    t.told_whole(["fixes#3", "fixes#1"])
    t.reply(tool_waits)
    t.through(due + DAY, due + DAY + 15L * MINUTE)
    assert_eq(t.messages(), before + 1)
    t.installed_once()
  })
}

///|
async test "of four changes open as a deferred reconsideration is typed, it shows the newest three and leaves the first unseen: asked about once the answer leaves it room" {
  trial(t => {
    let t = t.batched()
    let day = 1000000L + 4L * DAY
    t.clock(day - HOUR)
    t.checkouts(1, [], others=1, finished=false)
    t.once("idle") |> ignore
    @fs.write_text(t.db + ".rex-state.block:a", "working")
    t.clock(day)
    t.checkouts(2, landings_of_two[:1].to_owned(), others=1, finished=false)
    t.once("deferred") |> ignore
    t.clock(day + 120000L)
    t.checkouts(3, landings_of_two, others=1)
    t.once("idle") |> ignore
    @fs.write_text(t.db + ".rex-state.block:a", "idle")
    t.clock(day + 300000L)
    t.reply(merged(tool_waits, { "fact": "verified fixes#1" }))
    t.once("unchanged") |> ignore
    t.told_whole(["fixes#1", "fixes#100", "fixes#3"], unseen=["app#1"])
    let before = t.messages()
    t.reply(tool_waits)
    t.through(day + DAY, day + DAY + 15L * MINUTE)
    assert_eq(t.messages(), before + 1)
    t.told_whole(["fixes#100", "fixes#3", "app#1"])
    t.installed_once()
  })
}

///|
/// Five issues land together but for `before`, which landed ahead of the
/// optimization; with `clipped`, their comments leave linked evidence no
/// room for them all. Checks the one question asked then, answered with the
/// fact `says`, and answers its message without the turn it names, the
/// changes its turn says it left out, read with no tracker at hand, and the
/// Rex and tracker calls so far.
async fn Trial::five(
  self : Trial,
  before : Array[Int32],
  clipped~ : Bool,
  says~ : String = "nothing new",
) -> (Trial, String, Json, (Int32, Int32)) {
  if clipped {
    for i in [1, 3, 100, 101, 102, 103] {
      let word = said("owner", "x".repeat(530)).stringify()
      @fs.write_text("\{self.db}.fixes.\{i}.comments", word)
    }
  }
  let t = self.batched(others=4, before=before.map(i => five_landed[i]))
  t.reply(merged(tool_waits, { "fact": Json::string(says) }))
  t.lands(five_landed, 2, 4L, others=4)
  t.reply(tool_waits)
  let told = reconsidered(t.queued("thread-a"))
  assert_eq(told.length(), 1)
  let turn = named(told[0])
  let offline = { ..t, path: "/bin:/usr/bin", }
  let details = offline.runner(["turn", "self", "--turn", turn])
  guard linked_of(details) is Some(linked) else { fail("no linked evidence") }
  assert_eq(linked.contains("left out here"), clipped, msg=linked)
  let calls = async fn(kind) {
    @fs.read_text("\{t.db}.\{kind}").split("\n").count()
  }
  (
    t,
    told[0].replace(old="--turn \{turn}", new=""),
    left_out(details),
    (calls("rex-calls"), calls("tracker")),
  )
}

///|
/// The first three are what a question shows of all five.
let five_landed : Array[(String, String)] = [
  ("app#1", "abcdef1233333333333333333333333333333333"),
  ("fixes#1", "1bcdef2433333333333333333333333333333333"),
  ("fixes#100", "2bcdef2433333333333333333333333333333333"),
  ("fixes#101", "3bcdef2433333333333333333333333333333333"),
  ("fixes#102", "4bcdef2433333333333333333333333333333333"),
]

///|
/// The linked evidence turn `details` hold.
fn linked_of(details : Json) -> String? {
  match details {
    { "linked": [String(text), ..], .. } => Some(text)
    { "linked": String(text), .. } => Some(text)
    _ => None
  }
}

///|
/// The changes turn `details` say its question left out, or null.
fn left_out(details : Json) -> Json {
  match details {
    { "changes_left_out": { "landed": landed, .. }, .. } => landed
    _ => Json::null()
  }
}

///|
/// Change `i` of `five_landed` as a turn's details name one left out.
fn as_left_out(i : Int32) -> Json {
  let (topic, sha) = five_landed[i]
  { "issue": Json::string(topic), "commit": Json::string(sha) }
}

///|
async test "a question that leaves out qualifying changes says how many, and its turn names each by issue and commit, with no tracker and linked evidence clipped or not; three alone say nothing of more; same calls" {
  let calls = []
  // The three alone, with the fourth, with the fifth, and clipped.
  trials([([3, 4], false), ([4], false), ([3], false), ([4], true)], (t, case) => {
    let (before, clipped) = case
    let (_, message, named, spent) = t.five(before, clipped~)
    if before.length() == 2 {
      assert_eq(named, Json::null())
      assert_false(message.contains("more such change"), msg=message)
    } else {
      let left = 7 - before[0]
      assert_true(
        message.contains("1 more such change landed too") &&
        !message.contains(five_landed[left].0),
        msg=message,
      )
      assert_eq(named, [as_left_out(left)])
    }
    calls.push(spent)
  })
  assert_eq(calls, Array::make(4, calls[0]))
}

///|
async test "a change left out stays unverified and unasked until an answer leaves it room, then is asked once, across restarts; a fresh landing leaves out what it must; the install wait is told once" {
  // (what the answer verifies, whether that asks the fourth at once)
  trials([([], false), ([0], true), ([0, 1, 2], true)], (t, case) => {
    let (verified, asked) = case
    let names = verified.map(i => five_landed[i].0)
    let says = "verified " + names.join(" and ")
    let (t, _, _, _) = t.five([4], clipped=false, says~)
    // Only what the answer names is verified, never what its turn listed.
    let covered = t.rows(
      "SELECT topic FROM landings WHERE COALESCE(covered,0)>0 ORDER BY topic",
    )
    assert_eq(covered.trim(), names.join("\n"))
    for day in 5L..<9L {
      let at = 1000000L + day * DAY
      t.through(at, at + 30L * MINUTE)
    }
    let told = reconsidered(t.queued("thread-a"))
    assert_eq(told.length(), if asked { 2 } else { 1 }, msg=names.join(" "))
    if asked {
      assert_true(told[1].contains("fixes#101 (3bcdef2)"), msg=told[1])
      assert_false(told[1].contains("more such change"), msg=told[1])
    }
    t.lands([..five_landed, landings_of_two[2]], 3, 9L, others=4)
    let fresh = reconsidered(t.queued("thread-a"))
    assert_eq(fresh.length(), told.length() + 1)
    let more = 2 - verified.length()
    assert_eq(
      fresh.last().unwrap().contains("more such change"),
      more > 0,
      msg=fresh.last().unwrap(),
    )
    t.installed_once()
  })
}

///|
/// Goal 7 at event `n`: the relevant issue, the first of `app`, at `place`
/// among `total`, the rest of checkout `name`, numbered from 101; the
/// relevant one landed when `app`, the rest when `others`.
async fn Trial::crowd(
  self : Trial,
  n : Int32,
  name : String,
  total : Int32,
  place : Int32,
  app~ : Bool,
  others~ : Bool,
) -> Unit {
  let state = landed => if landed { "closed" } else { "working" }
  let group = landed => if landed { "finished" } else { "under_way" }
  let members = []
  for i in 101..<(100 + total) {
    let issue = "\{self.db}.\{name}.\{i}"
    @fs.write_text(issue + ".title", "Work \{i}")
    @fs.write_text(issue + ".status", state(others))
    if others {
      let sha = "\{i}b".repeat(10)
      @fs.write_text(issue + ".reason", "landed as \{sha}")
    }
    members.push(("\{name}#\{i}", group(others)))
  }
  members.insert(place - 1, ("app#1", group(app)))
  let (_, sha) = landings_of_two[0]
  if app {
    self.app(n, state(app), reason="landed as \{sha}")
  } else {
    self.app(n, state(app))
  }
  self.goal_of(n, members)
}

///|
/// Mandate `self`, following goal 7 as `crowd` shows it, its case naming
/// `app` alone, two hours after its optimization; with `before`, the relevant issue
/// landed ahead of that.
async fn Trial::crowded(
  self : Trial,
  name : String,
  total : Int32,
  place : Int32,
  before~ : Bool = false,
) -> Trial {
  let t = self.with_tool()
  t.explorer(
    "self",
    policy="proactive",
    criteria=["The batch is faster"],
    follow=false,
  )
  @fs.write_text(t.db + ".tool-version", "1.0.0")
  t.crowd(0, name, total, place, app=false, others=false)
  t.briefing(["follow", "self", "--source", "goal:7", "--revision", "1"])
  |> ignore
  t.briefing(["tick"]) |> ignore
  if before {
    t.crowd(1, name, total, place, app=true, others=false)
    t.briefing(["tick"]) |> ignore
  }
  t.optimizes("app bench")
  t
}

///|
async test "one relevant landing seen with 19 to 21 unrelated ones, wherever listed, named or timed, is asked about once by the first pass, and covered alone; the restarts are quiet, no model runs, and the install wait is told once" {
  // (landings in all, the others' checkout, the relevant one's place, seen a second
  // ahead of the rest)
  trials(
    [
      (20, "aaa", 1, false),
      (21, "aaa", 1, false),
      (21, "aaa", 11, false),
      (22, "aaa", 22, false),
      (21, "fixes", 21, false),
      (22, "fixes", 1, true),
    ],
    (t, case) => {
      let (total, name, place, ahead) = case
      let t = t.crowded(name, total, place)
      let before = t.messages()
      let at = 1000000L + 4L * DAY
      if ahead {
        t.clock(at - 1000L)
        t.crowd(1, name, total, place, app=true, others=false)
        t.briefing(["tick"]) |> ignore
      }
      t.crowd(2, name, total, place, app=true, others=true)
      t.reply(merged(tool_waits, { "fact": "Verified app#1" }))
      t.through(at, at + 15L * MINUTE)
      let told = t.queued("thread-a")
      let msg = "\{total} of \{name}, app#1 at \{place}\n" +
        told.join("\n----\n")
      assert_eq(told.length(), before + 1, msg~)
      let asks = reconsidered(told)
      assert_eq(asks.length(), 1, msg~)
      assert_true(
        asks[0].contains("since then app#1 (abcdef1) landed") &&
        !asks[0].contains("more such change"),
        msg~,
      )
      assert_eq(
        t.rows("SELECT topic FROM landings WHERE covered>0").trim(),
        "app#1",
      )
      for day in 5L..<8L {
        t.through(1000000L + day * DAY, 1000000L + day * DAY + 15L * MINUTE)
      }
      assert_eq(t.messages(), before + 1, msg~)
      t.installed_once()
      assert_false(@fs.exists(t.db + ".launches"))
    },
  )
}

///|
async test "21 landings of which none is relevant, or the relevant one came before the measurement, ask nothing; the install wait is told once" {
  trials([false, true], (t, before) => {
    let t = t.crowded("aaa", 22, 1, before~)
    let sent = t.messages()
    t.crowd(2, "aaa", 22, 1, app=before, others=true)
    for day in 4L..<7L {
      t.through(1000000L + day * DAY, 1000000L + day * DAY + 15L * MINUTE)
    }
    assert_eq(t.messages(), sent)
    t.installed_once()
  })
}

///|
async test "a landing an earlier build never asked about, 20 unrelated ones ranked ahead of it, is asked about once at upgrade" {
  trial(t => {
    let t = t.crowded("aaa", 21, 1)
    let at = 1000000L + 4L * DAY
    t.clock(at)
    t.crowd(2, "aaa", 21, 1, app=true, others=true)
    t.briefing(["tick"]) |> ignore
    // As the build from before left it: looked at since, nothing chosen.
    for undo in before_open_access {
      t.sql(undo)
    }
    t.sql("DROP INDEX landings_open")
    t.sql("DROP TABLE recounts")
    t.sql("ALTER TABLE backlog DROP COLUMN architecture")
    t.sql("UPDATE enrollment SET looked=\{at}")
    let step = @core.migrations
      .search_by(m => m.contains("landings_open"))
      .unwrap()
    t.sql("PRAGMA user_version = \{step}")
    t.through(at + DAY, at + DAY + 45L * MINUTE)
    let asks = reconsidered(t.queued("thread-a"))
    assert_eq(asks.length(), 1)
    assert_true(asks[0].contains("since then app#1 (abcdef1) landed"))
    t.installed_once()
  })
}

///|
/// The tracker stops showing goal 7 whole, as `what` says: one `member` is
/// unreadable, the `goal` is, or `all` of the tracker is down.
async fn Trial::darkens(self : Trial, what : String) -> Unit {
  match what {
    "member" => @fs.remove(self.db + ".fixes.3.status")
    "goal" => @fs.remove(self.db + ".goal")
    _ => {
      let down = self.db + ".bin/replay-tracker"
      @fs.write_text(
        down, "#!/bin/sh\necho \"$*\" >> \"$TRIAL.tracker\"\nexit 1\n",
      )
      @process.run("chmod", ["+x", down]) |> ignore
    }
  }
}

///|
/// The tracker shows goal 7 whole again, as event `n`, `landed` finished.
async fn Trial::lights(
  self : Trial,
  landed : Array[(String, String)],
  n : Int32,
) -> Unit {
  let down = self.db + ".bin/replay-tracker"
  if @fs.exists(down) {
    @fs.remove(down)
  }
  self.checkouts(n, landed)
}

///|
/// Passes at each of `at`, each a process of its own, tell nothing and mark
/// nothing told while the source is dark, each reading the tracker as often
/// as the first; status says what the question waits for.
async fn Trial::withheld(self : Trial, at : Array[Int64]) -> Unit {
  let told = "SELECT COUNT(*) FROM backlog WHERE state='tried'"
  let (sent, tried) = (self.messages(), self.rows(told))
  let reads = []
  for ms in at {
    self.clock(ms)
    let calls = @fs.read_text(self.db + ".tracker").split("\n").count()
    self.once("idle") |> ignore
    reads.push(@fs.read_text(self.db + ".tracker").split("\n").count() - calls)
    let plan = self.plan("self")
    assert_true(
      plan is { "unread": "goal:7", "due_reason": String(why), .. } &&
      why.contains("until goal:7 is read whole") &&
      !(plan is { "due_ms": _, .. }),
      msg=plan.stringify(),
    )
  }
  assert_eq((self.messages(), self.rows(told)), (sent, tried))
  assert_eq(reads, Array::make(at.length(), reads[0]))
}

///|
async test "a reconsideration put off by a busy block or its pace is withheld while its source is read in part or not at all, across restarts, status saying why; the next whole read has it typed once, with each change read by then; a later landing asks once more, the install wait is told once" {
  // (what goes dark, whether it was put off by its pace, what is seen landed
  // once it is whole)
  let cases = []
  for what in ["member", "goal", "all"] {
    for paced in [false, true] {
      for seen in [1, 2] {
        cases.push((what, paced, seen))
      }
    }
  }
  trials(cases, (t, case) => {
    let (what, paced, seen) = case
    let t = t.batched()
    let day = 1000000L + 4L * DAY
    t.clock(day)
    let first = if paced { 2 } else { 1 }
    if paced {
      // Its first question answered, the next waits out its pace.
      t.checkouts(1, landings_of_two[:1].to_owned())
      t.reply(merged(tool_waits, { "fact": "verified app#1" }))
      t.once("unchanged") |> ignore
      t.clock(day + 60000L)
      t.checkouts(2, landings_of_two[:2].to_owned())
      t.once("idle") |> ignore
    } else {
      @fs.write_text(t.db + ".rex-state.block:a", "working")
      t.checkouts(1, landings_of_two[:1].to_owned())
      t.once("deferred") |> ignore
      @fs.write_text(t.db + ".rex-state.block:a", "idle")
    }
    let due = t.due_at("self")
    let before = t.messages()
    t.darkens(what)
    t.withheld([due - 180000L, due, due + 1000L, due + 60000L])
    t.clock(due + 300000L)
    let landed = first + seen - 1
    t.lights(landings_of_two[:landed].to_owned(), 5)
    let shown = landings_of_two[first - 1:landed].to_owned().map(l => l.0)
    t.reply(
      merged(tool_waits, {
        "fact": Json::string("verified " + shown.join(" and ")),
      }),
    )
    t.once("unchanged") |> ignore
    assert_eq(t.messages(), before + 1)
    // Newest first; those seen by one pass by name.
    t.told_whole(shown.rev())
    t.reply(tool_waits)
    t.through(due + HOUR, due + HOUR + 45L * MINUTE)
    assert_eq(t.messages(), before + 1)
    if landed < landings_of_two.length() {
      t.lands(landings_of_two, 8, 6L)
      assert_eq(t.messages(), before + 2)
    }
    t.installed_once()
  })
}

///|
async test "a source gone dark before a reconsideration is chosen, or while one is withheld, loses none: an installation is told once meanwhile, and the next whole read has the change asked about once" {
  // (whether it was chosen before, whether the tool is installed meanwhile)
  trials([(false, false), (false, true), (true, true)], (t, case) => {
    let (chosen, installs) = case
    let t = t.batched()
    let day = 1000000L + 4L * DAY
    t.clock(day)
    t.checkouts(1, landings_of_two[:1].to_owned())
    if chosen {
      @fs.write_text(t.db + ".rex-state.block:a", "working")
      t.once("deferred") |> ignore
      @fs.write_text(t.db + ".rex-state.block:a", "idle")
    } else {
      t.briefing(["tick"]) |> ignore
    }
    let before = t.messages()
    t.darkens("goal")
    t.clock(day + 300000L)
    t.once("idle") |> ignore
    if installs {
      @fs.write_text(t.db + ".tool-version", "1.1.0")
      t.reply(merged(nothing, { "await": "installed:tool>1.1.0" }))
      t.once("unchanged") |> ignore
      assert_true(t.queued("thread-a").last().unwrap().contains("tool 1.1.0"))
    }
    let sent = before + (if installs { 1 } else { 0 })
    for s in [600L, 3600L, 7200L] {
      t.clock(day + s * 1000L)
      t.once("idle") |> ignore
    }
    assert_eq(t.messages(), sent)
    t.lights(landings_of_two[:1].to_owned(), 2)
    t.reply(merged(nothing, { "await": "installed:tool>1.1.0" }))
    t.through(day + 3L * HOUR, day + 4L * HOUR)
    assert_eq(t.messages(), sent + 1)
    t.told_whole(["app#1"])
  })
}
