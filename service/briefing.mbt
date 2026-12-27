///|
#derive(ToJson, @json.FromJson)
priv struct Mark {
  id : String
  topic : String
  stamp : String
}

///|
#derive(ToJson)
priv struct Item {
  mark : Mark
  rank : Int32
  text : String
  detail : Json
  /// The fingerprint of what can end or change a wait: only its change
  /// wakes a mandate (docs/adr/0014).
  material : String
  /// What it shows that permits action (`action_of`): only a gain in it
  /// wakes a mandate (docs/adr/0025). Null for a mandate's own topic.
  action : Json
  mut card : String?
}

///|
priv struct Picture {
  cursor : String
  briefs : Array[@core.Brief]
  /// Each brief as it is told (`told_brief`), when the picture is shown.
  told : Array[Json]
  sources : Map[String, String]
  /// The conversations each mandate was ever bound to, engine and id: what
  /// one of them writes is no news to it (docs/adr/0086).
  origins : Map[String, Array[(String, String)]]
  /// The issues each mandate's own writes opened while it followed another
  /// source, followed beside it until read closed (docs/adr/0021).
  repairs : Map[String, Array[String]]
  /// What of the tracker each mandate's next step waits for, and the issues
  /// it names, read beside its source
  /// (docs/adr/0086).
  bears : Map[String, Bears]
  /// How each mandate is tied to an issue read for it, where it is only
  /// named or waited for.
  ties : Map[(String, String), Tie]
  /// The issues the tracker's stream says changed since the last pass.
  stirred : @set.Set[String]
  /// The issues read closed in this picture.
  closed : @set.Set[String]
  digest : Array[String]
  observed : Map[String, Map[String, String]]
  /// Each linked topic's material fingerprint, as last read: none on a
  /// store from before docs/adr/0014.
  material : Map[String, Map[String, String]]
  /// Each linked topic's action (`action_of`), as last read: none on a
  /// store from before docs/adr/0025.
  action : Map[String, Map[String, Json]]
  /// Each mandate's linked evidence as last kept, a line a topic
  /// (`linked_line`).
  evidence : Map[String, String]
  /// What a topic showed that permits action at its last read, recalled
  /// where the store kept no action of it (`Picture::recall`), by mandate
  /// and topic.
  recalled : Map[(String, String), Json]
  /// What people newly wrote on a topic since its last read, each comment
  /// with its place and author, by mandate and topic (docs/adr/0060).
  asked : Map[(String, String), Array[(Int32, String, String)]]
  fetch : @set.Set[String]
  partial : Array[String]
  cache : Map[String, Json]
  checked : Int64
  at : Int64
  seen : Map[(String, String), String]
  items : Array[Item]
  unavailable : Array[String]
  receipts : Array[Json]
  date : String
  mut morning : Bool
  slot : Int32
  mut position : String?
}

///|
fn calendar(tx : @db.Tx) -> (String, Bool) raise {
  let row = tx.query(
      "SELECT date(t,'unixepoch','localtime'),strftime('%H',t,'unixepoch','localtime') FROM (SELECT ? t)",
      [Int64(now(tx))],
    )[0]
  (row.text(0), row.text(1) >= "08" && row.text(1) < "12")
}

///|
fn snapshot(tx : @db.Tx, id : String?, tick : Bool) -> Picture raise {
  let sources = Map([])
  let digest = []
  let fetch = @set.Set([])
  let observed : Map[String, Map[String, String]] = Map([])
  let material : Map[String, Map[String, String]] = Map([])
  let action : Map[String, Map[String, Json]] = Map([])
  let evidence = Map([])
  for
    row in tx.query(
      "SELECT id,source,digest,observed,retry,material,action,evidence FROM following",
      [],
    ) {
    let key = row.text(0)
    if id is None || id == Some(key) {
      sources[key] = row.text(1)
      if row.int(2) == 1 {
        digest.push(key)
      }
      if row.int(4) == 1 || row.is_null(3) {
        fetch.insert(key)
      }
      if opt_text(row, 3) is Some(t) {
        observed[key] = @json.from_json(@json.parse(t))
      }
      if opt_text(row, 5) is Some(t) {
        material[key] = @json.from_json(@json.parse(t))
      }
      if opt_text(row, 6) is Some(t) {
        action[key] = @json.from_json(@json.parse(t))
      }
      if opt_text(row, 7) is Some(t) {
        evidence[key] = t
      }
    }
  }
  let origins : Map[String, Array[(String, String)]] = Map([])
  for
    r in tx.query(
      "SELECT DISTINCT o.id,o.engine,o.conversation FROM origins o JOIN following f ON f.id=o.id",
      [],
    ) {
    origins.get_or_init(r.text(0), () => []).push((r.text(1), r.text(2)))
  }
  let repairs : Map[String, Array[String]] = Map([])
  for
    r in tx.query(
      "SELECT id,checkout||'#'||issue FROM actions WHERE followed=1 ORDER BY rowid",
      [],
    ) {
    if sources.contains(r.text(0)) {
      let refs = repairs.get(r.text(0)).unwrap_or([])
      refs.push(r.text(1))
      repairs[r.text(0)] = refs
      // A repair never read yet is read at the next pass, for its baseline.
      if !(observed.get(r.text(0)) is Some(o) && o.contains(r.text(1))) {
        fetch.insert(r.text(0))
      }
    }
  }
  let briefs = mandates(tx).filter(b => {
    (id is None || id == Some(b.id)) && (!tick || sources.contains(b.id))
  })
  let bears = Map([])
  for b in briefs {
    let awaits = awaits_of(tx, b.id)
    let (read, unread) = named_issues(tx, b.id, b.next, awaits)
    bears[b.id] = Bears::{ awaits, named: [..read, ..unread], }
  }
  let seen = Map([])
  for r in tx.query("SELECT id,topic,stamp FROM acknowledged", []) {
    seen[(r.text(0), r.text(1))] = r.text(2)
  }
  let (date, morning) = calendar(tx)
  let due = morning &&
    tx
    .query(
      "SELECT 1 FROM submissions WHERE key=? OR (key LIKE 'digest:%' AND status IN ('queued','prepared','planned'))",
      [Text("digest:" + date)],
    )
    .is_empty()
  let receipts : Array[Json] = tx
    .query("SELECT key,status FROM submissions ORDER BY rowid DESC LIMIT 20", [])
    .map(r => {
      "key": Json::string(r.text(0)),
      "status": Json::string(r.text(1)),
    })
  // Slots 1 and 2 hold historic cursors from unrelated streams.
  let slot = if replaying() &&
    !sources.values().any(s => crew_title(s) is Some(_)) {
    1
  } else {
    3
  }
  let last = tx
    .query("SELECT cursor,checked FROM tracker WHERE slot=?", [Int(slot)])
    .get(0)
  {
    digest,
    observed,
    material,
    action,
    evidence,
    recalled: Map([]),
    asked: Map([]),
    fetch,
    partial: [],
    cache: Map([]),
    checked: last.map_or(-1L, r => r.int64(1)),
    at: now(tx),
    cursor: tx.cursor(),
    told: if tick {
      []
    } else {
      briefs.map(b => told_brief(tx, b))
    },
    briefs,
    sources,
    origins,
    repairs,
    bears,
    ties: Map([]),
    stirred: @set.Set([]),
    closed: @set.Set([]),
    seen,
    items: [],
    unavailable: [],
    receipts,
    date,
    morning: due,
    slot,
    position: last.map(r => r.text(0)),
  }
}

///|
/// A 64-bit FNV-1a fingerprint of `text`, in decimal.
fn fingerprint(text : String) -> String {
  let mut h = 14695981039346656037UL
  for byte in @utf8.encode(text) {
    h = (h ^ byte.to_uint64()) * 1099511628211UL
  }
  h.to_string()
}

///|
fn Picture::add(
  self : Picture,
  id : String,
  topic : String,
  rank : Int32,
  text : String,
  detail : Json,
  material? : Json,
  action~ : Json = Json::null(),
  card? : String,
) -> Unit {
  // Keep a fingerprint, never a second copy of issues or comments.
  let stamp = fingerprint(detail.stringify())
  self.items.push({
    mark: { id, topic, stamp, },
    rank,
    text: id + " " + text,
    detail,
    material: material.map_or(stamp, m => fingerprint(m.stringify())),
    action,
    card,
  })
}

///|
fn Picture::delta(self : Picture) -> Array[Item] {
  self.items.filter(i => {
    self.seen.get((i.mark.id, i.mark.topic)) != Some(i.mark.stamp)
  })
}

///|
fn Picture::answer(self : Picture, full : Bool) -> @core.Answer {
  let answer : Json = {
    "cursor": Json::string(self.cursor),
    "changes": ToJson::to_json(self.delta()),
    "unavailable": ToJson::to_json(self.unavailable),
    "receipts": ToJson::to_json(self.receipts),
  }
  if full && answer is Object(fields) {
    fields["mandates"] = Json::array(self.told)
    fields["digest"] = ToJson::to_json(self.digest)
    fields["sources"] = ToJson::to_json(self.sources)
    fields["repairs"] = ToJson::to_json(self.repairs)
    fields["current"] = ToJson::to_json(self.items)
    let archived = Map([])
    for id, source in self.sources {
      if !valid_source(source) {
        archived[id] = self.evidence.get(id).unwrap_or("")
      }
    }
    if !archived.is_empty() {
      fields["archived"] = ToJson::to_json(archived)
    }
  }
  handoff(answer)
}

///|
fn acknowledge(tx : @db.Tx, marks : Array[Mark]) -> Unit raise {
  for m in marks {
    tx.execute("INSERT OR REPLACE INTO acknowledged VALUES(?,?,?)", [
      Text(m.id),
      Text(m.topic),
      Text(m.stamp),
    ])
  }
}

///|
fn withdraw(tx : @db.Tx, id : String) -> Unit raise {
  tx.execute("DELETE FROM following WHERE id=?", [Text(id)])
  ungather(tx, id)
  tx.execute("UPDATE actions SET followed=0 WHERE id=? AND followed=1", [
    Text(id),
  ])
  for
    row in tx.query(
      "SELECT key,marks,payload,status FROM submissions WHERE status IN ('planned','prepared')",
      [],
    ) {
    let marks : Array[Mark] = @json.from_json(@json.parse(row.text(1)))
    let kept = marks.filter(m => m.id != id)
    if kept.length() == marks.length() {
      continue
    }
    // A digest has one key per day. Keep the other mandates under it,
    // with each remaining change paired with its original mark.
    if !kept.is_empty() &&
      row.text(3) == "planned" &&
      json_at(row, 2) is Object(payload) &&
      payload.get("changes") is Some(Array(entries)) &&
      entries.length() == marks.length() {
      let changes = []
      for i, m in marks {
        if m.id != id {
          changes.push(entries[i])
        }
      }
      payload["changes"] = Json::array(changes)
      tx.execute("UPDATE submissions SET marks=?,payload=? WHERE key=?", [
        Text(ToJson::to_json(kept).stringify()),
        Text(Json::object(payload).stringify()),
        Text(row.text(0)),
      ])
    } else {
      tx.execute("UPDATE submissions SET status='withdrawn' WHERE key=?", [
        Text(row.text(0)),
      ])
    }
  }
}

///|
fn policy(
  tx : @db.Tx,
  verb : @core.BriefingVerb,
  id : String,
  revision : Int32,
) -> @core.Answer raise {
  guard latest(tx, id, now(tx)) is Some(b) && b.revision == revision else {
    return @core.Answer::usage(
      "read the mandate and supply its current revision",
    )
  }
  match verb {
    Follow(source~, digest~, alerts~, ..) => {
      guard valid_source(source) && b.status != "stopped" else {
        return @core.Answer::usage(
          "choose local or crew:TITLE for an active mandate",
        )
      }
      let flags : Array[@moondb.Value] = [
        Text(id),
        Text(source),
        Int(if digest { 1 } else { 0 }),
        Int(if alerts { 1 } else { 0 }),
      ]
      if !tx
        .query(
          "SELECT 1 FROM following WHERE id=? AND source=? AND digest=? AND alerts=?",
          flags,
        )
        .is_empty() {
        return handoff({ "changed": false })
      }
      withdraw(tx, id)
      tx.execute(
        "INSERT INTO following(id,source,digest,alerts) VALUES(?,?,?,?)", flags,
      )
    }
    Forget(..) => {
      withdraw(tx, id)
      drop_requests(tx, id)
    }
    Alert(..) => return prepare_alert(tx, verb, id)
    _ => abort("not a policy operation")
  }
  tx.change(
    kind="briefing",
    id~,
    from=None,
    to=Some(ToJson::to_json(@core.Request::Briefing(verb))),
  )
  handoff({ "changed": true })
}

///|
async fn briefing(
  store : @db.Store,
  verb : @core.BriefingVerb,
  meter? : Meter,
) -> @core.Answer {
  let id = match verb {
    Follow(mandate~, revision~, ..)
    | Forget(mandate~, revision~)
    | Alert(mandate~, revision~, ..) => {
      let result = store.write(dry_run=false, tx => {
          policy(tx, verb, mandate, revision)
        }).0
      if verb is Follow(..) &&
        ToJson::to_json(result) is { "changed": true, .. } {
        let initial = store.read(tx => snapshot(tx, None, true))
        refresh(initial, true)
        store.write(dry_run=false, tx => observe(tx, initial)) |> ignore
        // Followed, but not read: said now, while it can still be put right.
        if verb is Follow(source~, ..) &&
          initial.partial.contains(mandate) &&
          result is Handoff(body~) &&
          @json.parse(body) is Object(fields) {
          fields["unread"] = Json::string(
            "\{source} could not be read (\{initial.unavailable.join(", ")}): nothing of it can wake `\{mandate}` until it is",
          )
          fields["fix"] = Json::string(
            if which("ringmaster") is None {
              "put ringmaster on the PATH, here and where the watcher runs, or follow local"
            } else {
              "check the crew with `ringmaster log --crew TITLE --json` on this host, or follow the right source"
            },
          )
          return Handoff(body=Json::object(fields).stringify())
        }
      }
      guard verb is Alert(key~, ..) && result is Handoff(..) else {
        return result
      }
      return dispatch(store, "alert:" + key)
    }
    Show(id~) | Changes(id~) => id
    Tick => {
      reconcile_notices(store)
      None
    }
    Acknowledge => None
  }
  let tick = verb is Tick
  let p = store.read(tx => snapshot(tx, id, tick))
  if id is Some(_) && p.briefs.is_empty() {
    return @core.Answer::usage("no such mandate")
  }
  refresh(p, tick, meter?)
  if tick && p.morning && replaying() {
    let candidates = p
      .delta()
      .filter(i => i.card is Some(_) && p.digest.contains(i.mark.id))
    match match_cards(store, candidates) {
      Err(why) => {
        p.unavailable.push(why)
        p.morning = false
      }
      Ok(resolved) =>
        for i, card in resolved {
          candidates[i].card = card
        }
    }
  }
  if tick || verb is Acknowledge {
    let submit = store.write(dry_run=false, tx => {
        guard tx.cursor() == p.cursor else {
          return Err(@core.Answer::usage("store changed, read again"))
        }
        if tick {
          observe(tx, p)
          return Ok(prepare_digest(tx, p))
        }
        let marks = p
          .delta()
          .filter(i => i.mark.topic == "local" || !p.partial.contains(i.mark.id))
          .map(i => i.mark)
        acknowledge(tx, marks)
        for
          row in tx.query(
            "SELECT key FROM submissions WHERE status='planned'",
            [],
          ) {
          tx.execute(
            "UPDATE submissions SET status='acknowledged' WHERE key=?",
            [Text(row.text(0))],
          )
          tx.change(
            kind="notice",
            id=row.text(0),
            from=Some("planned"),
            to=Some("acknowledged"),
          )
        }
        if !marks.is_empty() {
          tx.change(
            kind="briefing",
            id="acknowledge",
            from=None,
            to=Some(ToJson::to_json(marks)),
          )
        }
        Ok(None)
      }).0
    match submit {
      Err(refusal) => return refusal
      Ok(Some(key)) => return dispatch(store, key)
      Ok(None) => ()
    }
  }
  p.answer(verb is Show(..))
}
