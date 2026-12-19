///|
/// Only fixed CLI operations cross this boundary. Never echo subprocess diagnostics.
async fn factorium(args : Array[String], input? : String) -> Json {
  @async.with_timeout(15000, () => {
    async fn run(stdin : @process.ProcessInput) -> @process.ProcessResult {
      @process.run("factorium", args, stdin~, stdout=Collect, stderr=Discard, accepted_exit_code=_ => {
        true
      })
    }
    let result = match input {
      None => run(Empty)
      Some(text) => {
        let mut sent = None
        @async.with_task_group(group => {
          let (reader, writer) = @process.write_to_process()
          defer reader.close()
          group.spawn_bg(() => {
            defer writer.close()
            writer.write(@utf8.encode(text))
          })
          sent = Some(run(Shared(reader)))
        })
        sent.unwrap()
      }
    }
    let json = @json.parse(result.stdout_text())
    if result.exit_code == 0 || json is { "error": _, .. } {
      json
    } else {
      Json::null()
    }
  }) catch {
    _ => Json::null()
  }
}

///|
fn positive(s : StringView) -> Bool {
  !s.is_empty() && s.iter().all(c => c >= '0' && c <= '9') && !s.has_prefix("0")
}

///|
fn token_char(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c is ('_' | '-')
}

///|
fn issue_ref(s : String) -> (String, String)? {
  guard s.split_once("#") is Some((repo, n)) &&
    positive(n) &&
    !repo.is_empty() &&
    !repo.has_prefix("-") &&
    repo.iter().all(c => token_char(c) || c == '.') else {
    return None
  }
  Some((repo.to_owned(), n.to_owned()))
}

///|
fn valid_source(s : String) -> Bool {
  s == "local" ||
  issue_ref(s) is Some(_) ||
  (s.split_once(":") is Some(("goal", n)) && positive(n))
}

///|
fn property(j : Json, k : String) -> Json {
  if j is Object(obj) {
    obj.get(k).unwrap_or(Json::null())
  } else {
    Json::null()
  }
}

///|
fn label(j : Json, k : String) -> String {
  match property(j, k) {
    String(s) => s
    Number(_, ..) as n => n.stringify()
    _ => ""
  }
}

///|
fn rows(j : Json, k : String) -> Array[Json] {
  if property(j, k) is Array(a) {
    a
  } else {
    []
  }
}

///|
/// Take the fence before resolving links. Current detail also repairs missing
/// events and changes with no event (for instance a slow landing becoming stuck).
fn Picture::due(self : Picture) -> Bool {
  self.checked < 0L || self.at - self.checked >= 900L || self.at < self.checked
}

///|
async fn checkpoint(p : Picture) -> Bool {
  let mut cursor = p.position
  for ;; {
    let args = match cursor {
      None => ["--limit", "0"]
      Some(pos) => ["--since", pos, "--limit", "500"]
    }
    match factorium(["changes", ..args]) {
      { "changes": Array(events), "cursor": String(next), .. } => {
        if events.length() >= 500 && cursor is Some(_) {
          cursor = None
          continue
        }
        p.position = Some(next)
        if cursor is None {
          return true
        }
        for id, source in p.sources {
          if source == "local" && !p.repairs.contains(id) {
            continue
          }
          guard p.observed.get(id) is Some(known) else { continue }
          if p.morning &&
            p.digest.contains(id) &&
            known.iter().any(pair => p.seen.get((id, pair.0)) != Some(pair.1)) {
            p.fetch.insert(id)
          }
          for event in events {
            let repo = label(event, "checkout")
            match label(event, "kind") {
              "goal" if source ==
                "goal:" + label(property(event, "data"), "goal") =>
                p.fetch.insert(id)
              "issue" if known.contains(reference(event)) => p.fetch.insert(id)
              "line" if known.keys().any(topic => topic.has_prefix(repo + "#")) =>
                p.fetch.insert(id)
              _ => ()
            }
          }
        }
        return p.due()
      }
      { "error": { "code": "bad_cursor", .. }, .. } if cursor is Some(_) =>
        cursor = None
      _ => {
        p.unavailable.push("changes")
        return true
      }
    }
  }
}

///|
async fn refresh(p : Picture, tick : Bool) -> Unit {
  let all = !tick ||
    (
      (p.sources.values().any(s => s != "local") || !p.repairs.is_empty()) &&
      checkpoint(p)
    )
  for b in p.briefs {
    let rank = if b.deadline is Some(_) || b.status == "expired" {
      1
    } else if b.status is ("blocked" | "waiting") {
      2
    } else {
      3
    }
    let due = b.deadline.map_or("", s => " due " + s)
    let result = b.findings.map_or("", f => {
      " " +
      label(ToJson::to_json(f), "fact") +
      " " +
      label(ToJson::to_json(f), "reference")
    })
    p.add(
      b.id,
      "local",
      rank,
      "\{b.status}\{due} r\{b.revision}\{result} Next: \{b.next}",
      b.show(),
    )
    if (all || p.fetch.contains(b.id)) &&
      p.sources.get(b.id) is Some(source) &&
      (source != "local" || p.repairs.contains(b.id)) {
      let before = p.unavailable.length()
      resolve(p, b.id, source)
      if p.unavailable.length() > before {
        p.partial.push(b.id)
      }
    }
  }
  p.items.sort_by((x, y) => x.rank.compare(y.rank))
}

///|
fn reference(row : Json) -> String {
  if row is { "issue": String(s), .. } {
    s
  } else {
    label(row, "checkout") + "#" + label(row, "number")
  }
}

///|
async fn Picture::lookup(
  self : Picture,
  key : String,
  args : Array[String],
) -> Json {
  if self.cache.get(key) is Some(result) {
    return result
  }
  let result = factorium(args)
  self.cache[key] = result
  result
}

///|
/// Reads mandate `id`'s source and the repairs followed beside it, and
/// what each waits on, into `p`.
async fn resolve(p : Picture, id : String, source : String) -> Unit {
  let work = []
  let stages = Map([])
  let mut completion = None
  let stuck = Map([])
  if source.split_once(":") is Some(("goal", n)) {
    let goal = p.lookup(source, ["goal", "show", n.to_owned()])
    guard goal is { "state": String(state), "of": Number(total, ..), .. } &&
      label(goal, "goal") == n.to_owned() else {
      p.unavailable.push(source)
      return
    }
    for k in ["asks", "waiting", "under_way", "done"] {
      for row in rows(goal, k) {
        let link_id = reference(row)
        work.push(link_id)
        stages[link_id] = (k, row)
      }
    }
    if stages.length() != total.to_int() {
      p.unavailable.push(source)
    }
    for row in rows(goal, "stuck") {
      stuck[reference(row)] = label(row, "why")
    }
    work.sort()
    let detail : Json = {
      "name": property(goal, "name"),
      "words": property(goal, "words"),
      "state": Json::string(state),
      "members": ToJson::to_json(work.copy()),
    }
    completion = if state == "done" {
      Some("goal-done:\{n}/\{total.to_int()}")
    } else {
      None
    }
    p.add(
      id,
      source,
      3,
      source + " " + state + " " + label(goal, "name"),
      detail,
      card?=completion,
    )
  } else if source != "local" {
    work.push(source)
  }
  work.push_iter(p.repairs.get(id).unwrap_or([]).iter())
  let visited = @set.Set([])
  for i = 0; i < work.length(); i = i + 1 {
    let link_id = work[i]
    if visited.contains(link_id) {
      continue
    }
    visited.insert(link_id)
    guard issue_ref(link_id) is Some((repo, num)) else {
      p.unavailable.push(link_id)
      continue
    }
    let issue = p.lookup(link_id, ["issue", "show", repo, num])
    guard issue
      is {
        "status": String(status),
        "waits": Array(waits),
        "comments": Array(comments),
        ..
      } &&
      reference(issue) == link_id else {
      p.unavailable.push(link_id)
      continue
    }
    for wait in waits {
      let on = label(wait, "on")
      let target = on.strip_suffix("@cut").unwrap_or(on[:]).to_owned()
      let link = if target.has_prefix("#") { repo + target } else { target }
      if issue_ref(link) is Some(_) {
        work.push(link)
      }
    }
    let (group, row) = stages.get(link_id).unwrap_or(("", Json::null()))
    let reason = label(issue, "reason")
    let stage = if group == "done" && property(row, "finished") is False {
      "unfinished"
    } else if group == "under_way" && label(row, "at") == "cut" {
      "awaiting cut"
    } else if status == "closed" &&
      group != "done" &&
      !reason.has_prefix("landed as ") {
      "closed without landing"
    } else if group == "done" && property(row, "finished") is True {
      "finished in tracker"
    } else {
      status
    }
    if status == "closed" {
      p.closed.insert(link_id)
    }
    let ask = status == "waiting_for_human" || group == "asks"
    let rank = if ask {
      0
    } else if stuck.contains(link_id) ||
      stage is ("unfinished" | "closed without landing") ||
      waits.iter().any(w => property(w, "met") is Null) {
      2
    } else {
      3
    }
    let detail : Json = {
      "stage": Json::string(stage),
      "title": property(issue, "title"),
      "reason": property(issue, "reason"),
      "waits": Json::array(waits),
      "stuck": ToJson::to_json(stuck.get(link_id)),
      "sees": property(row, "sees"),
      "comments": Json::array(comments),
      "why": property(row, "why"),
    }
    let releases = waits
      .map(w => label(w, "on") + " " + label(w, "met"))
      .join(" ")
    let said = comments.filter(material_comment)
    let card = if ask {
      Some("ask:" + link_id + "@" + label(row, "since"))
    } else if stuck.contains(link_id) && source.split_once(":") is Some((_, n)) {
      Some("goal-stuck:" + n.to_owned() + "@")
    } else if group == "done" && stage == "finished in tracker" {
      completion
    } else {
      None
    }
    let why = stuck
      .get(link_id)
      .unwrap_or(if ask { label(row, "why") } else { reason })
    // What can end or change a wait: churn among the statuses of work
    // under way, factorium's and workers' progress notes and echoes of our
    // own writes are no part of it (docs/adr/0014).
    let material : Json = {
      "stage": Json::string(if routine(stage) { "under way" } else { stage }),
      "reason": property(issue, "reason"),
      "waits": Json::array(
        waits.map(w => Json::array([property(w, "on"), property(w, "met")])),
      ),
      "stuck": ToJson::to_json(stuck.get(link_id)),
      "ask": if ask {
        property(row, "why")
      } else {
        Json::null()
      },
      "comments": Json::array(
        said.map(c => Json::array([property(c, "by"), property(c, "text")])),
      ),
    }
    let head = "\{link_id} \{stage} \{why} \{releases}".trim().to_owned()
    p.add(
      id,
      link_id,
      rank,
      linked_line(id, head, said.map(c => (label(c, "by"), label(c, "text")))),
      detail,
      material~,
      card?,
    )
  }
}

///|
/// The characters a topic's line of linked evidence keeps (`observe`).
let line_room = 600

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
    let note = " — #\{i + 1} \{by}: " + text.replace_all(old="\n", new=" ")
    let size = note.iter().count()
    if size <= left {
      kept.push(note)
      left -= size
    } else {
      // The newest is kept cut rather than dropped.
      let mark = cut_mark.iter().count()
      if kept.is_empty() && left > mark {
        kept.push(String::from_iter(note.iter().take(left - mark)) + cut_mark)
      }
      break
    }
  }
  kept.rev_in_place()
  kept.join("")
}

///|
/// What ends a comment `noted` kept cut: its tail is on the tracker only.
let cut_mark = "…[cut]"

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
/// factorium log (review-growth, landing notes), a worker's progress note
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
/// Commit evidence, wake and source cursor together. An acknowledgement can
/// never consume a wake. Failed links keep their fingerprints and retry
/// independently of the shared stream position, even on a quiet tick.
fn observe(tx : @db.Tx, p : Picture) -> Unit raise {
  guard tx.cursor() == p.cursor else { return }
  if p.position is Some(pos) && !p.unavailable.contains("changes") {
    let checked = if p.due() { p.at } else { p.checked }
    tx.execute("INSERT OR REPLACE INTO tracker VALUES(1,?,?)", [
      Text(pos),
      Int64(checked),
    ])
  }
  if p.cache.is_empty() {
    return
  }
  for b in p.briefs {
    if p.partial.contains(b.id) {
      // A link never read whole keeps no baseline (NULL), so its first
      // good read sets one and wakes nothing.
      tx.execute("UPDATE following SET retry=1 WHERE id=?", [Text(b.id)])
      continue
    }
    let previous = p.observed.get(b.id)
    let before = p.material.get(b.id)
    let repairs = p.repairs.get(b.id).unwrap_or([])
    let stamps = Map([])
    let materials = Map([])
    let changed = []
    let current = []
    for item in p.items {
      let m = item.mark
      if m.id != b.id || m.topic == "local" {
        continue
      }
      stamps[m.topic] = m.stamp
      materials[m.topic] = item.material
      let line = String::from_iter(item.text.iter().take(line_room))
      // Only what can end or change a wait is a change; a store from
      // before kept no material baseline, and its whole read stands in
      // once (docs/adr/0014).
      let moved = match (before, previous) {
        // A repair's first read is its baseline: filing it, or work on it
        // under way, wakes nothing; only its closure does (docs/adr/0021).
        (Some(kept), _) if repairs.contains(m.topic) && !kept.contains(m.topic) =>
          p.closed.contains(m.topic)
        (Some(kept), _) => kept.get(m.topic) != Some(item.material)
        (None, Some(old)) => old.get(m.topic) != Some(m.stamp)
        (None, None) => false
      }
      if moved {
        changed.push(line)
      } else {
        current.push(line)
      }
    }
    if stamps.is_empty() {
      continue
    }
    let evidence = String::from_iter(
      [..changed, ..current].join("\n").iter().take(3600),
    )
    let wake = !changed.is_empty() &&
      b.status is ("ready" | "waiting" | "blocked") &&
      b.order == "validate" &&
      !tx.query("SELECT 1 FROM enrollment WHERE id=?", [Text(b.id)]).is_empty()
    tx.execute(
      "UPDATE following SET retry=0,observed=?,material=?,evidence=?,wake=CASE WHEN ? THEN ? ELSE wake END WHERE id=?",
      [
        Text(ToJson::to_json(stamps).stringify()),
        Text(ToJson::to_json(materials).stringify()),
        Text(evidence),
        Int(if wake { 1 } else { 0 }),
        Int64(@jobs.clock(tx)),
        Text(b.id),
      ],
    )
    // A repair read closed twice alike, with no wake left to take, has
    // said what it can: it is followed no more. Its closure stays in the
    // evidence until the turn it woke has read it.
    for r in repairs {
      if p.closed.contains(r) &&
        before is Some(kept) &&
        kept.get(r) is Some(was) &&
        materials.get(r) == Some(was) {
        tx.execute(
          "UPDATE actions SET followed=0 WHERE id=? AND followed=1 AND checkout||'#'||issue=? AND NOT EXISTS (SELECT 1 FROM following WHERE id=? AND wake IS NOT NULL)",
          [Text(b.id), Text(r), Text(b.id)],
        )
      }
    }
    if wake {
      tx.change(
        kind="linked",
        id=b.id,
        from=None,
        to=Some(ToJson::to_json(stamps)),
      )
    }
  }
}
