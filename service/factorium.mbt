///|
/// Only fixed CLI operations cross this boundary. Never echo subprocess diagnostics.
async fn factorium(
  args : Array[String],
  input? : String,
  meter? : Meter,
) -> Json {
  let began = @async.now()
  guard exec("factorium", args, timeout_ms=15000, input?) is Some(result) else {
    return Json::null()
  }
  let json = @json.parse(result.stdout_text()) catch {
    _ => return Json::null()
  }
  note(
    "factorium",
    args,
    input.unwrap_or(""),
    result.exit_code == 0,
    result.stdout_text(),
    @async.now() - began,
    meter?,
  )
  if result.exit_code == 0 || json is { "error": _, .. } {
    json
  } else {
    Json::null()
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
/// Read an untrimmed string or stringified number from JSON `j` at `k`.
/// Distinct from `field`, which trims report inputs and rejects numbers.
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
async fn refresh(p : Picture, tick : Bool, meter? : Meter) -> Unit {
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
      resolve(p, b.id, source, meter?=meter.map(m => m.for_mandate(Some(b.id))))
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
  meter? : Meter,
) -> Json {
  if self.cache.get(key) is Some(result) {
    return result
  }
  let result = factorium(args, meter?)
  self.cache[key] = result
  result
}

///|
/// Reads mandate `id`'s source and the repairs followed beside it, and
/// what each waits on, into `p`.
async fn resolve(
  p : Picture,
  id : String,
  source : String,
  meter? : Meter,
) -> Unit {
  let work = []
  let stages = Map([])
  let mut completion = None
  let stuck = Map([])
  if source.split_once(":") is Some(("goal", n)) {
    let goal = p.lookup(source, ["goal", "show", n.to_owned()], meter?)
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
    let unfinished = rows(goal, "done")
      .filter(r => property(r, "finished") is False)
      .map(reference)
    unfinished.sort()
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
      // Done is when verification becomes possible; done with members
      // closed without their work is trouble, which changes as each of
      // them is finished (docs/adr/0025).
      action=action_of(
        trouble?=match state {
          "dropped" => Some(state)
          "done" if !unfinished.is_empty() =>
            Some("done unfinished: " + unfinished.join(" "))
          _ => None
        },
        done=state == "done" && unfinished.is_empty(),
      ),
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
    let issue = p.lookup(link_id, ["issue", "show", repo, num], meter?)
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
      let link = wait_link(repo, label(wait, "on"))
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
    // What permits action, apart from progress a check cannot use yet
    // (docs/adr/0025): a worker's decision and the watch's notes are no
    // part of it, nor a wait met or a stage of a release.
    let asked = if ask {
      Some(fingerprint(label(row, "since") + " " + label(row, "why")))
    } else {
      None
    }
    let stuck_on = stuck.get(link_id).map(fingerprint)
    let trouble = if stage is ("unfinished" | "closed without landing") {
      Some(stage)
    } else {
      None
    }
    let done = stage is ("closed" | "finished in tracker")
    let unmet = waits
      .filter(w => property(w, "met") is Null)
      .map(w => (label(w, "on"), wait_link(repo, label(w, "on"))))
    let people = said
      .mapi((i, c) => (i + 1, label(c, "by"), label(c, "text")))
      .filter(c => !routine_author(c.1))
    let action = action_of(
      ask?=asked,
      stuck?=stuck_on,
      trouble?,
      blocked=unmet.map(w => w.0),
      people=people.map(c => c.2),
      done~,
    )
    let head = "\{link_id} \{stage} \{why} \{releases}".trim().to_owned()
    if p.recall(
        id,
        link_id,
        "\{link_id} \{stage} \{why}".trim().to_owned(),
        unmet,
        people,
        l => stages.contains(l),
      )
      is Some((same, known, heard)) {
      p.recalled[(id, link_id)] = action_of(
        ask?=asked.filter(_ => same),
        stuck?=stuck_on.filter(_ => same),
        trouble?=trouble.filter(_ => same),
        blocked=known.map(w => w.0),
        people=heard.map(c => c.2),
        done=same && done,
      )
    }
    p.add(
      id,
      link_id,
      rank,
      linked_line(id, head, said.map(c => (label(c, "by"), label(c, "text")))),
      detail,
      material~,
      action~,
      card?,
    )
  }
}

///|
/// The issue a wait `on` of an issue of checkout `repo` names: `#N` is
/// of `repo`, and a wait for its cut is for the issue.
fn wait_link(repo : String, on : String) -> String {
  let target = on.strip_suffix("@cut").unwrap_or(on[:]).to_owned()
  if target.has_prefix("#") {
    repo + target
  } else {
    target
  }
}

///|
/// Recalls what topic `link_id` of mandate `id` showed that permits action
/// at its last read, where the store kept no action of it, from what it
/// did keep, by code, never by judging what anyone wrote (docs/adr/0028):
/// whether its ask, stuck, trouble and done stand, which of `unmet` (its
/// waits not met now, each as declared and the issue it names) and of
/// `people` (the comments of people, each with its place among those its
/// line counts) were known. Its line of evidence begins `told` now.
///
/// - Read before, by a build that kept no action (a store from 0.1.20):
///   its last line of evidence says which waits it named and up to which
///   place it had heard; an ask, stuck or trouble stands if the line began
///   alike.
/// - Not read before, though the mandate was (a goal's new member, or work
///   a wait reaches): a wait on work the mandate followed or on a member of
///   its goal (`goal_member`) is the order the work was filed in, and a
///   person's comment its evidence already holds, by the same author in
///   the same words, is heard. Any other wait, comment, ask, stuck or
///   trouble is new: nothing proves it came with the filing.
///
/// Nothing is recalled where an action was kept, or where nothing was:
/// then the topic's first read is its baseline.
fn Picture::recall(
  self : Picture,
  id : String,
  link_id : String,
  told : String,
  unmet : Array[(String, String)],
  people : Array[(Int32, String, String)],
  goal_member : (String) -> Bool,
) -> (Bool, Array[(String, String)], Array[(Int32, String, String)])? {
  guard !(self.action.get(id).bind(a => a.get(link_id)) is Some(_)) &&
    self.material.get(id) is Some(kept) else {
    return None
  }
  let lines = self.evidence
    .get(id)
    .map_or([], e => e.split("\n").map(l => l.to_owned()).collect())
  let prefix = id + " " + link_id + " "
  let mut same = false
  let (known_waits, heard) = if kept.contains(link_id) {
    guard lines.search_by(l => l.has_prefix(prefix)) is Some(i) else {
      return None
    }
    let (head, tail) = split_evidence_line(id, lines[i])
    same = head == told || head.has_prefix(told + " ")
    let named = head.split(" ").drop(1).map(w => w.to_owned()).collect()
    let upto = comments_in(tail).fold(init=0, (m, c) => m.max(c.0))
    (unmet.filter(w => named.contains(w.0)), people.filter(c => c.0 <= upto))
  } else {
    let held = lines
      .filter(l => l.has_prefix(id + " "))
      .map(l => {
        let (_, tail) = split_evidence_line(id, l)
        comments_in(tail).map(c => (c.1, c.2))
      })
      .flatten()
    (
      unmet.filter(w => kept.contains(w.1) || goal_member(w.1)),
      people.filter(c => {
        held.contains(
          (c.1, c.2.replace_all(old="\n", new=" ").trim().to_owned()),
        )
      }),
    )
  }
  Some((same, known_waits, heard))
}

///|
/// What a linked topic shows that permits action (docs/adr/0025), in
/// typed facts the tracker gives, each a fingerprint or a name, never a
/// copy of what someone wrote: a request of the owner (`ask`), what keeps
/// it from moving (`stuck`), a closure without its work or a goal dropped
/// (`trouble`), the waits not met (`blocked`), how many comments people
/// made (`people`) and what they said (`heard`, of their texts `people`)
/// and whether it is done.
fn action_of(
  ask? : String,
  stuck? : String,
  trouble? : String,
  blocked~ : Array[String] = [],
  people~ : Array[String] = [],
  done~ : Bool,
) -> Json {
  let text = (s : String?) => s.map_or(Json::null(), Json::string)
  {
    "ask": text(ask),
    "stuck": text(stuck),
    "trouble": text(trouble),
    "blocked": ToJson::to_json(blocked),
    "people": Json::number(people.length().to_double()),
    "heard": if people.is_empty() {
      Json::null()
    } else {
      Json::string(fingerprint(people.join("\n")))
    },
    "done": Json::boolean(done),
  }
}

///|
/// Whether topic action `now` gained on `before` what permits action
/// (docs/adr/0025): a new ask, stuck or trouble, a wait not met before, a
/// person's new or changed word, or, unless `progress` is quiet, being
/// done. A
/// loss (a wait met, an ask answered) is progress, never a reason to
/// wake. `before` is null when nothing was kept: then everything shown
/// is new.
fn gained(before : Json, now : Json, progress~ : Bool) -> Bool {
  let count = (j : Json) => {
    if property(j, "people") is Number(n, ..) {
      n
    } else {
      0.0
    }
  }
  let new_ = (k : String) => {
    property(now, k) is String(_) && property(now, k) != property(before, k)
  }
  let kept = rows(before, "blocked")
  ["ask", "stuck", "trouble"].iter().any(new_) ||
  // A comment taken away is no word of anyone's.
  (new_("heard") && count(now) >= count(before)) ||
  rows(now, "blocked").iter().any(w => !kept.contains(w)) ||
  (
    progress &&
    property(now, "done") is True &&
    !(property(before, "done") is True)
  )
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
    let acted = p.action.get(b.id)
    let repairs = p.repairs.get(b.id).unwrap_or([])
    let source = p.sources.get(b.id).unwrap_or("")
    // While an installation is awaited, or its wake not yet delivered,
    // the work landing is no news: the installation wakes it
    // (docs/adr/0025).
    let installing = awaiting_installation(tx, b.id)
    let stamps = Map([])
    let materials = Map([])
    let actions = Map([])
    let changed = []
    let current = []
    for item in p.items {
      let m = item.mark
      if m.id != b.id || m.topic == "local" {
        continue
      }
      stamps[m.topic] = m.stamp
      materials[m.topic] = item.material
      actions[m.topic] = item.action
      let line = clip(item.text, line_room)
      // Progress wakes only where it is what the check waits for: a goal's
      // members are quiet, the goal done is not; a landing is quiet while
      // an installation is awaited (docs/adr/0025).
      let progress = !installing &&
        (!source.has_prefix("goal:") || m.topic == source)
      let kept_action = acted.bind(a => a.get(m.topic))
      let was = match kept_action {
        Some(a) => a
        None => p.recalled.get((b.id, m.topic)).unwrap_or(Json::null())
      }
      // Only what permits action is a change; a store from before kept no
      // material baseline, and its whole read stands in once (docs/adr/0014).
      let moved = match (before, previous) {
        // A repair's first read is its baseline: filing it, or work on it
        // under way, wakes nothing; only its closure does (docs/adr/0021).
        (Some(kept), _) if repairs.contains(m.topic) && !kept.contains(m.topic) =>
          p.closed.contains(m.topic) &&
          gained(Json::null(), item.action, progress~)
        (Some(kept), _) =>
          (
            kept.get(m.topic) != Some(item.material) ||
            (kept_action is Some(a) && a != item.action)
          ) &&
          gained(was, item.action, progress~)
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
    // While a wake waits for its turn, what woke it stays told though the
    // topic moved on: a risk never vanishes behind a later success. Its
    // state alone; its comments the current line holds (docs/adr/0025).
    let heads = [..changed, ..current].map(head_of)
    let pending = tx
      .query(
        "SELECT evidence FROM following WHERE id=? AND wake IS NOT NULL AND evidence IS NOT NULL",
        [Text(b.id)],
      )
      .get(0)
      .map_or([], r => {
        r
        .text(0)
        .split("\n")
        .map(l => head_of(l.to_owned()))
        .filter(h => h != "" && !heads.contains(h))
        .collect()
      })
    let evidence = String::from_iter(
      [..changed, ..pending, ..current].join("\n").iter().take(3600),
    )
    let wake = !changed.is_empty() &&
      b.status is ("ready" | "waiting" | "blocked") &&
      b.order == "validate" &&
      !tx.query("SELECT 1 FROM enrollment WHERE id=?", [Text(b.id)]).is_empty()
    tx.execute(
      "UPDATE following SET retry=0,observed=?,material=?,action=?,evidence=?,wake=CASE WHEN ? THEN ? ELSE wake END WHERE id=?",
      [
        Text(ToJson::to_json(stamps).stringify()),
        Text(ToJson::to_json(materials).stringify()),
        Text(ToJson::to_json(actions).stringify()),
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

///|
/// Whether mandate `id` awaits an installation, or the wake its
/// installation made is not yet delivered: no turn of it is out
/// (docs/adr/0025).
fn awaiting_installation(tx : @db.Tx, id : String) -> Bool raise {
  !tx
  .query(
    "SELECT 1 FROM enrollment WHERE id=? AND (awaits LIKE '\{installed_prefix}%' OR (awaits IS NULL AND phase='unblock' AND why LIKE ? AND NOT EXISTS (SELECT 1 FROM attempts WHERE id=? AND ended IS NULL)))",
    [Text(id), Text(await_came + "%"), Text(id)],
  )
  .is_empty()
}
