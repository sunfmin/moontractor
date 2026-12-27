///|
/// Take the fence before resolving links. Current detail also repairs missing
/// events and changes with no event (for instance a slow landing becoming stuck).
fn Picture::due(self : Picture) -> Bool {
  self.checked < 0L || self.at - self.checked >= 900L || self.at < self.checked
}

///|
async fn replay_checkpoint(p : Picture) -> Bool {
  let mut cursor = p.position
  for ;; {
    let args = match cursor {
      None => ["--limit", "0"]
      Some(pos) => ["--since", pos, "--limit", "500"]
    }
    match replay_tracker(["changes", ..args]) {
      { "changes": Array(events), "cursor": String(next), .. } => {
        if events.length() >= 500 && cursor is Some(_) {
          cursor = None
          continue
        }
        p.position = Some(next)
        if cursor is None {
          return true
        }
        for event in events {
          p.stirred.insert(reference(event))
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
              // A worker stopped at its limit changes no issue.
              "worker" if label(event, "event") == "WorkerLimited" &&
                known.contains(reference(event)) => p.fetch.insert(id)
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
    (if p.slot == 1 {
      (p.sources.values().any(s => s != "local") || !p.repairs.is_empty()) &&
      replay_checkpoint(p)
    } else {
      p.sources.values().any(s => crew_title(s) is Some(_)) &&
      crew_checkpoint(p)
    })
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
      valid_source(source) &&
      (source != "local" || p.repairs.contains(b.id)) {
      let before = p.unavailable.length()
      let for_link = meter.map(m => m.for_mandate(Some(b.id)))
      if crew_title(source) is Some(title) {
        read_crew(p, b.id, source, title, meter?=for_link)
      } else if p.slot == 1 {
        resolve(p, b.id, source, meter?=for_link)
      } else {
        p.unavailable.push(source)
      }
      if p.unavailable.length() > before {
        p.partial.push(b.id)
      }
    }
  }
  p.items.sort_by((x, y) => x.rank.compare(y.rank))
}

///|
/// The checkouts of the members of `goal`, as Factorium answers it, apart by
/// a space: context a mandate that follows it holds, which a wait never is
/// (docs/adr/0081). None for an issue.
fn member_checkouts(goal : Json) -> String {
  let found = []
  for k in ["asks", "waiting", "under_way", "done"] {
    for row in rows(goal, k) {
      if issue_ref(reference(row)) is Some((repo, _)) && !found.contains(repo) {
        found.push(repo)
      }
    }
  }
  found.sort()
  found.join(" ")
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
  let result = replay_tracker(args, meter?)
  self.cache[key] = result
  result
}

///|
/// Reads mandate `id`'s source, the repairs followed beside it and the
/// issues its next step names, and what each waits on, into `p`.
async fn resolve(
  p : Picture,
  id : String,
  source : String,
  meter? : Meter,
) -> Unit {
  // What an issue's worker does now; none, and the issue unavailable, when
  // it cannot be read.
  let doing_of = async fn(link_id : String, repo : String, num : String) {
    let now = p.lookup(
      link_id + " --brief",
      ["issue", "show", repo, num, "--brief"],
      meter?,
    )
    guard now is { "status": String(_), .. } else {
      p.unavailable.push(link_id)
      return None
    }
    Some(property(now, "doing"))
  }
  let work = []
  let stages = Map([])
  let mut completion = None
  let stuck = Map([])
  let causes = Map([])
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
      causes[reference(row)] = property(row, "cause")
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
  for link in p.bears.get(id).map_or([], b => b.named) {
    if !work.contains(link) {
      work.push(link)
      p.ties[(id, link)] = Named
    }
  }
  let direct = work.length()
  let visited = @set.Set([])
  for i = 0; i < work.length(); i = i + 1 {
    let link_id = work[i]
    if visited.contains(link_id) {
      continue
    }
    visited.insert(link_id)
    if i >= direct {
      p.ties[(id, link_id)] = Waited
    }
    guard issue_ref(link_id) is Some((repo, num)) else {
      p.unavailable.push(link_id)
      continue
    }
    let issue = p.lookup(link_id, ["issue", "show", repo, num], meter?)
    // Words that only look like an issue's name hold nothing up.
    if p.ties.get((id, link_id)) is Some(Named) &&
      label(property(issue, "error"), "code") == "no_issue" {
      continue
    }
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
      !reason.has_prefix(landed_as) {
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
    let own = p.origins.get(id).unwrap_or([])
    let said = after_filing(comments).filter(c => {
      material_comment(c) && !written_by(c, own)
    })
    let card = if ask {
      Some("ask:" + link_id + "@" + label(row, "since"))
    } else if stuck.contains(link_id) && source.split_once(":") is Some((_, n)) {
      Some("goal-stuck:" + n.to_owned() + "@")
    } else if group == "done" && stage == "finished in tracker" {
      completion
    } else {
      None
    }
    // Parked with nothing left to wait for on the tracker, by an issue the
    // next step waits for: whether its worker still goes on, and why not
    // (docs/adr/0086).
    let mut halted = None
    if status == "parked" &&
      !waits.iter().any(w => property(w, "met") is Null) &&
      p.bears.get(id).map_or(false, b => b.on(link_id, label(issue, "title"))) {
      guard doing_of(link_id, repo, num) is Some(doing) else { continue }
      if doing is { "status": "waiting", .. } {
        halted = Some(label(doing, "why"))
      }
    }
    let stuck_on = match (stuck.get(link_id), causes.get(link_id)) {
      // Its minutes grow at each read, so it is known by its worker's start
      // and, landing, that landing's (docs/adr/0089).
      (Some(_), Some({ "long": _, .. })) => {
        guard doing_of(link_id, repo, num) is Some(doing) else { continue }
        let known = long_stuck(label(row, "since"), doing)
        p.carry_stuck(id, link_id, known)
        Some(known)
      }
      (said, _) => said.map(fingerprint)
    }
    let why = stuck
      .get(link_id)
      .unwrap_or(if ask { label(row, "why") } else { halted.unwrap_or(reason) })
    // What can end or change a wait: churn among the statuses of work
    // under way, factorium's and workers' progress notes and echoes of our
    // own writes are no part of it (docs/adr/0014).
    let material : Json = {
      "stage": Json::string(if routine(stage) { "under way" } else { stage }),
      "reason": property(issue, "reason"),
      "waits": Json::array(
        waits.map(w => Json::array([property(w, "on"), property(w, "met")])),
      ),
      "stuck": ToJson::to_json(stuck_on),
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
    let trouble = if stage is ("unfinished" | "closed without landing") {
      Some(stage)
    } else {
      None
    }
    // Work is done as it lands, its cut still to come (docs/adr/0036).
    let done = stage is ("closed" | "finished in tracker") ||
      (stage == "awaiting cut" && status == "closed")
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
      halted?=halted.map(fingerprint),
      blocked=unmet.map(w => w.0),
      people=people.map(c => c.2),
      done~,
    )
    let head = "\{link_id} \{stage} \{why} \{releases}".trim().to_owned()
    let recalled = p.recall(
      id,
      link_id,
      "\{link_id} \{stage} \{why}".trim().to_owned(),
      unmet,
      people,
      l => stages.contains(l),
    )
    // What people wrote since the last read (docs/adr/0060).
    p.asked[(id, link_id)] = match
      (p.action.get(id).bind(a => a.get(link_id)), recalled) {
      (Some(was), _) => since_kept(was, action, people)
      (None, Some((_, _, heard))) => people.filter(c => !heard.contains(c))
      _ => []
    }
    if recalled is Some((same, known, heard)) {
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
/// What an issue stuck by how long it is under way is known by: when its
/// worker started (`since`) and, where `doing` (`issue show --brief`) says it
/// lands, when that landing did. Its other stages come and go within the same
/// work, so their starts are no part of it.
fn long_stuck(since : String, doing : Json) -> String {
  let landing = if label(doing, "status") == "landing" {
    label(doing, "since")
  } else {
    ""
  }
  "long:\{since}:\{landing}"
}

///|
/// Takes over, as `known`, a long stuck of topic `link_id` that a build from
/// before docs/adr/0089 kept as its sentence's fingerprint, so that the
/// upgrade tells it no second time: the sentence is found in mandate `id`'s
/// evidence and is the one kept if its fingerprint is.
fn Picture::carry_stuck(
  self : Picture,
  id : String,
  link_id : String,
  known : String,
) -> Unit {
  guard self.action.get(id).bind(a => a.get(link_id)) is Some(Object(kept)) &&
    kept.get("stuck") is Some(String(before)) else {
    return
  }
  let prefix = id + " " + link_id + " "
  for l in self.evidence.get(id).unwrap_or("").split("\n") {
    if l.has_prefix(prefix) &&
      l.split_once("under way ") is Some((_, rest)) &&
      rest.split_once(" min at most)") is Some((said, _)) &&
      fingerprint("under way \{said} min at most)") == before {
      kept["stuck"] = Json::string(known)
      return
    }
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
/// (`trouble`), its worker stopped with nobody going on (`halted`), the
/// waits not met (`blocked`), how many comments people made (`people`) and
/// what they said (`heard`, of their texts `people`) and whether it is done.
fn action_of(
  ask? : String,
  stuck? : String,
  trouble? : String,
  halted? : String,
  blocked~ : Array[String] = [],
  people~ : Array[String] = [],
  done~ : Bool,
) -> Json {
  let text = (s : String?) => s.map_or(Json::null(), Json::string)
  {
    "ask": text(ask),
    "stuck": text(stuck),
    "trouble": text(trouble),
    "halted": text(halted),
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
/// Whether part `k` of topic action `now` is there and not as in `before`.
fn part_changed(before : Json, now : Json, k : String) -> Bool {
  property(now, k) is String(_) && property(now, k) != property(before, k)
}

///|
/// Whether topic action `now` gained on `before` an ask or a person's new or
/// changed word: at once, whatever the mandate waits for.
fn spoken_to(before : Json, now : Json) -> Bool {
  let count = (j : Json) => {
    if property(j, "people") is Number(n, ..) {
      n
    } else {
      0.0
    }
  }
  part_changed(before, now, "ask") ||
  // A comment taken away is no word of anyone's.
  (part_changed(before, now, "heard") && count(now) >= count(before))
}

///|
/// Whether topic action `now` stopped since `before`: a new stuck, trouble or
/// halt.
fn newly_stopped(before : Json, now : Json) -> Bool {
  ["stuck", "trouble"].iter().any(k => part_changed(before, now, k)) ||
  // Stopped still, for another reason or by another limit, is no news.
  (
    property(now, "halted") is String(_) &&
    !(property(before, "halted") is String(_))
  )
}

///|
/// Whether topic action `now` gained on `before` what permits action
/// (docs/adr/0025): a new ask, stuck, trouble or stop, a wait not met
/// before, a person's new or changed word, or, unless `progress` is quiet,
/// being done. A loss (a wait met, an ask answered) is progress, never a
/// reason to wake. `before` is null when nothing was kept: then everything shown
/// is new.
fn gained(before : Json, now : Json, progress~ : Bool) -> Bool {
  let kept = rows(before, "blocked")
  spoken_to(before, now) ||
  part_changed(before, now, "report") ||
  newly_stopped(before, now) ||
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
    tx.execute("INSERT OR REPLACE INTO tracker VALUES(?,?,?)", [
      Int(p.slot),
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
    let kept_back = []
    let current = []
    let active = b.status is ("ready" | "waiting" | "blocked") &&
      b.order == "validate"
    let waiting_told = gathered(tx, b.id).0.map(g => g.link)
    for item in p.items {
      let m = item.mark
      if m.id != b.id || m.topic == "local" {
        continue
      }
      stamps[m.topic] = m.stamp
      materials[m.topic] = item.material
      actions[m.topic] = item.action
      let line = clip(item.text, line_room)
      // Progress wakes only where it is what the check waits for: beside a
      // goal, work only a wait reaches is quiet; a landing is quiet while
      // an installation is awaited (docs/adr/0025, 0036).
      let tie = p.ties.get((b.id, m.topic))
      let progress = !installing &&
        !(source.has_prefix("goal:") && tie is Some(Waited))
      let kept_action = acted.bind(a => a.get(m.topic))
      let was = match kept_action {
        Some(a) => a
        None => p.recalled.get((b.id, m.topic)).unwrap_or(Json::null())
      }
      // A repair's first read is its baseline: filing it, or work on it
      // under way, wakes nothing; only its closure does (docs/adr/0021).
      // So is a named issue's, whose closure is news only if it came
      // since the last pass (docs/adr/0036).
      let first = before is Some(kept) &&
        (repairs.contains(m.topic) || tie is Some(Named)) &&
        !kept.contains(m.topic)
      if !first && p.asked.get((b.id, m.topic)) is Some(asked) {
        keep_requests(tx, b.id, m.topic, asked)
      }
      // Only what permits action is a change; a store from before kept no
      // material baseline, and its whole read stands in once (docs/adr/0014).
      let moved = match (before, previous) {
        _ if first =>
          (
            p.closed.contains(m.topic) &&
            (repairs.contains(m.topic) || p.stirred.contains(m.topic)) &&
            gained(Json::null(), item.action, progress~)
          ) ||
          property(item.action, "halted") is String(_)
        (Some(kept), _) =>
          (
            kept.get(m.topic) != Some(item.material) ||
            (kept_action is Some(a) && a != item.action)
          ) &&
          gained(was, item.action, progress~)
        (None, Some(old)) => old.get(m.topic) != Some(m.stamp)
        (None, None) => false
      }
      // At once, what bears on the next step: the source itself, a repair,
      // what it waits for, and a person's word or an ask on any. The rest
      // is told together (docs/adr/0086).
      let title = label(item.detail, "title")
      let at_once = crew_title(source) is Some(_) ||
        m.topic == source ||
        repairs.contains(m.topic) ||
        before is None ||
        spoken_to(was, item.action) ||
        p.bears.get(b.id).map_or(false, w => w.on(m.topic, title))
      if moved && at_once {
        changed.push(line)
        ungather(tx, b.id, topic=m.topic)
        if newly_stopped(was, item.action) {
          stopped_now(tx, b.id)
        }
      } else if moved && active {
        kept_back.push(line)
        gather(tx, b.id, {
          link: m.topic,
          title,
          state: topic(b.id, head_of(line)).1,
        })
      } else if waiting_told.contains(m.topic) {
        kept_back.push(line)
      } else {
        current.push(line)
      }
      // Its landing, against a read that showed it not done: what a
      // reconsideration rests on (docs/adr/0044), woken or not.
      if kept_action is Some(a) &&
        !(property(a, "done") is True) &&
        property(item.action, "done") is True &&
        label(item.detail, "reason") is reason &&
        reason.has_prefix(landed_as) &&
        reason[landed_as.length():].trim().to_owned() is sha &&
        sha != "" {
        keep_landing(tx, b.id, m.topic, sha, @jobs.clock(tx))
      }
    }
    if stamps.is_empty() {
      continue
    }
    // While a wake waits for its turn, what woke it stays told though the
    // topic moved on: a risk never vanishes behind a later success. Its
    // state alone; its comments the current line holds (docs/adr/0025). Its
    // topics keep their place ahead of the rest, so that the room never
    // leaves out what woke it for what did not (docs/adr/0058).
    let waiting = tx
      .query(
        "SELECT evidence FROM following WHERE id=? AND wake IS NOT NULL AND evidence IS NOT NULL",
        [Text(b.id)],
      )
      .get(0)
      .map_or([], r => whole_lines(r.text(0)).0)
    let now = [..changed, ..kept_back, ..current]
    let heads = now.map(head_of)
    let topics : Map[String, Array[String]] = Map([])
    for l in [..changed, ..waiting, ..kept_back, ..current] {
      topics[topic(b.id, l).0] = []
    }
    for l in [..waiting.map(head_of).filter(h => !heads.contains(h)), ..now] {
      topics[topic(b.id, l).0].push(l)
    }
    let evidence = within_room(topics)
    let wake = !changed.is_empty() &&
      active &&
      !tx.query("SELECT 1 FROM enrollment WHERE id=?", [Text(b.id)]).is_empty()
    // Read whole again: what was selected without it is selected for now.
    let passed_over = !tx
      .query(
        "SELECT 1 FROM following f JOIN enrollment e ON e.id=f.id WHERE f.id=? AND retry=1 AND explore>=2 AND due IS NULL AND looked IS NULL",
        [Text(b.id)],
      )
      .is_empty()
    tx.execute(
      "UPDATE following SET retry=0,checkouts=?,observed=?,material=?,action=?,evidence=?,wake=CASE WHEN ? THEN ? ELSE wake END WHERE id=?",
      [
        Text(member_checkouts(p.cache.get(source).unwrap_or(Json::null()))),
        Text(ToJson::to_json(stamps).stringify()),
        Text(ToJson::to_json(materials).stringify()),
        Text(ToJson::to_json(actions).stringify()),
        Text(evidence),
        Int(if wake { 1 } else { 0 }),
        Int64(@jobs.clock(tx)),
        Text(b.id),
      ],
    )
    if passed_over {
      offer(tx, b.id)
    }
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
/// installation made is not yet delivered: due, tried again or not, and no
/// turn of it is out (docs/adr/0025). A delivery put off says so in `why`,
/// so the wake is known by its kind; `why` tells one of an older build.
fn awaiting_installation(tx : @db.Tx, id : String) -> Bool raise {
  !tx
  .query(
    "SELECT 1 FROM enrollment WHERE id=? AND (awaits LIKE '\{installed_prefix}%' OR (awaits IS NULL AND phase='unblock' AND due IS NOT NULL AND (wake_kind='installed_came' OR (wake_kind IS NULL AND why LIKE ?)) AND NOT EXISTS (SELECT 1 FROM attempts WHERE id=? AND ended IS NULL)))",
    [Text(id), Text(await_came + "%"), Text(id)],
  )
  .is_empty()
}
