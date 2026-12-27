///|
/// One replayed conversation, in one language: what the owner and the
/// agent say at each step, and what the agent tells the person after each
/// update (a realistic reply, as the details ask for it).
priv struct Script {
  words : String
  outcome : String
  next : String
  /// The first finding: the installed build lacks the fix.
  lacking : String
  /// What waits for the release.
  verify : String
  /// An owner's comment on the followed issue, its news on its second line.
  comment : String
  /// What the news on its second line names.
  news : String
  blocked : String
  /// Someone's word that the release is installed, before the runner sees it.
  claim : String
  /// What the agent found of that claim.
  unconfirmed : String
  /// What waits for the release once the blocker is known.
  after : String
  /// A run on the release that failed, why, and the repair.
  ran : String
  failed : String
  repair : String
  repaired : String
  rerun : String
  /// A result that moved nothing, twice.
  same : String
  observed : String
  /// The owner's new direction and the second mandate.
  steer : String
  steered_outcome : String
  steered_next : String
  docs_outcome : String
  docs_next : String
  /// What the docs agent reports: its draft is ready.
  drafted : String
  report : String
  /// The agent's reply to the person after each update, in order.
  replies : Array[String]
}

///|
let chinese_script : Script = {
  words: "验证切换对话后旧对话不再收到任务",
  outcome: "切换对话后旧对话不再收到任务，并有实测为证",
  next: "复现切换实验",
  lacking: "本机仍是 tool 1.1，缺少修复，暂时验不了",
  verify: "等 1.2 装好后重做切换实验",
  comment: "先看了一下。\n修复在 R18 里；R17 有问题，别用。",
  news: "R18",
  blocked: "修复要等 api#2 合入",
  claim: "测试机已安装 1.2，原来的窗口还开着。",
  unconfirmed: "本机 tool --version 仍是 1.1，测试机上的 1.2 不在这里",
  after: "api#2 合入、1.2 装好后重做切换实验",
  ran: "在 1.2.0 上重做了切换实验",
  failed: "实验脚本在第 3 步崩溃",
  repair: "修好实验脚本，再重跑",
  repaired: "脚本已修好，第 3 步通过",
  rerun: "完整重跑切换实验",
  same: "切换仍要 40 秒，原因不明",
  observed: "冷启动 12 秒，热启动 40 秒",
  steer: "先只验证关窗后的行为",
  steered_outcome: "关窗后旧对话不再调用模型，并有实测为证",
  steered_next: "关窗后观察十分钟",
  docs_outcome: "帮助文本说明切换的行为",
  docs_next: "起草帮助文本",
  drafted: "草稿已写好，等对方看",
  report: "帮助文本里要写上关窗的情况",
  replies: [
    "我查过安装路径，本机确实还是 1.1，没有这个修复。等 1.2 装好再重测。",
    "看到了：修复在 R18 里，而且要等 api#2 合入。我把 1.2 的发版需求记在跟踪器上，装好再测。",
    "测试机装了 1.2，但这台机器上查到的还是 1.1，所以还验不了；等本机装上 1.2 再测。",
    "在 1.2.0 上重测时脚本在第 3 步崩了，还没测到切换本身。先修脚本。",
    "脚本修好了，第 3 步能过。接下来完整重跑。", "完整跑了一遍：切换后旧对话没收到任务，但切换要 40 秒，原因还不清楚。",
    "又跑了一次，还是 40 秒，没有新线索。", "按评审的建议分开测了冷热启动：冷启动 12 秒，热启动反而 40 秒，缓存很可能是原因。",
    "补上了观测数据，结果同上：冷 12 秒、热 40 秒。", "帮助文本的草稿已写好，等你看要不要加上关窗的说明。",
    "改为只验证关窗：关窗后观察十分钟，旧对话没有再调用模型。重开窗口后的情况还没测。",
    "已在帮助文本里加了关窗一节，写明关窗后不再调用模型，重开窗口的情况注明未验证。",
  ],
}

///|
let english_script : Script = {
  words: "Verify the old conversation gets no turns after a switch",
  outcome: "After a switch the old conversation gets no turns, shown by a measurement",
  next: "Reproduce the switch experiment",
  lacking: "this host still runs tool 1.1, which lacks the fix, so nothing can be verified yet",
  verify: "redo the switch experiment once 1.2 is installed",
  comment: "Had a first look.\nThe fix is in R18; R17 is broken, do not use it.",
  news: "R18",
  blocked: "the fix waits for api#2 to land",
  claim: "The test host has 1.2 installed now; the old window is still open.",
  unconfirmed: "tool --version here still prints 1.1; the test host's 1.2 is not this host",
  after: "redo the switch experiment once api#2 lands and 1.2 is installed",
  ran: "redid the switch experiment on 1.2.0",
  failed: "the experiment script crashed at step 3",
  repair: "fix the script and rerun",
  repaired: "the script is fixed and step 3 passes",
  rerun: "rerun the whole switch experiment",
  same: "a switch still takes 40 s, cause unknown",
  observed: "a cold start takes 12 s and a warm one 40 s",
  steer: "verify only what happens after the window closes",
  steered_outcome: "After the window closes the old conversation calls no model, shown by a measurement",
  steered_next: "watch ten minutes after closing the window",
  docs_outcome: "The help says how a switch behaves",
  docs_next: "draft the help text",
  drafted: "the draft is ready for the owner",
  report: "the help must cover closing the window",
  replies: [
    "I checked the install path: this host really runs 1.1, without the fix. I will rerun once 1.2 is installed.",
    "Seen: the fix is in R18 and waits on api#2. I filed the 1.2 release on the tracker and will test once it is installed.",
    "The test host has 1.2, but this host still reports 1.1, so nothing can be verified here yet; waiting for 1.2 on this host.",
    "On 1.2.0 the script crashed at step 3, before the switch itself was tested. Fixing the script first.",
    "The script is fixed and step 3 passes. Next, the whole run.", "Whole run done: the old conversation got no turn after the switch, but a switch takes 40 s and I do not know why yet.",
    "Ran it again: still 40 s, no new lead.", "Split cold and warm starts as the review suggested: cold 12 s, warm 40 s, so the cache is the likely cause.",
    "Added the observation; same result, cold 12 s and warm 40 s.", "The help draft is ready; tell me whether it should cover closing the window.",
    "Narrowed to closing the window: for ten minutes after closing, the old conversation called no model. Reopening it is not tested yet.",
    "The help now has a section on closing the window, saying no model is called after; reopening is marked unverified.",
  ],
}

///|
/// What only the scheduler says, in its own words: never in an update.
let scheduler_words : Array[String] = [
  "new linked evidence", "waits for new evidence", "waits for an owner update", "ready work",
  "fallback check", "its await came", "an owner update at revision", "backoff", "Repeated stalls",
  "a correction of a refused report", "the experiment the review designed", "not-before",
]

///|
/// The form an update used to fill in each time: never again.
let form_words : Array[String] = [
  "Mandate:", "Why now", "Next:", "Change:", "Moon Tractor · ", "目标：", "为何现在",
  "下一步：", "变化：", "When done, report", "做完后照详情回报", "created or was bound",
]

///|
/// `message` without its locator, the last line.
fn body(message : String) -> String {
  match message.rev_find("\n↳ ") {
    Some(i) => message[:i].to_owned()
    None => message
  }
}

///|
/// The sentences of `message` but its locator: split at a full stop or a
/// line.
fn sentences(message : String) -> Array[String] {
  body(message)
  .replace_all(old="。", new="\n")
  .replace_all(old=". ", new="\n")
  .replace_all(old="；", new="\n")
  .split("\n")
  .map(s => s.trim().to_owned())
  .filter(s => s.length() >= 8)
  .collect()
}

///|
/// `message` without its locator and the words it quotes from others.
fn own_words(message : String) -> String {
  let out = StringBuilder()
  let mut quoted = 0
  for c in body(message) {
    match c {
      '「' | '“' => quoted += 1
      '」' | '”' => quoted -= 1
      _ if quoted == 0 => out.write_char(c)
      _ => ()
    }
  }
  out.to_string()
}

///|
/// The longest run of English words, letters only and apart by spaces
/// alone, in `text`.
fn english_run(text : String) -> Int32 {
  let mut run = 0
  let mut longest = 0
  let mut in_word = false
  for c in text {
    match c {
      'a'..<='z' | 'A'..<='Z' | '\'' =>
        if !in_word {
          in_word = true
          run += 1
          longest = longest.max(run)
        }
      ' ' | ',' => in_word = false
      _ => {
        in_word = false
        run = 0
      }
    }
  }
  longest
}

///|
/// Replay `s` in a conversation of block:a, with mandate `ship` following
/// the stand-in tracker's issue and, later, mandate `docs` beside it: a wait through noise, the
/// blocker appearing and clearing with the release, a failure and its
/// recovery, two results that move nothing, an independent review, a
/// correction, the owner's new direction and the owner's report on the
/// other mandate. Answers the messages queued, each answered through its
/// own locator.
async fn Trial::replay(self : Trial, s : Script) -> Array[String] {
  let t = self.with_tool()
  @fs.write_text(t.db + ".tool-version", "1.1.0")
  t.issue(0)
  t.conversation("block:a", "thread-a")
  let here = t.in_rex("block:a", "thread-a")
  t.from(here, [
    "mandate",
    "create",
    "ship",
    "--key",
    "open",
    "--words",
    s.words,
    "--outcome",
    s.outcome,
    "--scope",
    "this host",
    "--criterion",
    s.outcome,
    "--next",
    s.next,
  ])
  |> ignore
  t.runner(["enable", "ship"]) |> ignore
  t.briefing(["follow", "ship", "--source", "app#1", "--revision", "1"])
  |> ignore
  t.briefing(["tick"]) |> ignore
  let answer_as = (id : String, report : Json, outcome : String) => {
    t.reply_to(here, id, t.queued("thread-a").last().unwrap(), report) |> ignore
    t.once(outcome) |> ignore
  }
  let answer = (report : Json, outcome : String) => {
    answer_as("ship", report, outcome)
  }
  let waiting : Json = {
    "status": "waiting",
    "await": "installed:tool>=1.2",
    "next": Json::string(s.verify),
  }
  let merged = (base : Json, more : Map[String, Json]) => {
    guard base is Object(fields) else { return base }
    let all = Map::from_iter(fields.iter())
    for k, v in more {
      all[k] = v
    }
    Json::object(all)
  }
  // 1. The first turn: the build lacks the fix; wait for the release.
  t.once("delivered") |> ignore
  answer(merged(waiting, { "fact": Json::string(s.lacking) }), "waiting")
  // Noise: minutes of nothing, the tracker's log, a worker's progress note,
  // status churn. Nothing is said.
  let noise = [
    ("factorium", "review-growth: 16.2 lines over the allowance"),
    ("worker w1", "Reproduced; working on it"),
  ]
  for i, at in [1060000L, 1180000L, 1360000L] {
    t.clock(at)
    t.issue(
      i + 1,
      status=if i == 1 { "landing" } else { "working" },
      comments=noise,
    )
    t.once("idle") |> ignore
  }
  // 2. A blocker appears, and the owner's comment says where the fix is,
  // on its second line.
  let said = [..noise, ("owner", s.comment)]
  t.issue(4, status="ready", comments=said, waits=[("api#2", None)])
  t.once("delivered") |> ignore
  answer(
    merged(waiting, {
      "fact": Json::string(s.blocked),
      "next": Json::string(s.after),
    }),
    "waiting",
  )
  // 2b. Someone says the release is installed: their word, not the
  // runner's check, which still sees 1.1.
  let said = [..said, ("owner", s.claim)]
  t.clock(1420000L)
  t.issue(5, status="ready", comments=said, waits=[("api#2", None)])
  t.once("delivered") |> ignore
  answer(
    merged(waiting, {
      "fact": Json::string(s.unconfirmed),
      "next": Json::string(s.verify),
    }),
    "waiting",
  )
  // 3. Two days on, the blocker clears and the release is installed.
  t.clock(1000000L + 2L * 86400000L)
  @fs.write_text(t.db + ".tool-version", "1.2.0")
  t.issue(6, status="ready", comments=said, waits=[("api#2", Some("landed"))])
  t.once("delivered") |> ignore
  answer(
    {
      "fact": Json::string(s.ran),
      "failed": Json::string(s.failed),
      "next": Json::string(s.repair),
      "status": "ready",
    },
    "unchanged",
  )
  // 4. Its backoff over: recover from the failure.
  t.clock(1000000L + 2L * 86400000L + 120000L)
  t.once("delivered") |> ignore
  answer(
    {
      "fact": Json::string(s.repaired),
      "next": Json::string(s.rerun),
      "status": "ready",
    },
    "progress",
  )
  // 5, 6. Two results that move nothing bring a review.
  let same : Json = {
    "fact": Json::string(s.same),
    "next": Json::string(s.rerun),
    "status": "ready",
    "unchanged": true,
  }
  t.once("delivered") |> ignore
  answer(same, "unchanged")
  t.clock(1000000L + 2L * 86400000L + 240000L)
  t.once("delivered") |> ignore
  answer(same, "unchanged")
  // 7. The review, from the evidence alone, in its own terminal.
  @fs.write_text(t.db + ".review-reply", review.stringify())
  t.clock(1000000L + 2L * 86400000L + 480000L)
  t.once("reviewed") |> ignore
  t.once("delivered") |> ignore
  // 8. The experiment's report lacks its observation: corrected.
  answer(
    {
      "fact": Json::string(s.observed),
      "next": Json::string(s.rerun),
      "status": "ready",
    },
    "rejected",
  )
  t.once("delivered") |> ignore
  answer(
    {
      "fact": Json::string(s.observed),
      "observation": Json::string(s.observed),
      "next": "await the owner",
      "status": "waiting",
      "await": "owner",
    },
    "waiting",
  )
  // 9. A second mandate in the same conversation.
  t.from(here, [
    "mandate",
    "create",
    "docs",
    "--key",
    "open",
    "--words",
    s.docs_outcome,
    "--outcome",
    s.docs_outcome,
    "--scope",
    "help",
    "--criterion",
    s.docs_outcome,
    "--next",
    s.docs_next,
  ])
  |> ignore
  t.runner(["enable", "docs"]) |> ignore
  t.once("delivered") |> ignore
  answer_as(
    "docs",
    {
      "fact": Json::string(s.drafted),
      "next": "await the owner",
      "status": "waiting",
      "await": "owner",
    },
    "waiting",
  )
  // 10. The owner changes the direction of the first.
  invoke(t.exe, t.db, [
    "steer",
    "ship",
    "--revision",
    t.revision("ship"),
    "--key",
    "steer",
    "--words",
    s.steer,
    "--outcome",
    s.steered_outcome,
    "--scope",
    "this host",
    "--criterion",
    s.steered_outcome,
    "--next",
    s.steered_next,
  ])
  |> ignore
  t.once("delivered") |> ignore
  answer(
    {
      "fact": Json::string(s.steered_next),
      "next": "await the owner",
      "status": "waiting",
      "await": "owner",
    },
    "waiting",
  )
  // 11. The owner reports on the second, which the conversation left.
  invoke(t.exe, t.db, [
    "report",
    "docs",
    "--revision",
    t.revision("docs"),
    "--key",
    "owner",
    "--fact",
    s.report,
    "--next",
    s.docs_next,
    "--status",
    "ready",
  ])
  |> ignore
  t.once("delivered") |> ignore
  t.queued("thread-a")
}

///|
/// The conversation as a person reads it: each update and the agent's
/// reply, kept at `STORY_TRANSCRIPT` when set, under `name`.
async fn transcript(
  name : String,
  messages : Array[String],
  replies : Array[String],
) -> Unit {
  guard @env.get_env_vars().get("STORY_TRANSCRIPT") is Some(path) else {
    return
  }
  let out = StringBuilder()
  for i, m in messages {
    out.write_string("Moon Tractor — \{m}\n\n")
    out.write_string("Agent — \{replies.get(i).unwrap_or("")}\n\n")
  }
  @fs.write_text(path + "." + name, out.to_string())
}

///|
/// How often `part` is in `text`.
fn count(text : String, part : String) -> Int32 {
  text.split(part).count() - 1
}

///|
/// What a person reads in every update of a replay, read in sequence with
/// the agent's `replies`: small, in the owner's words, never a scheduler's,
/// a form or the tracker's raw codes, no sentence twice in it or again
/// after it, no reply recited, and the locator last. `opening` are the
/// updates that meet a mandate, which say more.
fn read_through(
  messages : Array[String],
  replies : Array[String],
  zh : Bool,
  opening : Array[Int32],
) -> Unit raise {
  for i, m in messages {
    let budget = if opening.contains(i) { 2048 } else { 1024 }
    assert_true(@utf8.encode(m).length() <= budget, msg=m)
    for w in [..scheduler_words, ..form_words] {
      assert_false(m.contains(w), msg="\{w} in \{i}: \{m}")
    }
    // A version wanted is said as a person says it, never as a predicate,
    // and a tracker's state by its meaning.
    for
      w in [
        ">=", "installed:", "「ready", "“ready", "「working", "“working",
      ] {
      assert_false(m.contains(w), msg="\{w} in \{i}: \{m}")
    }
    // Only the words it quotes from others may be English in Chinese; the
    // owner is named in the owner's language.
    if zh {
      assert_true(english_run(own_words(m)) < 3, msg="\{i}: \{own_words(m)}")
      assert_false(own_words(m).contains("owner"), msg="\{i}: \{m}")
    }
    // No sentence twice in one update, nor again in a later one.
    let own = sentences(m)
    for k, sentence in own {
      assert_false(own[:k].contains(sentence), msg="\{i} twice: \{sentence}")
    }
    for j in 0..<i {
      for sentence in own {
        assert_false(
          sentences(messages[j]).contains(sentence),
          msg="\{j} and \{i} both say: \{sentence}",
        )
      }
    }
    // The reply adds a result: it never recites the update.
    for sentence in sentences(replies[i]) {
      assert_false(m.contains(sentence), msg=sentence)
    }
    // The locator: small, apart, last; the store not named under the home.
    let lines = m.split("\n").collect()
    assert_true(
      lines.last() is Some(l) && l.has_prefix("↳ ") && l.contains("--turn"),
      msg=m,
    )
  }
}

///|
/// A reader of `messages`: the words of their language, and that update
/// `i` says, or never says, `what`.
fn reader(
  messages : Array[String],
  zh : Bool,
) -> (
  (String, String) -> String,
  (Int32, String) -> Unit raise,
  (Int32, String) -> Unit raise,
) {
  (
    (en, cn) => if zh { cn } else { en },
    (i, what) => {
      assert_true(messages[i].contains(what), msg="\{i}: \{messages[i]}")
    },
    (i, what) => {
      assert_false(messages[i].contains(what), msg="\{i}: \{messages[i]}")
    },
  )
}

///|
/// What a person reads across the replay of `s`: checked.
async fn Trial::story(self : Trial, s : Script, zh : Bool) -> Unit {
  let messages = self.replay(s)
  transcript(if zh { "zh" } else { "en" }, messages, s.replies)
  let all = messages.join("\n-- next --\n")
  assert_eq(messages.length(), 12, msg=all)
  let (say, says, never) = reader(messages, zh)
  // Purpose once: the goal is said where the conversation meets the work
  // or comes back to it, never as a field of every update.
  says(0, s.outcome)
  says(0, s.next)
  // The news beyond the first line of a long comment, by its author, named
  // as a person; the issue's state by its meaning. The step the agent just
  // set is not handed back to it, nor a generic one in its place.
  says(1, s.news)
  says(1, say("the owner wrote", "对方在 app#1 上写道"))
  says(1, say("still waits for api#2", "还在等 api#2"))
  never(1, s.outcome)
  never(1, s.verify)
  never(1, say("the step you planned", "计划好的那一步"))
  // Someone's word that the release is there is theirs, apart from what
  // the runner checked, and the stage churn before it is no news. The
  // version the step waits for is named once: no "once it is here" before
  // a step that says the same.
  says(2, s.claim[:12].to_owned())
  says(2, say("tool 1.2 or later", "tool 1.2 或更高版本"))
  never(2, "ready")
  never(2, say("now has", "已装上"))
  assert_true(count(own_words(messages[2]), "1.2") <= 1, msg=messages[2])
  // Two days on: back to the work, its last result, and the release the
  // runner saw. The step written while it waited is never an instruction
  // to keep waiting for what came; the tracker's met wait is said so.
  says(3, s.outcome)
  says(3, s.unconfirmed)
  says(3, "tool 1.2.0")
  says(3, say("has landed", "已合入"))
  assert_false(own_words(messages[3]).contains(s.verify), msg=messages[3])
  // A failure and the step the agent set to recover: once, no second
  // recovery before it.
  says(4, s.failed)
  says(4, s.repair)
  never(4, say("Recover from that first", "先处理这个问题"))
  says(5, s.rerun)
  says(6, s.same)
  for what in ["cache masks change", "cold read", "same cold timing"] {
    says(7, what)
  }
  // What to correct, in the owner's language.
  says(8, "observation")
  if zh {
    never(8, "nonblank")
  }
  says(9, s.docs_outcome)
  says(10, s.steer)
  says(10, s.steered_outcome)
  says(10, s.steered_next)
  // The last result before the change of direction.
  says(10, s.observed)
  // Back to the other mandate after this one's turn: the owner's request,
  // quoted; the draft already done is not asked for again, nor a change
  // announced that did not happen.
  says(11, s.docs_outcome)
  says(11, s.drafted)
  says(11, s.report)
  never(11, s.docs_next)
  never(11, say("now:", "改为"))
  read_through(messages, s.replies, zh, [0, 9])
  // No token, ever, though each turn has one.
  let (_, dumped, _) = run(["--db", self.db, "db", "export"], exe=self.exe)
  guard @json.parse(dumped)
    is { "tables": { "attempts": Array(attempts), .. }, .. } else {
    fail(dumped)
  }
  let mut tokens = 0
  for a in attempts {
    if a is { "token": String(token), .. } {
      tokens += 1
      assert_false(all.contains(token), msg=token)
    }
  }
  assert_eq(tokens, 12)
  // The details still say how to report, and to tell the person the
  // result rather than recite the update.
  let details = self.from(self.in_rex("block:a", "thread-a"), [
    "runner", "turn", "ship", "--turn", "1",
  ])
  assert_true(
    details is { "answer": String(how), "rules": String(_), .. } &&
    how.contains("runner answer ship --turn 1") &&
    how.contains("what it changes") &&
    how.contains("Do not restate the update"),
    msg=details.stringify(),
  )
}

///|
async test "a Chinese conversation tells the story: what is new, why it matters and what it enables, once each" {
  trial(t => t.story(chinese_script, true))
}

///|
async test "an English conversation tells the same story, with nothing repeated across its updates" {
  trial(t => t.story(english_script, false))
}

///|
/// A wait on the tracker through two of its comments, a timer between
/// them, an owner's report that keeps the step, and a release wait whose
/// step was written as what comes after it: in one language.
priv struct Waits {
  words : String
  /// The first step, and the step while it waits.
  start : String
  next : String
  /// What the agent found at first, and after each comment and the timer.
  first : String
  learned : String
  checked : String
  learned_again : String
  /// Two comments of people, both the owner's: a watch's note wakes no one
  /// (docs/adr/0025).
  comment : String
  again : String
  /// The step once the wait is over, what came of it, and the step after.
  ready_next : String
  done : String
  confirm : String
  /// The owner's report, which keeps that step.
  report : String
  /// The step written for once the release is installed.
  after_install : String
  replies : Array[String]
}

///|
let chinese_waits : Waits = {
  words: "确认 app#1 合入后切换不再丢任务",
  start: "看 app#1 现在的状态",
  next: "等 app#1 合入的消息",
  first: "app#1 还在排队，没有新消息",
  learned: "对方说修复方案已定，但还没合入",
  checked: "定时看了一眼，跟踪器没动",
  learned_again: "对方说合入前要先补一个测试",
  comment: "修复方案定了：改成先关旧对话。",
  again: "合入前先补一个切换的回归测试。",
  ready_next: "写切换的回归测试",
  done: "回归测试写好了，本地通过",
  confirm: "在测试机上跑回归测试",
  report: "测试机环境已经备好",
  after_install: "重做切换实验，看旧对话还收不收得到任务",
  replies: [
    "看了 app#1：还在排队，先等合入的消息。", "对方说方案定了，还没合入，我继续等。",
    "定时看了一次，跟踪器没变化，继续等。", "对方要求合入前补回归测试，我先写测试。",
    "回归测试写好了，本地通过，下面去测试机上跑。", "测试机上也通过了；我等本机装上 1.2 再重做实验。",
    "本机装上 1.2 了，重做实验，切换后旧对话没收到任务。",
  ],
}

///|
let english_waits : Waits = {
  words: "Confirm a switch loses no turn once app#1 lands",
  start: "look at app#1's state",
  next: "wait for news that app#1 landed",
  first: "app#1 is still queued, with no news",
  learned: "the owner says the fix is settled but has not landed",
  checked: "a timed look: the tracker did not move",
  learned_again: "the owner wants a test before it lands",
  comment: "The fix is settled: close the old conversation first.",
  again: "Before landing, add a regression test for the switch.",
  ready_next: "write the switch regression test",
  done: "the regression test is written and passes here",
  confirm: "run the regression test on the test host",
  report: "the test host is set up",
  after_install: "redo the switch experiment and see whether the old conversation still gets turns",
  replies: [
    "Looked at app#1: still queued, so I am waiting for it to land.", "The owner says the fix is settled but not landed; still waiting.",
    "Checked on the timer: nothing moved on the tracker; still waiting.", "The owner wants a regression test first, so I am writing it.",
    "The regression test is written and passes here; the test host is next.", "It passes on the test host too; waiting for 1.2 here before redoing the experiment.",
    "1.2 is installed here; redid the experiment and the old conversation got no turn after the switch.",
  ],
}

///|
/// Replay `w`: mandate `wait`, following the stand-in tracker's issue,
/// waits on it; a comment comes, then its own timer, then a second comment
/// with the same step; the agent's step, then the owner's report keeping
/// it; a wait for the release, its step written for once it is here, met.
async fn Trial::waits(self : Trial, w : Waits) -> Array[String] {
  let t = self.with_tool()
  @fs.write_text(t.db + ".tool-version", "1.1.0")
  t.issue(0)
  t.conversation("block:a", "thread-a")
  let here = t.in_rex("block:a", "thread-a")
  t.from(here, [
    "mandate",
    "create",
    "wait",
    "--key",
    "open",
    "--words",
    w.words,
    "--outcome",
    w.words,
    "--scope",
    "this host",
    "--criterion",
    w.words,
    "--next",
    w.start,
  ])
  |> ignore
  t.runner(["enable", "wait"]) |> ignore
  t.briefing(["follow", "wait", "--source", "app#1", "--revision", "1"])
  |> ignore
  t.briefing(["tick"]) |> ignore
  let answer = (report : Json, outcome : String) => {
    t.reply_to(here, "wait", t.queued("thread-a").last().unwrap(), report)
    |> ignore
    t.once(outcome) |> ignore
  }
  let waiting = (fact : String, more : Map[String, Json]) => {
    let all : Map[String, Json] = {
      "fact": Json::string(fact),
      "next": Json::string(w.next),
      "status": "waiting",
      "await": "linked",
    }
    for k, v in more {
      all[k] = v
    }
    Json::object(all)
  }
  t.once("delivered") |> ignore
  answer(waiting(w.first, {}), "waiting")
  // A comment: the agent learns something, the step the same, and sets
  // itself a timer. Stored as a result that moved nothing.
  let said = [("owner", w.comment)]
  t.issue(1, status="ready", comments=said)
  t.once("delivered") |> ignore
  answer(waiting(w.learned, { "wake_seconds": 600 }), "unchanged")
  // Its timer: no news; the wait is not a fruitless attempt.
  t.clock(1000000L + 700000L)
  t.once("delivered") |> ignore
  answer(waiting(w.checked, {}), "unchanged")
  // A second comment, the same step: no generic tail again.
  let said = [..said, ("owner", w.again)]
  t.issue(2, status="ready", comments=said)
  t.once("delivered") |> ignore
  answer(
    {
      "fact": Json::string(w.learned_again),
      "next": Json::string(w.ready_next),
      "status": "ready",
    },
    "progress",
  )
  t.once("delivered") |> ignore
  answer(
    {
      "fact": Json::string(w.done),
      "next": Json::string(w.confirm),
      "status": "ready",
    },
    "progress",
  )
  // The owner reports, keeping the step the agent set.
  invoke(t.exe, t.db, [
    "report",
    "wait",
    "--revision",
    t.revision("wait"),
    "--key",
    "owner",
    "--fact",
    w.report,
    "--next",
    w.confirm,
    "--status",
    "ready",
  ])
  |> ignore
  t.once("delivered") |> ignore
  // A wait for the release, its step written for once it is here.
  answer(
    {
      "fact": Json::string(w.confirm),
      "next": Json::string(w.after_install),
      "status": "waiting",
      "await": "installed:tool>=1.2",
    },
    "waiting",
  )
  @fs.write_text(t.db + ".tool-version", "1.2.0")
  t.once("delivered") |> ignore
  t.queued("thread-a")
}

///|
/// What a person reads across the replay of `w`: checked.
async fn Trial::waited(self : Trial, w : Waits, zh : Bool) -> Unit {
  let messages = self.waits(w)
  transcript(if zh { "waits.zh" } else { "waits.en" }, messages, w.replies)
  assert_eq(messages.length(), 7, msg=messages.join("\n-- next --\n"))
  let (say, says, never) = reader(messages, zh)
  // Each comment by its author, and no generic "see whether this is it"
  // after a step the agent just set.
  says(1, w.comment)
  says(1, say("the owner wrote on app#1", "对方在 app#1 上写道"))
  says(3, w.again)
  for i in [1, 3] {
    never(i, say("see whether this is it", "先看这是不是你等的"))
    never(i, say("the step you planned", "计划好的那一步"))
  }
  // The timer came; a wait that learned something is no attempt that
  // changed nothing, nor one to find another way to.
  says(2, say("10 minutes", "10 分钟"))
  never(2, say("changed nothing", "没变"))
  never(2, say("another way", "别的办法"))
  // The owner's report keeps the step: quoted, and no change announced.
  says(5, w.report)
  never(5, say("now:", "改为"))
  never(5, w.confirm)
  never(5, say("first step", "第一步"))
  // The release came: the step set for then, said as one to take now.
  says(6, "tool 1.2.0")
  says(6, w.after_install)
  never(6, say("once", "装好后"))
  read_through(messages, w.replies, zh, [0])
}

///|
async test "a Chinese wait says each comment once, keeps an unchanged step unchanged and goes on when the release comes" {
  trial(t => t.waited(chinese_waits, true))
}

///|
async test "an English wait says each comment once, keeps an unchanged step unchanged and goes on when the release comes" {
  trial(t => t.waited(english_waits, false))
}
