///|
/// What a turn tells its origin conversation, as Moon Tractor's side of a
/// conversation a person reads (docs/adr/0016): the new fact first, then
/// what it changes for the work and the step or decision it enables. The
/// mandate's purpose is said where the conversation needs it, never as a
/// form filled in each time.
priv enum News {
  /// The last report was refused, and why.
  Correction(String)
  /// An independent review's answer, as the runner kept it
  /// (`Turn::apply`), with the receipts of what it filed.
  Review(Json)
  /// The owner's report, in the owner's words.
  Reported(String)
  /// The owner's new direction, in the owner's words.
  Steered(String)
  /// What the followed source shows that the last update did not.
  Linked(Array[Moved])
  /// The awaited program, as the runner saw it installed.
  Installed(String)
  /// What followed issues came to that the next step did not wait for, when
  /// nothing else woke the turn (docs/adr/0086).
  Others(Array[Gathered])
}

///|
/// How much of the work the conversation must be reminded of.
priv enum Intro {
  /// It meets the mandate for the first time.
  First
  /// It takes over a mandate another conversation worked on.
  Rebound
  /// It comes back to the mandate: after a long gap, another mandate's
  /// turn, or an update it never answered.
  Back
  /// It goes on from the last exchange.
  Continue
}

///|
/// A gap after which the conversation is reminded what the work is.
let long_gap_ms : Int64 = 4L * 3600000L

///|
/// The most text of one quoted piece, in characters.
let quoted_max : Int32 = 240

///|
/// Whether `text` holds Chinese: the owner's words decide the language of
/// an update.
fn chinese(text : String) -> Bool {
  text.iter().any(c => c >= '\u{4E00}' && c <= '\u{9FFF}')
}

///|
/// `text` on one line, at most `n` characters.
fn line(text : String, n : Int32) -> String {
  let flat = text
    .replace_all(old="\n", new=" ")
    .split(" ")
    .filter(w => w != "")
    .map(w => w.to_owned())
    .collect()
    .join(" ")
  if flat.length() > n {
    clip(flat, n - 1) + "…"
  } else {
    flat
  }
}

///|
/// `text` on one line, closed as a sentence of the language.
fn sentence(zh : Bool, text : String) -> String {
  let flat = line(text, quoted_max)
  if flat == "" {
    return ""
  }
  let last = flat.iter().last().unwrap_or(' ')
  if last is ('.' | '!' | '?' | '。' | '！' | '？' | '…') {
    flat
  } else if zh {
    flat + "。"
  } else {
    flat + "."
  }
}

///|
/// `text`, someone else's words, quoted: never restated as a fact.
fn quote(zh : Bool, text : String) -> String {
  let flat = line(text, quoted_max)
  if zh {
    "「\{flat}」"
  } else {
    "“\{flat}”"
  }
}

///|
/// A delay in whole seconds, as a person says it.
fn spoken(zh : Bool, seconds : Int64) -> String {
  let (n, en, cn) = if seconds % 86400L == 0L {
    (seconds / 86400L, "day", "天")
  } else if seconds % 3600L == 0L {
    (seconds / 3600L, "hour", "小时")
  } else if seconds % 60L == 0L {
    (seconds / 60L, "minute", "分钟")
  } else {
    (seconds, "second", "秒")
  }
  if zh {
    "\{n} \{cn}"
  } else if n == 1L {
    "1 \{en}"
  } else {
    "\{n} \{en}s"
  }
}

///|
/// `text` on one line, without the stop that would close it: a clause the
/// sentence goes on from.
fn clause(text : String) -> String {
  line(text, quoted_max).trim_end(chars=".。!！").to_owned()
}

///|
/// `text` closed as a sentence of the language, unless a quote that closes
/// one ends it.
fn stopped(zh : Bool, text : String) -> String {
  let ends = [
    ".”", "!”", "?”", "。」", "！」", "？」", "…”", "…」",
  ]
  if ends.iter().any(e => text.has_suffix(e)) {
    text
  } else if zh {
    text + "。"
  } else {
    text + "."
  }
}

///|
/// What a report's `await` waits for, as a person says it: the program
/// and version an `installed:` await wants, the owner's answer, or news on
/// the tracker. Never the predicate itself.
fn wanted(zh : Bool, awaited : String) -> String {
  match installed(awaited) {
    Some((program, strict, want)) => {
      let v = want.map(n => n.to_string()).join(".")
      match (zh, strict) {
        (true, false) => "\{program} \{v} 或更高版本"
        (true, true) => "高于 \{v} 的 \{program}"
        (false, false) => "\{program} \{v} or later"
        (false, true) => "\{program} newer than \{v}"
      }
    }
    None if awaited == "owner" =>
      if zh {
        "对方的答复"
      } else {
        "the owner's answer"
      }
    None if waited(awaited) is ([_, ..] as issues) =>
      issues
      .map(w => {
        match w {
          Issue(link) => link
          Next(repo, title) =>
            if zh {
              "\{repo} 下一个「\{title}」"
            } else {
              "\{repo}'s next “\{title}”"
            }
        }
      })
      .join(if zh { "、" } else { ", " })
    None => if zh { "跟踪器上的进展" } else { "news on the tracker" }
  }
}

///|
/// Who wrote a comment, as the conversation names them: the owner in the
/// owner's language, anyone else by their tracker name, set apart from
/// the Chinese after it.
fn author(zh : Bool, by : String) -> String {
  match (by, zh) {
    ("owner", true) => "对方"
    ("owner", false) => "the owner"
    (_, true) => by + " "
    _ => by
  }
}

///|
/// The comments topic `t` gained, in order, each run by one author named
/// once, and how to read those it was not shown or the end of one cut.
fn wrote(zh : Bool, t : Moved) -> String {
  let say = (en : String, cn : String) => if zh { cn } else { en }
  let parts = []
  for i, c in t.comments {
    let cut = t.cut && i == t.comments.length() - 1
    let words = quote(
      zh,
      if cut {
        c.1.trim_end().to_owned() + "…"
      } else {
        c.1
      },
    )
    let who = author(zh, c.0)
    parts.push(
      if i > 0 && t.comments[i - 1].0 == c.0 {
        words
      } else if i == 0 {
        say(
          "\{who} wrote on \{t.link}: \{words}",
          "\{who}在 \{t.link} 上写道：\{words}",
        )
      } else {
        say("then \{who}: \{words}", "随后\{who}写道：\{words}")
      },
    )
  }
  let missed = []
  match t.unshown {
    Some(0) => ()
    Some(n) =>
      missed.push(
        say(
          "\{n} earlier \{if n == 1 { "comment" } else { "comments" }} there not shown here",
          "那里还有 \{n} 条更早的留言没列出",
        ),
      )
    None =>
      missed.push(
        say(
          "earlier comments there may not be shown here", "那里可能还有更早的留言没列出",
        ),
      )
  }
  if t.routine > 0 {
    missed.push(
      say(
        "\{t.routine} routine \{if t.routine == 1 { "note" } else { "notes" }} of workers or the watch not shown here",
        "工作者或 watch 的 \{t.routine} 条例行留言没列出",
      ),
    )
  }
  if t.cut {
    missed.push(
      say(
        "the end of the last cut off here", "最后一条的结尾在这里被截掉了",
      ),
    )
  }
  if !missed.is_empty() {
    let read = match t.link.split_once("#") {
      Some((repo, n)) => "`factorium issue show \{repo} \{n}`"
      None => t.link
    }
    parts.push(
      missed.join(say(" and ", "，")) + say(" (\{read})", "（\{read}）"),
    )
  }
  parts.join(say(", ", "，"))
}

///|
/// What a refusal the runner gives means, in Chinese; None for one it has
/// no words for, which is then quoted as the runner gave it.
fn refusal_meant(why : String) -> String? {
  if why == no_observation {
    Some(
      "实验的回报里要写明观察到的结果（observation），不能空着",
    )
  } else if why == await_status {
    Some(
      "写了要等什么（await），状态就要是在等（waiting）或受阻（blocked）",
    )
  } else if why == await_unfollowed {
    Some(
      "这个任务没有跟踪的来源，不能等跟踪器上的进展；可以改等某个版本装好、等对方答复，或设一个定时检查",
    )
  } else {
    None
  }
}

///|
/// What this turn's conversation learns that it has not: a correction or
/// a review's answer it is told once, what the owner said since the last
/// turn, what the followed source shows since the last update, and an
/// awaited program now installed.
fn Turn::news(
  self : Turn,
  tx : @db.Tx,
  details : Map[String, Json],
  fresh : Bool,
  shown : String?,
  last : Json?,
) -> Array[News] raise {
  let b = self.plan.brief
  let news = []
  match details.get("pending") {
    Some({ "correction": String(c), .. } as p) =>
      news.push(
        Correction(
          match p {
            { "why": String(w), .. } => w
            _ => c
          },
        ),
      )
    Some({ "independent_review": r, .. }) => news.push(Review(r))
    _ => ()
  }
  // An owner update since the last turn: what the owner said.
  if tx
    .query(
      "SELECT h.request FROM history h JOIN enrollment e ON e.id=h.id WHERE h.id=? AND e.revision<>? ORDER BY h.seq DESC LIMIT 1",
      [Text(b.id), Int(b.revision)],
    )
    .get(0)
    is Some(r) {
    match @json.parse(r.text(0)) {
      { "verb": "report", "fact": String(f), .. } => news.push(Reported(f))
      { "verb": "steer", "words": String(w), .. } => news.push(Steered(w))
      _ => ()
    }
  }
  // An `installed:` await met since the last report: the runner cleared it
  // and kept what it saw (`check_awaits`).
  let installed = if self.awaited(tx, last).has_prefix(installed_prefix) {
    tx
    .query(
      "SELECT awaited FROM enrollment WHERE id=? AND awaits IS NULL AND awaited IS NOT NULL",
      [Text(b.id)],
    )
    .get(0)
    .map(r => r.text(0))
  } else {
    None
  }
  if (fresh || installed is Some(_)) &&
    linked_text(Json::object(details)) is Some(evidence) {
    let topics = moved(b.id, evidence, shown)
    // What woke nothing while the installation was awaited is told by
    // where each topic stands now, never by the comments made meanwhile,
    // which stay on demand (docs/adr/0025).
    let topics = if fresh {
      topics
    } else {
      topics
      .filter(t => t.state is Some(_))
      .map(t => {
        ..t,
        comments: [],
        places: [],
        unshown: Some(0),
        cut: false,
        routine: 0,
      })
    }
    if !topics.is_empty() {
      news.push(Linked(topics))
    }
  }
  if installed is Some(seen) {
    news.push(Installed(seen))
  }
  news
}

///|
/// What the last report awaited; or, when it named nothing, the
/// installation that came while its turn awaited its answer, its wake kept
/// (`Turn::apply`).
fn Turn::awaited(self : Turn, tx : @db.Tx, last : Json?) -> String raise {
  let reported = last.map_or("", r => label(r, "await"))
  if reported != "" {
    return reported
  }
  tx
  .query(
    "SELECT COALESCE(why,''),wake_kind,wake_ref FROM enrollment WHERE id=?",
    [Text(self.plan.brief.id)],
  )
  .get(0)
  .bind(installed_from_row)
  .unwrap_or("")
}

///|
/// Pre-loaded data needed to render a turn's conversational update without
/// querying SQLite during message formatting.
priv struct StoryFrame {
  brief : @core.Brief
  due_reason : String
  await_named : String?
  zh : Bool
  intro : Intro
  told : Bool
  last : Json?
  outcome : String
  news : Array[News]
  given : Bool
  planned : Bool
  awaited : String
  retold : Bool
  locator : String
  exploration_text : String?
  /// Whether the mandate explores: a turn not itself an exploration then
  /// ends by pointing to the follow-up its result may leave (docs/adr/0039).
  explores : Bool
  /// What it says of the questions that go with its step (docs/adr/0057).
  along : String?
  /// What it says of open requests it gives no words of (docs/adr/0060).
  requests : String?
  /// What turned for the worse of the goal, said before anything else.
  turned : String?
  /// What came to be of issues the next step did not wait for, told beside
  /// its news (docs/adr/0086).
  beside : Array[Gathered]
}

///|
/// What earlier turns last showed of the topics of linked evidence `now`:
/// each topic's line from the newest turn that showed it whole. A turn that
/// showed all there was ends the search, since a topic it lacks is new; one
/// that left topics out does not (docs/adr/0058).
fn Turn::last_shown(self : Turn, tx : @db.Tx, now : String) -> String raise {
  let id = self.plan.brief.id
  let wanted = whole_lines(now).0.map(l => topic(id, l).0)
  let found : Map[String, String] = Map([])
  let mut before = self.number
  turns~: for ;; {
    let rows = tx.query(
      "SELECT turn,context FROM attempts WHERE id=? AND origin IS NOT NULL AND phase<>'review' AND turn<? AND context IS NOT NULL ORDER BY turn DESC LIMIT 5",
      [Text(id), Int(before)],
    )
    if rows.is_empty() {
      break turns~
    }
    for r in rows {
      before = r.int(0)
      guard linked_text(json_at(r, 1)) is Some(text) else { continue }
      let (lines, whole) = whole_lines(text)
      // Of a topic's lines in one turn, the last is the newest.
      for l in lines.rev() {
        let link = topic(id, l).0
        if !found.contains(link) {
          found[link] = l
        }
      }
      if whole || wanted.iter().all(t => found.contains(t)) {
        break turns~
      }
    }
  }
  found.values().collect().join("\n")
}

///|
/// What this turn's message is written from (`render_message`).
fn Turn::load_story(
  self : Turn,
  tx : @db.Tx,
  details~ : Map[String, Json],
  fresh~ : Bool,
  origin~ : Origin,
  retold~ : Bool,
  locator~ : String,
  together~ : Together?,
  queued? : Candidate,
  moved? : String,
  read~ : String,
) -> StoryFrame raise {
  let b = self.plan.brief
  let zh = chinese(b.words + b.outcome + b.next)
  let (last, outcome) = last_report(tx, b.id)
  let previous = tx
    .query(
      "SELECT context,started,answer IS NOT NULL FROM attempts WHERE id=? AND origin IS NOT NULL AND phase<>'review' AND turn<? ORDER BY turn DESC LIMIT 1",
      [Text(b.id), Int(self.number)],
    )
    .get(0)
    .map(r => (json_at(r, 0), r.int64(1), r.int(2) == 1))
  let shown = linked_text(Json::object(details)).map(now => {
    self.last_shown(tx, now)
  })
  let other = tx
    .query(
      "SELECT a.id FROM attempts a JOIN origins s ON s.serial=a.origin WHERE s.block=? AND s.conversation=? AND a.phase<>'review' AND a.turn<? ORDER BY a.turn DESC LIMIT 1",
      [Text(origin.block), Text(origin.conversation), Int(self.number)],
    )
    .get(0)
    .map(r => r.text(0))
  let news = self.news(tx, details, fresh, shown, last)
  // An exploration says only its question: they wait on (docs/adr/0020).
  let (gathered, upto) = if speculative(self.plan.due_reason) {
    ([], 0L)
  } else {
    gathered(tx, b.id)
  }
  if !gathered.is_empty() {
    details["gathered"] = {
      "upto": Json::number(upto.to_double()),
      "issues": ToJson::to_json(gathered),
    }
  }
  // Told once: by the list, but for someone's word on one.
  let news = news.filter_map(n => {
    match n {
      Linked(topics) => {
        let rest = topics.filter(t => {
          !t.comments.is_empty() || !gathered.any(g => g.link == t.link)
        })
        if rest.is_empty() {
          None
        } else {
          Some(Linked(rest))
        }
      }
      _ => Some(n)
    }
  })
  let alone = news.is_empty() &&
    !gathered.is_empty() &&
    evidence_wake(self.plan.due_reason)
  if alone {
    news.push(Others(gathered))
  }
  let intro = match previous {
    _ if origin.turns == 0 => if last is None { First } else { Rebound }
    _ if news.iter().any(n => n is Steered(_)) => Continue
    None => Back
    Some((_, at, answered)) =>
      if other.map_or(false, l => l != b.id) ||
        !answered ||
        @jobs.clock(tx) - at >= long_gap_ms {
        Back
      } else {
        Continue
      }
  }
  let exploration_text = if news.is_empty() &&
    is_exploration(self.plan.due_reason) {
    if asked(tx, b.id, self.plan.due_reason, self.number) is Some(a) {
      Some(research_said(tx, b.id, self.plan.due_reason, a, zh))
    } else if together is Some(t) {
      Some(t.asked_alone(zh))
    } else if lead_of(self.plan.due_reason) is Some(lead) {
      let because = lead_rationale(tx, b.id, lead, zh)
      let number = queued.map_or("", c => {
        if zh {
          "（问题 \{c.serial}）"
        } else {
          ", question \{c.serial}"
        }
      })
      let since = moved_said(zh, queued.map_or("", c => c.moved))
      Some(
        if zh {
          "眼下没有别的现成工作，去查你提到的线索\{number}：\{sentence(true, lead)}\{because}\{since} 没有发现就用一句话说明。"
        } else {
          "Time to follow the lead you named\{number}, while nothing else is ready: \{sentence(false, lead)}\{because}\{since} If nothing turns up, say so in one sentence."
        },
      )
    } else if chosen_of(self.plan.due_reason) is Some(_) &&
      chosen_said(tx, b.id, zh) is Some(question) {
      let harm = chosen_json(tx, b.id) is Some(c) &&
        field(c, "key").has_prefix(harm_key)
      Some(
        if harm {
          question
        } else if zh {
          "眼下没有别的现成工作，从这个任务自己的证据里挑出一个问题：\{question}怎么查由你决定；没有发现就用一句话说明。"
        } else {
          "While nothing else is ready, a question from this mandate's own evidence: \{question} Choose how to look into it; if nothing turns up, say so in one sentence."
        },
      )
    } else {
      measured_lead(tx, b.id, self.plan.due_reason, zh).map(lead => {
        if zh {
          "眼下没有别的现成工作，运行器测到一条线索：\{lead}没有发现就用一句话说明。"
        } else {
          "While nothing else is ready, a lead the runner measured: \{lead} If nothing turns up, say so in one sentence."
        }
      })
    }
  } else {
    None
  }
  {
    brief: b,
    due_reason: self.plan.due_reason,
    await_named: self.plan.await_named,
    zh,
    intro,
    told: other is Some(_),
    last,
    outcome,
    news,
    given: previous is Some((ctx, _, _)) &&
    property(property(ctx, "brief"), "next") is String(n) &&
    n == b.next,
    planned: last.map_or("", r => label(r, "next")) == b.next,
    awaited: self.awaited(tx, last),
    retold,
    locator,
    exploration_text,
    explores: self.plan.explore,
    along: if exploration_text is None {
      match (together.map(t => t.on_the_way(zh)), moved) {
        (Some(a), Some(m)) => Some(if zh { a + m } else { "\{a} \{m}" })
        (a, None) => a
        (None, m) => m
      }
    } else {
      None
    },
    requests: self.show_requests(tx, details, news, zh, read),
    turned: turnings_said(tx, b, self.number, zh),
    beside: if alone {
      []
    } else {
      gathered
    },
  }
}

///|
/// How many of the topics that moved a message tells; the rest are in its
/// details.
const TOPICS_SAID : Int32 = 3

///|
/// What an independent review, `answer`, found and did, in a few sentences:
/// one for each field it gave, and its writes' receipts.
fn review_said(zh : Bool, answer : Json) -> String {
  let parts = []
  let add = (text : String, before : (String, String), after : (String, String)) => {
    if text != "" {
      parts.push(
        if zh {
          before.1 + text + after.1
        } else {
          before.0 + text + after.0
        },
      )
    }
  }
  let end = (".", "。")
  for
    said in [
      (
        "review",
        (
          "An independent review judged the evidence afresh: ", "一次独立评审重新看了证据：",
        ),
        end,
      ),
      (
        "hypothesis",
        ("Its alternative explanation: ", "它的另一种解释："),
        end,
      ),
      (
        "experiment",
        ("The test that tells them apart: ", "能区分两者的实验："),
        end,
      ),
      (
        "falsifier",
        ("The alternative is wrong if ", "若结果是"),
        (".", "，这个解释就不成立。"),
      ),
      ("observation", ("It saw: ", "它看到的结果："), end),
      (
        "acted",
        (
          "It has done this itself, not to be done again: ", "它自己已经做了这些，不要重做：",
        ),
        end,
      ),
    ] {
    let (field, before, after) = said
    let text = label(answer, field)
    add(if text == "" { "" } else { quote(zh, text) }, before, after)
  }
  let filed = rows(answer, "filed").map(r => {
    let detail = label(r, "detail")
    if detail == "" {
      label(r, "status")
    } else {
      detail
    }
  })
  add(
    filed.join(if zh { "；" } else { "; " }),
    ("On the tracker, for its request: ", "它请求的跟踪器写入："),
    end,
  )
  parts.join(if zh { "" } else { " " })
}

///|
/// Pure EN/ZH story renderer for a pre-loaded `StoryFrame`; `confirmed`, what
/// to tell the person of a first handoff proved since (docs/adr/0082).
fn render_message(f : StoryFrame, confirmed? : String) -> String {
  let b = f.brief
  let zh = f.zh
  let say = (en : String, cn : String) => if zh { cn } else { en }
  let said = (text : String) => sentence(zh, text)
  let quoted_ = (text : String) => quote(zh, text)
  let next = sentence(zh, b.next)
  let fact = f.last.map_or("", r => label(r, "fact"))
  let heard = f.intro is Continue && (f.given || f.planned)
  let waiting = f.last is Some(r) && label(r, "status") != "ready"
  let version = f.awaited
    .rev_find(">")
    .map_or("", i => f.awaited[i + 1:].trim_start(chars="=").to_owned())
  let names_wait = version != "" && b.next.contains(version)
  let came = f.news.iter().any(n => n is Installed(_))
  let parts = []
  if f.turned is Some(text) {
    parts.push(text)
  }
  match f.intro {
    First | Rebound =>
      parts.push(
        say(
          "This conversation \{if f.told { "now also " } else { "" }}carries mandate \{b.id}: \{said(b.outcome)}",
          "这个对话\{if f.told { "也" } else { "" }}负责任务 \{b.id}：\{said(b.outcome)}",
        ) +
        (if f.told {
          ""
        } else {
          say(
            " Moon Tractor brings its news here one update at a time; work on it here, under this project's rules and the person's scope. The command at the end of each update shows its details and how to report.",
            "Moon Tractor 有新进展会逐条送到这里；请在这里按本项目的规则和对方给的范围推进。每条消息末尾的命令可查看这一轮的细节和回报方式。",
          )
        }),
      )
    Back =>
      parts.push(
        say(
          "Back to \{b.id}: \{said(b.outcome)}",
          "回到任务 \{b.id}：\{said(b.outcome)}",
        ),
      )
    Continue => ()
  }
  let exploring = is_exploration(f.due_reason)
  if f.intro is (Rebound | Back) && fact != "" && !exploring {
    parts.push(
      say("The last result: \{said(fact)}", "最近的结果：\{said(fact)}"),
    )
  }
  let mut then : String? = None
  for item in f.news {
    match item {
      Correction(why) =>
        parts.push(
          say(
            "Your last report was not accepted: the runner said \{quoted_(why)}. Send it again with that put right; keep what was true, and invent nothing you did not observe.",
            "上一份回报没有被接受，" +
            refusal_meant(why).map_or("运行器的理由是\{quoted_(why)}", m => {
              "运行器的意思是：\{m}"
            }) +
            "。改正这一点后再发一次；属实的部分照旧，没观察到的不要补。",
          ),
        )
      Review(answer) => {
        parts.push(review_said(zh, answer))
        then = Some(
          if label(answer, "observation") != "" {
            say(
              "It ran that test already, so go on from its result: \{next}",
              "实验它已经做过，不用重做，从结果接着走：\{next}",
            )
          } else {
            say(
              "Run that test here before changing course, and say what it showed.",
              "先在这里做这个实验，再决定是否改方向，并说明结果。",
            )
          },
        )
      }
      Reported(rf) => {
        let kept = f.planned && f.intro is Continue
        parts.push(
          say(
            "The owner reports \{quoted_(rf)}\{if kept { "; the next step stands" } else { "" }}.",
            "对方补充了情况：\{quoted_(rf)}\{if kept { "，下一步不变" } else { "" }}。",
          ),
        )
        then = if kept || (f.given && !f.planned) {
          None
        } else if f.planned {
          Some(
            say("The next step is still: \{next}", "下一步仍是：\{next}"),
          )
        } else {
          Some(say("The next step now: \{next}", "下一步改为：\{next}"))
        }
      }
      Steered(w) => {
        parts.push(
          say(
            "The owner changed the direction of \{b.id}: \{quoted_(w)}. The work now aims at: \{said(b.outcome)}",
            "对方调整了任务 \{b.id} 的方向：\{quoted_(w)}。现在要做到：\{said(b.outcome)}",
          ),
        )
        if fact != "" {
          parts.push(
            say(
              "The last result before the change: \{said(fact)}",
              "调整前的最新结果：\{said(fact)}",
            ),
          )
        }
        then = Some(
          say(
            "The first step on it: \{next}",
            "新方向的第一步：\{next}",
          ),
        )
      }
      Linked(topics) => {
        let said = topics
          .iter()
          .take(TOPICS_SAID)
          .map(t => {
            let state = t.state.map_or("", st => {
              match state_said(zh, st) {
                Some(meant) => "\{t.link} \{meant}"
                None =>
                  say(
                    "\{t.link} now reads \{quoted_(st)}",
                    "\{t.link} 现在是\{quoted_(st)}",
                  )
              }
            })
            [state, wrote(zh, t)]
            .filter(x => x != "")
            .join(say(", and ", "，"))
          })
          .collect()
          .join(say("; ", "；"))
        parts.push(
          stopped(zh, say("On the tracker, \{said}", "跟踪器上，\{said}")),
        )
        if then is None && !came {
          let unseen = f.awaited.has_prefix(installed_prefix) &&
            version != "" &&
            topics
            .iter()
            .any(t => t.comments.iter().any(c => c.1.contains(version)))
          if unseen {
            parts.push(
              say(
                "That is someone's word: the runner has not yet seen \{wanted(zh, f.awaited)} on this host, so do not rely on it yet.",
                "这是留言里的说法：运行器还没在本机检测到 \{wanted(zh, f.awaited)}，先别当真。",
              ),
            )
          }
          if !heard {
            then = Some(
              if f.awaited.has_prefix(installed_prefix) && waiting && names_wait {
                say("The plan stands: \{next}", "计划照旧：\{next}")
              } else if f.awaited.has_prefix(installed_prefix) && waiting {
                say("Once it is here: \{next}", "装上之后：\{next}")
              } else if waiting {
                say(
                  "You were waiting for \{wanted(zh, f.awaited)}: if this is it, go on: \{next}",
                  "你在等\{wanted(zh, f.awaited)}：如果就是它，接着做：\{next}",
                )
              } else {
                say(
                  "See whether it changes the plan: \{next}",
                  "看它是否改变计划：\{next}",
                )
              },
            )
          }
        }
      }
      Installed(seen) => {
        parts.push(
          say(
            "This host now has \{seen}: the \{wanted(zh, f.awaited)} you waited for is here.",
            "本机已装上 \{seen}，你在等的 \{wanted(zh, f.awaited)}到了。",
          ),
        )
        then = Some(
          if names_wait {
            say(
              "The step you set while waiting, \{quoted_(b.next)}, no longer waits on the version.",
              "你等它时定的下一步是\{quoted_(b.next)}，其中要等的版本已经到了。",
            )
          } else {
            say("You can go on: \{next}", "可以接着做：\{next}")
          },
        )
      }
      Others(gathered) => {
        parts.push(gathered_said(zh, gathered))
        if !heard {
          then = Some(
            say("The next step stands: \{next}", "下一步照旧：\{next}"),
          )
        }
      }
    }
  }
  if f.news.is_empty() && exploring {
    parts.push(
      match f.exploration_text {
        Some(text) => text
        None => {
          let waits = match f.await_named {
            Some(a) =>
              say(
                "Nothing new yet for the check that waits for \{wanted(zh, a)}; it comes back here when there is. Meanwhile take",
                "等待中的检查（等\{wanted(zh, a)}）还没有新消息，有了会回到这里。先",
              )
            None =>
              say("No work is ready: take", "眼下没有现成的工作：")
          }
          waits +
          say(
            " another direction within the scope: one question earlier turns have not settled. Tell the person in a sentence which question and why; if nothing turns up, say so in one sentence.",
            "在任务范围内换个方向，挑一个之前没查清的问题，用一句话告诉对方在查什么、为什么；没有发现就用一句话说明。",
          )
        }
      },
    )
  } else if f.news.is_empty() {
    let last_failed = f.last.map_or("", r => label(r, "failed"))
    let last_timer = f.last.bind(r => {
      match property(r, "wake_seconds") {
        Number(s, ..) => Some(s.to_int64())
        _ => None
      }
    })
    if last_timer is Some(s) {
      parts.push(
        say(
          "The check you set for \{spoken(zh, s)} later is due.",
          "你约在 \{spoken(zh, s)} 后的检查到了。",
        ),
      )
    }
    if last_failed != "" {
      then = Some(
        say(
          "The last step failed: \{clause(last_failed)}; now: \{next}",
          "上一步失败了：\{clause(last_failed)}，接下来：\{next}",
        ),
      )
    } else if f.outcome == "unchanged" && !waiting {
      if f.intro is Continue {
        parts.push(
          say(
            "The last attempt changed nothing: \{said(fact)}",
            "上一次尝试结果没变：\{said(fact)}",
          ),
        )
      }
      then = Some(
        say(
          "Before repeating it, look for another way to: \{next}",
          "重复之前，先想想有没有别的办法：\{next}",
        ),
      )
    } else if f.last is None {
      then = Some(say("Start with: \{next}", "先做：\{next}"))
    } else if last_timer is Some(_) {
      then = Some(say("Planned: \{next}", "计划是：\{next}"))
    } else {
      then = Some(say("Go on: \{next}", "接着：\{next}"))
    }
  }
  if then is Some(t) {
    parts.push(t)
  }
  if !f.beside.is_empty() {
    parts.push(gathered_said(zh, f.beside))
  }
  if f.along is Some(text) {
    parts.push(text)
  }
  if f.requests is Some(text) {
    parts.push(text)
  }
  if confirmed is Some(text) {
    parts.push(
      say(
        "Tell the person this once: \{text}",
        "请把这件事告诉对方一次：\{text}",
      ),
    )
  }
  // Not on an exploration: it says only its question (docs/adr/0020).
  if f.explores && !exploring {
    parts.push(
      say(
        "If your result leaves one specific question open, leave it as a lead; the details say how.",
        "结果若留下一个具体的未解问题，就把它记成 lead，做法见细节。",
      ),
    )
  }
  if f.retold {
    parts.push(
      say(
        "Limits earlier turns named no longer hold, neither a read-only step nor a tracker grant or count: make the edits and checks this step needs here and use local Factorium, under this project's own rules and the person's scope; the details give the rules.",
        "先前几轮提到的限制不再适用，包括只读的一步、跟踪器授权和写入次数：按本项目自己的规则和对方给的范围，在这里做该做的修改和验证，也可以直接用本机的 Factorium；详情里有规则。",
      ),
    )
  }
  parts.join(say(" ", "")) + "\n\n↳ " + f.locator
}
