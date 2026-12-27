///|
/// The characters a topic's line of linked evidence keeps (`observe`).
let line_room = 600

///|
/// The characters linked evidence stays under (`within_room`). A build
/// before it cut the text at this many, wherever that fell, so a text this
/// long may end in a fragment (`whole_lines`).
let evidence_room = 3600

///|
/// What begins the last line of linked evidence that leaves topics out.
let omitted_mark = "…[left out here, in whole or in part: "

///|
/// Linked evidence within its room: of `topics`, each with its lines, the
/// newest last, whole lines alone, the first topics before the rest. A
/// topic too long for the room left loses its oldest lines, and one whose
/// newest does not fit is left out; a last line names both.
fn within_room(topics : Map[String, Array[String]]) -> String {
  let all = topics.values().collect().flatten().join("\n")
  if all.iter().count() < evidence_room {
    return all
  }
  let route = "; `moontractor briefing show` reads current evidence]"
  let names_room = 200
  let mut room = evidence_room -
    1 -
    (omitted_mark + route).iter().count() -
    names_room
  let kept = []
  let omitted = []
  for name, lines in topics {
    let fit = []
    for l in lines.rev() {
      let size = l.iter().count() + 1
      if size > room {
        omitted.push(name)
        break
      }
      fit.push(l)
      room -= size
    }
    kept.push_iter(fit.rev().iter())
  }
  // As many names as fit, and how many more there are.
  let mut names = ""
  for i, name in omitted {
    let next = if i == 0 { name } else { names + ", " + name }
    if next.iter().count() > names_room - 20 {
      names = "\{names} and \{omitted.length() - i} more"
      break
    }
    names = next
  }
  kept.push(omitted_mark + names + route)
  kept.join("\n")
}

///|
/// The lines of linked evidence that are whole, and whether they are all it
/// had to show: not where topics were left out (`within_room`) or an older
/// build cut the text (`evidence_room`). Its last line is then a fragment
/// unless its comments had begun, which its whole state comes before.
fn whole_lines(text : String) -> (Array[String], Bool) {
  let lines = text
    .split("\n")
    .map(l => l.to_owned())
    .filter(l => !l.trim().is_empty())
    .collect()
  let cut = text.iter().count() >= evidence_room
  match lines.last() {
    Some(l) if l.has_prefix(omitted_mark) || (cut && !l.contains(" — ")) => {
      lines.pop() |> ignore
      (lines, false)
    }
    _ => (lines, !cut)
  }
}

///|
/// What ends a comment `noted` kept cut: its tail is on the tracker, and
/// in the store while it is an open request.
let cut_mark = "…[cut]"

///|
/// A topic's line of linked evidence: its `head`, then the last words on
/// it (`noted`) in the room `line_room` leaves after the head and the
/// mandate `id`, which `Picture::add` puts before it with a space.
fn linked_line(
  id : String,
  head : String,
  said : Array[(String, String)],
) -> String {
  head + noted(said, line_room - id.iter().count() - 1 - head.iter().count())
}

///|
/// Comment `text` of `by`, at `place`, whole, as a topic's line of linked
/// evidence gives it.
fn whole_note(place : Int32, by : String, text : String) -> String {
  " — #\{place} \{by}: " + text.replace_all(old="\n", new=" ")
}

///|
/// The last words of people, the watch or a worker's decision on a topic,
/// as its line of linked evidence ends: the newest three that fit in
/// `room` characters, oldest first, each ` — #N by: text` on one line,
/// N its place among all of them. What someone said, never what the
/// runner saw; by N a reader tells which it has heard and how many it
/// was not shown (`comments_in`). The newest, when it alone does not
/// fit, is kept cut and marked so (`cut_mark`), never with an ellipsis its
/// author may have written.
fn noted(said : Array[(String, String)], room : Int32) -> String {
  let kept = []
  let mut left = room
  for i = said.length() - 1; i >= 0 && kept.length() < 3; i = i - 1 {
    let (by, text) = said[i]
    let note = whole_note(i + 1, by, text)
    let size = note.iter().count()
    if size <= left {
      kept.push(note)
      left -= size
    } else {
      // The newest is kept cut rather than dropped.
      let mark = cut_mark.iter().count()
      if kept.is_empty() && left > mark {
        kept.push(clip(note, left - mark) + cut_mark)
      }
      break
    }
  }
  kept.rev_in_place()
  kept.join("")
}

///|
/// A line of linked evidence without the comments it ends with
/// (`linked_line`).
fn head_of(line : String) -> String {
  line.split_once(" — ").map_or(line, h => h.0.to_owned())
}

///|
/// Split a stored line of linked evidence for mandate `id` into its
/// topic head (without the leading `id `) and its comment tail.
fn split_evidence_line(id : String, text : String) -> (String, String) {
  let l = text.trim()
  let l = l.strip_prefix(id + " ").unwrap_or(l)
  match l.split_once(" — ") {
    Some((head, tail)) => (head.to_owned(), tail.to_owned())
    None => (l.to_owned(), "")
  }
}

///|
/// The comments a line of linked evidence ends with (`noted`), each with
/// its place, `by` and `text`, in order: from `tail`, what follows the
/// line's first ` — `. A line written before places were kept holds the
/// last comment alone, at place 0.
fn comments_in(tail : String) -> Array[(Int32, String, String)] {
  let out : Array[(Int32, String, String)] = []
  for part in tail.split(" — ") {
    let numbered = part
      .strip_prefix("#")
      .bind(rest => rest.split_once(" "))
      .bind(ns => {
        let place = @string.parse_int(ns.0) catch { _ => -1 }
        ns.1
        .split_once(": ")
        .filter(_ => place > 0)
        .map(bt => (place, bt.0.to_owned(), bt.1.trim().to_owned()))
      })
    match (numbered, out.last()) {
      (Some(c), _) => out.push(c)
      // A text that itself holds ` — `.
      (None, Some((place, by, text))) =>
        out[out.length() - 1] = (place, by, text + " — " + part.to_owned())
      (None, None) =>
        match part.split_once(": ") {
          Some((by, text)) =>
            out.push((0, by.to_owned(), text.trim().to_owned()))
          None => ()
        }
    }
  }
  out
}

///|
/// Whether an issue's stage is only work under way: a move among them is
/// churn, never a reason to wake (docs/adr/0014).
fn routine(stage : String) -> Bool {
  stage is ("ready" | "working" | "landing" | "parked")
}

///|
/// Whether a comment can matter to a mandate waiting on its issue: one a
/// person or the watch made, or a worker's decision for the owner. A
/// tracker log (review-growth, landing notes), a worker's progress note
/// and the echo of a write of our own are not (docs/adr/0014).
fn material_comment(c : Json) -> Bool {
  let by = label(c, "by")
  let text = label(c, "text")
  !text.contains("moontractor-action:") &&
  !text.has_prefix("Evidence from the moontractor runner") &&
  by != "factorium" &&
  (!by.has_prefix("worker") || !(property(c, "decided") is Null))
}

///|
/// Whether one of `conversations`, each an engine and its id, wrote comment
/// `c`, by who the tracker says did, never by its words or its time. One
/// that names no conversation is a person's (docs/adr/0086).
fn written_by(c : Json, conversations : Array[(String, String)]) -> Bool {
  property(c, "conversation")
  is { "engine": String(engine), "id": String(id), .. } &&
  conversations.contains((engine, id))
}

///|
/// An issue's comments after those the tracker wrote as it was filed: the
/// filer's reasons `issue add --distinct-from` and `--apart` keep, by
/// owner, before anyone else wrote. Part of the filing, never anyone's
/// word: the origin filing an issue in its turn is no news to it
/// (docs/adr/0034).
fn after_filing(comments : Array[Json]) -> Array[Json] {
  let filing = (c : Json) => {
    label(c, "by") == "owner" && filing_note(label(c, "text"))
  }
  let mut i = 0
  while i < comments.length() && filing(comments[i]) {
    i += 1
  }
  comments[i:].to_owned()
}

///|
/// Whether `text` is whole in a form the earlier tracker used for the
/// notes it keeps: a line `distinct from <checkout>#N: <why>` for each issue
/// named, or `apart from what it waits for, <reason>: <sentence>`. A request
/// that only starts like one is none.
fn filing_note(text : String) -> Bool {
  let reason_after = (s : StringView, named : (String) -> Bool) => {
    s.split_once(": ") is Some((what, why)) &&
    named(what.to_owned()) &&
    !why.trim().is_empty()
  }
  match text.strip_prefix("apart from what it waits for, ") {
    Some(rest) =>
      reason_after(rest, what => what is ("parallel" | "sooner" | "must"))
    None =>
      text
      .split("\n")
      .all(l => {
        l.strip_prefix("distinct from ") is Some(rest) &&
        reason_after(rest, what => issue_ref(what) is Some(_))
      })
  }
}

///|
/// Whether a comment's author `by` writes only routine notes for a mandate
/// waiting on its issue: a worker, its decisions among them, or the watch
/// (docs/adr/0025).
fn routine_author(by : String) -> Bool {
  by.has_prefix("worker") || by == "watch"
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
/// A followed topic that moved since the conversation's last update: its
/// state, when it moved past churn, the comments it has not heard, in
/// order, by their authors, how many more it was not shown (`None` when
/// some may be and how many is not known), and whether the last was cut
/// short (`cut_mark`). Someone's word, never what the runner saw.
priv struct Moved {
  link : String
  state : String?
  comments : Array[(String, String)]
  /// The place of each of `comments` (`noted`).
  places : Array[Int32]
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
  let (head, tail) = split_evidence_line(id, text)
  let comments = if tail == "" { [] } else { comments_in(tail) }
  match head.split_once(" ") {
    Some((link, state)) =>
      (link.to_owned(), line(state.to_owned(), 200), comments)
    None => (head, "", comments)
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
/// whole lines the conversation was last shown (`Turn::last_shown`), did
/// not, topic by topic, wherever it is in the text. Every topic when nothing was shown before.
fn moved(id : String, now : String, before : String?) -> Array[Moved] {
  let shown : Map[String, (String, (Int32, String, String)?)] = Map([])
  for l in before.map_or([], b => b.split("\n").collect()) {
    let (link, state, comments) = topic(id, l.to_owned())
    shown[link] = (state, comments.last())
  }
  let out = []
  for l in whole_lines(now).0 {
    let (link, state, comments) = topic(id, l)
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
    let told = heard.filter(c => !routine_author(c.1))
    let places = told.map(c => c.0)
    let comments = told.map(c => (c.1, c.2))
    let routine = heard.length() - comments.length()
    let mut cut = false
    if comments.last() is Some((by, text)) &&
      text.strip_suffix(cut_mark) is Some(kept) {
      comments[comments.length() - 1] = (by, kept.to_owned())
      cut = true
    }
    if state is Some(_) || !comments.is_empty() {
      out.push({ link, state, comments, places, unshown, cut, routine, })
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
/// last comment alone is, as such a line held. When the place of `said`
/// holds other words and a later one its own, comments an earlier build
/// left out are read before it: they are new, and it is not
/// (docs/adr/0034).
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
    Some((last, by, text)) => {
      let bare = text.strip_suffix(cut_mark).unwrap_or(text)
      let same = (c : (Int32, String, String)) => {
        c.1 == by &&
        (c.2 == text || (bare.length() < text.length() && c.2.has_prefix(bare)))
      }
      let back = match now.iter().find_first(c => c.0 == last) {
        Some(c) if !same(c) =>
          now
          .iter()
          .find_first(c => c.0 > last && same(c))
          .map_or(0, c => c.0 - last)
        _ => 0
      }
      let fresh = now.filter(c => c.0 <= back || c.0 > last + back)
      let unshown = if back > 0 {
        back.min(now[0].0 - 1)
      } else {
        fresh.get(0).map_or(0, c => c.0 - last - 1)
      }
      (fresh, Some(unshown))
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
