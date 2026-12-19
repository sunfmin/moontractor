///|
/// What a turn tells its origin conversation, as Moon Tractor's side of a
/// conversation a person reads (docs/adr/0016): the new fact first, then
/// what it changes for the work and the step or decision it enables. The
/// mandate's purpose is said where the conversation needs it, never as a
/// form filled in each time.
priv enum News {
  /// The last report was refused, and why.
  Correction(String)
  /// An independent review's objection and its discriminating test.
  Review(
    review~ : String,
    hypothesis~ : String,
    experiment~ : String,
    falsifier~ : String,
  )
  /// The owner's report, in the owner's words.
  Reported(String)
  /// The owner's new direction, in the owner's words.
  Steered(String)
  /// What the followed source shows that the last update did not.
  Linked(Array[Moved])
  /// The awaited program, as the runner saw it installed.
  Installed(String)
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
/// The stages `observe` writes a topic in, longest first, by their
/// meaning: in English and in Chinese.
let stages : Array[(String, String, String)] = [
  (
    "closed without landing", "was closed without landing", "没合入就关闭了",
  ),
  (
    "finished in tracker", "is finished on the tracker", "在跟踪器上已完成",
  ),
  ("awaiting cut", "waits for a release cut", "在等发版"),
  ("unfinished", "was closed unfinished", "关闭了但没做完"),
  ("waiting_for_human", "waits for a person's answer", "在等人答复"),
  ("ready", "is queued", "在排队"),
  ("working", "is being worked on", "正在做"),
  ("landing", "is landing", "正在合入"),
  ("parked", "is parked", "暂停了"),
  ("closed", "is closed", "已关闭"),
]

///|
/// A topic's state as `observe` writes it (its stage, why and the issues
/// it waits for) said by its meaning: the stage, a landing, and each wait,
/// open or met. None when a word of it is none of these: the state is then
/// quoted as the tracker wrote it, and its details hold the rest.
fn state_said(zh : Bool, state : String) -> String? {
  let say = (en : String, cn : String) => if zh { cn } else { en }
  guard stages
    .iter()
    .find_first(s => state == s.0 || state.has_prefix(s.0 + " "))
    is Some((stage, en, cn)) else {
    return None
  }
  let words : Array[String] = state[stage.length():]
    .split(" ")
    .filter(w => w != "")
    .map(w => w.to_owned())
    .collect()
  let parts = []
  let mut rest = words[:]
  if (stage, rest) is ("closed", ["landed", "as", _, .. more]) {
    parts.push(say("has landed", "已合入"))
    rest = more
  } else {
    parts.push(say(en, cn))
  }
  while rest is [on, .. more] {
    guard on.contains("#") else { return None }
    match more {
      ["landed", .. after] => {
        parts.push(
          say("the \{on} it waits for has landed", "它等的 \{on} 已合入"),
        )
        rest = after
      }
      [w, ..] if !w.contains("#") => return None
      _ => {
        parts.push(say("still waits for \{on}", "还在等 \{on}"))
        rest = more
      }
    }
  }
  Some(parts.join(say(" and ", "，")))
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
/// A followed topic that moved since the conversation's last update: its
/// state, when it moved past churn, the comments it has not heard, in
/// order, by their authors, how many more it was not shown (`None` when
/// some may be and how many is not known), and whether the last was cut
/// short (`cut_mark`). Someone's word, never what the
/// runner saw.
priv struct Moved {
  link : String
  state : String?
  comments : Array[(String, String)]
  unshown : Int32?
  cut : Bool
  /// How many routine notes, of workers and the watch, it gained and is
  /// not told (docs/adr/0025).
  routine : Int32
}

///|
/// A line of linked evidence of mandate `id`: the topic, its state and
/// the comments it ends with (`comments_in`).
fn topic(
  id : String,
  text : String,
) -> (String, String, Array[(Int32, String, String)]) {
  let l = text.trim()
  let l = l.strip_prefix(id + " ").unwrap_or(l)
  let (head, comments) = match l.split_once(" — ") {
    Some((h, c)) => (h, comments_in(c.to_owned()))
    None => (l, [])
  }
  match head.split_once(" ") {
    Some((link, state)) =>
      (link.to_owned(), line(state.to_owned(), 200), comments)
    None => (head.to_owned(), "", comments)
  }
}

///|
/// Whether a topic's state moved only among the stages of work under way:
/// churn, never news (docs/adr/0014).
fn churn(before : String, after : String) -> Bool {
  let split = (s : String) => {
    match s.split_once(" ") {
      Some((stage, rest)) => (stage.to_owned(), rest.to_owned())
      None => (s, "")
    }
  }
  let (b, b_rest) = split(before)
  let (a, a_rest) = split(after)
  routine(b) && routine(a) && b_rest == a_rest
}

///|
/// What the linked evidence `now` of mandate `id` shows that `before`, the
/// evidence the conversation was last shown, did not, topic by topic,
/// wherever it is in the text. Every topic when nothing was shown before.
fn moved(id : String, now : String, before : String?) -> Array[Moved] {
  let shown : Map[String, (String, (Int32, String, String)?)] = Map([])
  for l in before.map_or([], b => b.split("\n").collect()) {
    let (link, state, comments) = topic(id, l.to_owned())
    shown[link] = (state, comments.last())
  }
  let out = []
  for l in now.split("\n") {
    if l.trim() == "" {
      continue
    }
    let (link, state, comments) = topic(id, l.to_owned())
    let (was, said) = match shown.get(link) {
      Some((w, c)) => (Some(w), c)
      None => (None, None)
    }
    let state = match was {
      Some(w) if w == state || churn(w, state) => None
      _ => if state == "" { None } else { Some(state) }
    }
    let (heard, unshown) = unheard(comments, said)
    // Routine notes woke no one: they are counted, never told after
    // (docs/adr/0025).
    let comments = heard.filter(c => !routine_author(c.1)).map(c => (c.1, c.2))
    let routine = heard.length() - comments.length()
    let mut cut = false
    if comments.last() is Some((by, text)) &&
      text.strip_suffix(cut_mark) is Some(kept) {
      comments[comments.length() - 1] = (by, kept.to_owned())
      cut = true
    }
    if state is Some(_) || !comments.is_empty() {
      out.push({ link, state, comments, unshown, cut, routine, })
    }
  }
  out
}

///|
/// Of the comments a topic's line shows `now`, those after the last one
/// the conversation was shown, `said`, in order, and how many new ones
/// came between it and the first shown now (`None`: some may have, how
/// many is not known). A line kept before places were (place 0) is matched
/// by its words, its newest kept cut matching the whole: what follows it is
/// new. When it is gone and `now` begins past place 1, it was before them,
/// so all are new, and between it and them up to the first's place less
/// two; when `now` begins at place 1, which is new is not known, and the
/// last comment alone is, as such a line held.
fn unheard(
  now : Array[(Int32, String, String)],
  said : (Int32, String, String)?,
) -> (Array[(Int32, String, String)], Int32?) {
  match said {
    None =>
      (now, Some(now.get(0).map_or(0, c => if c.0 > 1 { c.0 - 1 } else { 0 })))
    Some((0, by, text)) => {
      let same = (c : (Int32, String, String)) => {
        c.1 == by &&
        (
          c.2 == text ||
          (c.2.strip_suffix(cut_mark) is Some(kept) && text.has_prefix(kept))
        )
      }
      match (now.search_by(same), now.get(0)) {
        (Some(i), _) => (now[i + 1:].to_owned(), Some(0))
        (None, Some((first, _, _))) if first > 1 =>
          (now, if first == 2 { Some(0) } else { None })
        (None, _) => (now.last().map_or([], c => [c]), Some(0))
      }
    }
    Some((last, _, _)) => {
      let after = now.filter(c => c.0 > last)
      (after, Some(after.get(0).map_or(0, c => c.0 - last - 1)))
    }
  }
}

///|
/// The text of linked evidence as `details` hold it: as `ToJson` keeps an
/// optional text, the text or it in an array.
fn linked_text(details : Json) -> String? {
  match property(details, "linked") {
    String(e) | Array([String(e)]) => Some(e)
    _ => None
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
    Some({ "independent_review": r, .. }) =>
      news.push(
        Review(
          review=label(r, "review"),
          hypothesis=label(r, "hypothesis"),
          experiment=label(r, "experiment"),
          falsifier=label(r, "falsifier"),
        ),
      )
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
  let installed = if self.awaited(tx, last).has_prefix("installed:") {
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
      .map(t => { ..t, comments: [], unshown: Some(0), cut: false, routine: 0, })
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
  .query("SELECT COALESCE(why,'') FROM enrollment WHERE id=?", [
    Text(self.plan.brief.id),
  ])
  .get(0)
  .bind(r => came_of(r.text(0)))
  .unwrap_or("")
}

///|
/// The update a delivered turn puts in its origin conversation, in the
/// owner's language (docs/adr/0016): what is new, in the context of the
/// last result where the conversation needs it, and the step or decision
/// it enables; the tracker grant when it changed since the last turn
/// delivered there, so a compacted conversation never acts on one it lost
/// or one it no longer holds; and, last and apart, the command that reads
/// the turn's details and says how to report. No rules, brief, inventory,
/// history, scheduler reason or token: those are the details' (`runner
/// turn`).
fn Turn::message(
  self : Turn,
  tx : @db.Tx,
  details~ : Map[String, Json],
  fresh~ : Bool,
  origin~ : Origin,
  grant~ : (Int32, String)?,
  retold~ : Bool,
  locator~ : String,
) -> String raise {
  let b = self.plan.brief
  let zh = chinese(b.words + b.outcome + b.next)
  let say = (en : String, cn : String) => if zh { cn } else { en }
  let said = (text : String) => sentence(zh, text)
  let quoted_ = (text : String) => quote(zh, text)
  // The last report applied: the work's latest result, and how it ended.
  let (last, outcome) = tx
    .query(
      "SELECT detail,outcome FROM attempts WHERE id=? AND detail IS NOT NULL AND outcome NOT IN ('reviewed','rejected') ORDER BY turn DESC LIMIT 1",
      [Text(b.id)],
    )
    .get(0)
    .map_or((None, ""), r => (Some(@json.parse(r.text(0))), r.text(1)))
  // What the last turn of this mandate delivered to a conversation showed,
  // and when; it was answered or not. A review's turn went to its
  // reviewer, never to the conversation.
  let previous = tx
    .query(
      "SELECT context,started,shown,answer IS NOT NULL FROM attempts WHERE id=? AND origin IS NOT NULL AND phase<>'review' AND turn<? ORDER BY turn DESC LIMIT 1",
      [Text(b.id), Int(self.number)],
    )
    .get(0)
    .map(r => {
      (
        if r.is_null(0) {
          Json::null()
        } else {
          @json.parse(r.text(0))
        },
        r.int64(1),
        if r.is_null(2) {
          None
        } else {
          Some(r.int(2))
        },
        r.int(3) == 1,
      )
    })
  // The linked evidence the conversation was last shown, among the last
  // few turns delivered.
  let mut shown = None
  for
    r in tx.query(
      "SELECT context FROM attempts WHERE id=? AND origin IS NOT NULL AND phase<>'review' AND turn<? AND context IS NOT NULL ORDER BY turn DESC LIMIT 5",
      [Text(b.id), Int(self.number)],
    ) {
    if shown is None {
      shown = linked_text(@json.parse(r.text(0)))
    }
  }
  // Whose turn this conversation saw last: another mandate's means it
  // comes back to this one.
  let other = tx
    .query(
      "SELECT a.id FROM attempts a JOIN origins s ON s.serial=a.origin WHERE s.block=? AND s.conversation=? AND a.phase<>'review' AND a.turn<? ORDER BY a.turn DESC LIMIT 1",
      [Text(origin.block), Text(origin.conversation), Int(self.number)],
    )
    .get(0)
    .map(r => r.text(0))
  // A conversation that has had updates already knows how they come.
  let told = other is Some(_)
  let other = other.map_or(false, last => last != b.id)
  let news = self.news(tx, details, fresh, shown, last)
  let steered = news.iter().any(n => n is Steered(_))
  let intro = match previous {
    _ if origin.turns == 0 => if last is None { First } else { Rebound }
    _ if steered => Continue
    None => Back
    Some((_, at, _, answered)) =>
      if other || !answered || @jobs.clock(tx) - at >= long_gap_ms {
        Back
      } else {
        Continue
      }
  }
  // The step the last update gave, and the step the agent last set: the
  // step now is either, unless the owner changed it since.
  let given = previous is Some((context, _, _, _)) &&
    property(property(context, "brief"), "next") is String(n) &&
    n == b.next
  let planned = last.map_or("", r => label(r, "next")) == b.next
  // The conversation goes on from an exchange that already said the step:
  // it is named again only where it must be.
  let heard = intro is Continue && (given || planned)
  // What the last report waited for. A step written while waiting that
  // names the version it waits for, said again once that came, would tell
  // the conversation to keep waiting for it (docs/adr/0017).
  let awaited = self.awaited(tx, last)
  let waiting = last is Some(r) && label(r, "status") != "ready"
  let version = awaited
    .rev_find(">")
    .map_or("", i => awaited[i + 1:].trim_start(chars="=").to_owned())
  let names_wait = version != "" && b.next.contains(version)
  let came = news.iter().any(n => n is Installed(_))
  let next = sentence(zh, b.next)
  let fact = last.map_or("", r => label(r, "fact"))
  let parts = []
  match intro {
    First | Rebound =>
      parts.push(
        say(
          "This conversation \{if told { "now also " } else { "" }}carries mandate \{b.id}: \{said(b.outcome)}",
          "这个对话\{if told { "也" } else { "" }}负责任务 \{b.id}：\{said(b.outcome)}",
        ) +
        (if told {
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
  // An exploration looks elsewhere: the last result is not said again.
  let exploring = self.plan.due_reason.has_prefix(exploration_why)
  if intro is (Rebound | Back) && fact != "" && !exploring {
    parts.push(
      say("The last result: \{said(fact)}", "最近的结果：\{said(fact)}"),
    )
  }
  // The step it enables, once, after the news.
  let mut then : String? = None
  for item in news {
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
      Review(review~, hypothesis~, experiment~, falsifier~) => {
        parts.push(
          say(
            "An independent review, from the evidence alone, doubts the current explanation: \{quoted_(review)}. Its alternative: \{quoted_(hypothesis)}. The test that tells them apart: \{quoted_(experiment)}; the alternative is wrong if \{quoted_(falsifier)}.",
            "一次只看证据的独立评审对现在的解释有疑问：\{quoted_(review)}。它的另一种解释：\{quoted_(hypothesis)}。能区分两者的实验：\{quoted_(experiment)}；若结果是\{quoted_(falsifier)}，这个解释就不成立。",
          ),
        )
        then = Some(
          say(
            "Run that test here before changing course, and say what it showed.",
            "先在这里做这个实验，再决定是否改方向，并说明结果。",
          ),
        )
      }
      // A step the owner kept is no change; one the last update gave and
      // the agent answered is not asked for again.
      Reported(f) => {
        let kept = planned && intro is Continue
        parts.push(
          say(
            "The owner reports \{quoted_(f)}\{if kept { "; the next step stands" } else { "" }}.",
            "对方补充了情况：\{quoted_(f)}\{if kept { "，下一步不变" } else { "" }}。",
          ),
        )
        then = if kept || (given && !planned) {
          None
        } else if planned {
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
          .take(3)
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
          // A comment that names the awaited version is someone's word
          // about it: the runner has not seen it, and says so.
          let unseen = awaited.has_prefix("installed:") &&
            version != "" &&
            topics
            .iter()
            .any(t => t.comments.iter().any(c => c.1.contains(version)))
          if unseen {
            parts.push(
              say(
                "That is someone's word: the runner has not yet seen \{wanted(zh, awaited)} on this host, so do not rely on it yet.",
                "这是留言里的说法：运行器还没在本机检测到 \{wanted(zh, awaited)}，先别当真。",
              ),
            )
          }
          // The step the conversation just heard is not handed back, nor
          // a generic one in its place; a step that names the version it
          // waits for is not put after "once it is here".
          if !heard {
            then = Some(
              if awaited.has_prefix("installed:") && waiting && names_wait {
                say("The plan stands: \{next}", "计划照旧：\{next}")
              } else if awaited.has_prefix("installed:") && waiting {
                say("Once it is here: \{next}", "装上之后：\{next}")
              } else if waiting {
                say(
                  "You were waiting for \{wanted(zh, awaited)}: if this is it, go on: \{next}",
                  "你在等\{wanted(zh, awaited)}：如果就是它，接着做：\{next}",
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
            "This host now has \{seen}: the \{wanted(zh, awaited)} you waited for is here.",
            "本机已装上 \{seen}，你在等的 \{wanted(zh, awaited)}到了。",
          ),
        )
        // A step written while it waited is never said as one to keep
        // waiting: it is quoted as written, the version it named met.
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
    }
  }
  // No news, an exploration: the lead the agent named, or, turned on by
  // the owner, where to look while the check waits (docs/adr/0020).
  if news.is_empty() && exploring {
    parts.push(
      // The specific investigation the agent named, said as it named it.
      if asked(tx, b.id, self.plan.due_reason, self.number) is Some(a) {
        // A question that asks for research, or the experiment research
        // proposed (docs/adr/0029).
        research_said(tx, b.id, self.plan.due_reason, a, zh)
      } else if lead_of(self.plan.due_reason) is Some(lead) {
        let why = lead_rationale(tx, b.id, lead)
        let because = if why == "" { "" } else { " " + said(why) }
        say(
          "Time to follow the lead you named, while nothing else is ready: \{said(lead)}\{because} If nothing turns up, say so in one sentence.",
          "眼下没有别的现成工作，去查你提到的线索：\{said(lead)}\{because} 没有发现就用一句话说明。",
        )
      } else if chosen_of(self.plan.due_reason) is Some(_) &&
        chosen_said(tx, b.id, zh) is Some(question) {
        // A question the mandate's own evidence grounds, chosen with no
        // model; the agent chooses how to look into it (docs/adr/0027).
        say(
          "While nothing else is ready, a question from this mandate's own evidence: \{question} Choose how to look into it; if nothing turns up, say so in one sentence.",
          "眼下没有别的现成工作，从这个任务自己的证据里挑出一个问题：\{question}怎么查由你决定；没有发现就用一句话说明。",
        )
      } else if measured_lead(tx, b.id, self.plan.due_reason, zh) is Some(lead) {
        // What the runner measured, not a question anyone named
        // (docs/adr/0026).
        say(
          "While nothing else is ready, a lead the runner measured: \{lead} If nothing turns up, say so in one sentence.",
          "眼下没有别的现成工作，运行器测到一条线索：\{lead}没有发现就用一句话说明。",
        )
      } else {
        let waits = match self.plan.await_named {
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
      },
    )
  } else if news.is_empty() {
    let failed = last.map_or("", r => label(r, "failed"))
    let timer = last.bind(r => {
      match property(r, "wake_seconds") {
        Number(s, ..) => Some(s.to_int64())
        _ => None
      }
    })
    match timer {
      Some(s) =>
        parts.push(
          say(
            "The check you set for \{spoken(zh, s)} later is due.",
            "你约在 \{spoken(zh, s)} 后的检查到了。",
          ),
        )
      None => ()
    }
    // The step the agent set after a failure is its recovery: said once,
    // with no second recovery before it.
    if failed != "" {
      then = Some(
        say(
          "The last step failed: \{clause(failed)}; now: \{next}",
          "上一步失败了：\{clause(failed)}，接下来：\{next}",
        ),
      )
    } else if outcome == "unchanged" && !waiting {
      // A wait that learned something is no attempt that changed nothing.
      if intro is Continue {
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
    } else if last is None {
      then = Some(say("Start with: \{next}", "先做：\{next}"))
    } else if timer is Some(_) {
      then = Some(say("Planned: \{next}", "计划是：\{next}"))
    } else {
      then = Some(say("Go on: \{next}", "接着：\{next}"))
    }
  }
  if then is Some(t) {
    parts.push(t)
  }
  // The tracker grant, when it changed since the last turn delivered there.
  let moved = match previous {
    None => grant is Some(_)
    Some((_, _, serial, _)) => serial != grant.map(g => g.0)
  }
  if moved {
    parts.push(
      match grant {
        Some((_, c)) =>
          say(
            "You may now ask for one write to \{c}'s tracker; the details say how.",
            "现在可以请求向 \{c} 的跟踪器写入一次，做法见细节。",
          )
        None =>
          say(
            "There is no tracker grant now: ask for no write.", "现在没有跟踪器授权，不要请求写入。",
          )
      },
    )
  }
  // A conversation an earlier turn told to take one read-only step hears,
  // once, that this no longer holds (docs/adr/0015).
  if retold {
    parts.push(
      say(
        "The read-only, no-side-effect step earlier turns asked for no longer holds: make the edits and checks this step needs here, under this project's own rules and the person's scope; the details give the rules.",
        "先前几轮要求的只读、无副作用的一步不再适用：按本项目自己的规则和对方给的范围，在这里做该做的修改和验证；详情里有规则。",
      ),
    )
  }
  parts.join(say(" ", "")) + "\n\n↳ " + locator
}

///|
/// `runner turn ID --turn N`: the details of a turn delivered to an
/// origin, as it was delivered: why it was due, the brief, new evidence,
/// anything it is told once, the rules, the grant it was shown and how to
/// report. With `issues`, the shown grant's checkout's last issues, read
/// now. Reads only: the turn's wake and pending were handed over as it
/// was delivered, whether this is read or not.
async fn details(
  store : @db.Store,
  id : String,
  turn : Int32,
  listing : Bool,
) -> @core.Answer {
  let found = store.read(tx => {
    tx
    .query(
      "SELECT a.outcome,a.context,(SELECT checkout FROM grants WHERE id=a.id AND serial=a.shown) FROM attempts a WHERE turn=? AND id=? AND context IS NOT NULL",
      [Int(turn), Text(id)],
    )
    .get(0)
    .map(r => {
      (r.text(0), r.text(1), if r.is_null(2) { None } else { Some(r.text(2)) })
    })
  })
  guard found is Some((outcome, context, checkout)) else {
    return @core.Answer::usage(
      "turn \{turn} of `\{id}` was never delivered to an origin",
    )
  }
  guard @json.parse(context) is Object(fields) else {
    return @core.Answer::usage("turn \{turn} of `\{id}` kept no details")
  }
  fields["runner"] = Json::string("turn")
  fields["outcome"] = Json::string(outcome)
  if listing {
    fields["issues"] = match checkout {
      None => Json::string("the turn was shown no tracker grant")
      Some(c) =>
        match issues(c) {
          None => Json::string("factorium could not list the issues of \{c}")
          Some(rows) => inventory(rows)
        }
    }
  }
  handoff(Json::object(fields))
}
