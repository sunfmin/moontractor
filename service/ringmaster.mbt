///|
/// A title goes to --crew as one argument. The prefix distinguishes a crew
/// from links retained by older stores.
fn crew_title(source : String) -> String? {
  guard source.strip_prefix("crew:") is Some(title) &&
    !title.is_empty() &&
    !title.has_prefix("-") &&
    title.trim() == title &&
    !title.iter().any(control_char) else {
    return None
  }
  Some(title.to_owned())
}

///|
fn valid_source(s : String) -> Bool {
  s == "local" ||
  crew_title(s) is Some(_) ||
  (replaying() && historical_source(s))
}

///|
/// Take the fence before looking up any crew. A log has no cursor of its
/// own. A change racing the read is harmless on the next pass. An expired
/// fence requires both a new fence and a whole read (docs/adr/0090).
async fn crew_checkpoint(p : Picture) -> Bool {
  let mut cursor = p.position
  for ;; {
    let since = cursor.map_or([], c => ["--since", c])
    let reply = cli_json("ringmaster", ["changes", ..since, "--json"])
    if cursor is Some(_) &&
      rows(reply, "faults").any(f => label(f, "code") == "cursor_expired") {
      cursor = None
      continue
    }
    guard reply is { "changes": Array(events), "cursor": String(next), .. } &&
      next != "" else {
      p.unavailable.push("ringmaster changes")
      p.position = None
      return true
    }
    p.position = Some(next)
    if cursor is None || p.due() {
      return true
    }
    let touched = @set.Set([])
    for event in events {
      let before = label(property(event, "from"), "crew")
      let after = label(property(event, "to"), "crew")
      // An unrecognised event might affect any of our crews.
      if before == "" && after == "" {
        return true
      }
      touched.insert(before)
      touched.insert(after)
    }
    for id, source in p.sources {
      if crew_title(source) is Some(title) &&
        (touched.contains(title) || (p.morning && p.digest.contains(id))) {
        p.fetch.insert(id)
      }
    }
    return false
  }
}

///|
/// Refuse a different crew or a partial answer. No baseline may be set
/// from half a crew. Run statistics and pane details are not work evidence.
async fn crew_log(title : String, meter? : Meter) -> Json {
  let log = cli_json("ringmaster", ["log", "--crew", title, "--json"], meter?)
  guard label(log, "crew") == title &&
    log is { "workers": Array(workers), .. } &&
    !workers.is_empty() else {
    return Json::null()
  }
  let seen = @set.Set([])
  for worker in workers {
    let id = label(worker, "worker")
    guard positive(id[:]) &&
      !seen.contains(id) &&
      label(worker, "crew") == title &&
      worker
      is {
        "name": String(name),
        "state": String(state),
        "result": Null
        | String(_),
        ..
      } &&
      !name.trim().is_empty() &&
      !state.is_empty() else {
      return Json::null()
    }
    seen.insert(id)
  }
  log
}

///|
async fn read_crew(
  p : Picture,
  id : String,
  source : String,
  title : String,
  meter? : Meter,
) -> Unit {
  if !p.cache.contains(source) {
    p.cache[source] = crew_log(title, meter?)
  }
  guard p.cache[source] is { "workers": Array(workers), .. } else {
    p.unavailable.push(source)
    return
  }
  for w in workers {
    let worker = label(w, "worker")
    let topic = "worker:" + worker
    let state = label(w, "state")
    let name = label(w, "name")
    let detail : Json = {
      "crew": Json::string(title),
      "worker": Json::string(worker),
      "name": Json::string(name),
      "state": Json::string(state),
      "result": property(w, "result"),
    }
    let result = label(w, "result")
    let words = String::from_iter(
      "\{name} \{result}".iter().map(c => if control_char(c) { ' ' } else { c }),
    ).replace_all(old=" — ", new=" - ")
    let needs = state
      is ("blocked" | "silent" | "limited" | "exited" | "stopped")
    let changed = fingerprint(state + "\n" + result)
    let action : Json = match state {
      "asking" => { "ask": Json::string(changed) }
      _ if needs => { "trouble": Json::string(changed) }
      "done" => { "report": Json::string(changed) }
      _ => Json::null()
    }
    p.add(
      id,
      topic,
      if needs || state == "asking" {
        1
      } else {
        3
      },
      "\{topic} \{state} " + line(words, line_room),
      detail,
      action~,
    )
  }
}
