///|
fn freeze(
  tx : @db.Tx,
  key : String,
  payload : Json,
  marks : Array[Mark],
) -> Bool raise {
  let text = payload.stringify()
  let refs = ToJson::to_json(marks).stringify()
  if tx
    .query("SELECT payload,marks FROM submissions WHERE key=?", [Text(key)])
    .get(0)
    is Some(old) {
    return old.text(0) == text && old.text(1) == refs
  }
  let status = if replaying() { "prepared" } else { "planned" }
  tx.execute("INSERT INTO submissions VALUES(?,?,?,?)", [
    Text(key),
    Text(text),
    Text(refs),
    Text(status),
  ])
  tx.change(kind="notice", id=key, from=None, to=Some(Json::string(status)))
  true
}

///|
fn control_char(c : Char) -> Bool {
  c < ' ' || (c >= '\u007f' && c <= '\u009f')
}

///|
fn plain(s : String) -> Bool {
  !s.trim().is_empty() && s.iter().all(c => c == '\n' || !control_char(c))
}

///|
fn with_card(data : Json, card : String?) -> Json {
  if data is Object(obj) && card is Some(key) {
    obj["card"] = Json::string(key)
  }
  data
}

///|
fn prepare_alert(
  tx : @db.Tx,
  verb : @core.BriefingVerb,
  id : String,
) -> @core.Answer raise {
  guard verb is Alert(reason~, key~, text~, recommend~, without~, card~, ..) &&
    !tx
    .query("SELECT 1 FROM following WHERE id=? AND alerts=1", [Text(id)])
    .is_empty() &&
    reason is ("action" | "imminent" | "requested") &&
    key.length() <= 64 &&
    key != "" &&
    key.iter().all(token_char) &&
    [text, recommend, without].iter().all(plain) else {
    return @core.Answer::usage(
      "explicit alert consent, allowed reason, stable key and all three plain fields required",
    )
  }
  if !replaying() && card is Some(_) {
    return @core.Answer::usage(
      "there is no card service, omit --card and use --plan for the director",
    )
  }
  let body = "\{text}\nRecommend \{recommend}\nWithout an answer \{without}"
  let payload = with_card(
    {
      "kind": "alert",
      "id": Json::string(key),
      "reason": Json::string(reason),
      "text": Json::string(body),
    },
    card,
  )
  if @utf8.encode(body).length() > 4096 ||
    @utf8.encode(payload.stringify()).length() > 16384 ||
    !freeze(tx, "alert:" + key, payload, [{ id, topic: "alert", stamp: key, }]) {
    return @core.Answer::usage("use the same bounded content for an alert key")
  }
  handoff({ "prepared": true })
}

///|
fn prepare_digest(tx : @db.Tx, p : Picture) -> String? raise {
  let key = "digest:" + p.date
  guard p.morning && calendar(tx) == (p.date, true) else { return None }
  let changes = []
  let marks = []
  let mut left = 4096
  for item in p.delta() {
    if !p.digest.contains(item.mark.id) ||
      (p.partial.contains(item.mark.id) && item.mark.topic != "local") {
      continue
    }
    let text = String::from_iter(
      item.text.iter().map(c => if control_char(c) { ' ' } else { c }).take(500),
    )
    let bytes = @utf8.encode(text).length()
    if bytes > left || changes.length() == 20 {
      break
    }
    changes.push(with_card({ "text": Json::string(text) }, item.card))
    marks.push(item.mark)
    left -= bytes
  }
  if changes.is_empty() {
    return None
  }
  let payload : Json = {
    "kind": "digest",
    "date": Json::string(p.date),
    "changes": Json::array(changes),
  }
  if freeze(tx, key, payload, marks) {
    Some(key)
  } else {
    None
  }
}

///|
/// A live handoff stays local. Historical trials replay their delivery
/// receipts against the file fixture.
async fn dispatch(store : @db.Store, key : String) -> @core.Answer {
  let row = store.read(tx => {
    tx.query("SELECT payload,marks,status FROM submissions WHERE key=?", [
      Text(key),
    ])[0]
  })
  let before = row.text(2)
  if !replaying() {
    return handoff({ "key": Json::string(key), "status": Json::string(before) })
  }
  let (today, morning) = store.read(calendar)
  let digest = key.has_prefix("digest:")
  let stale = digest && key != "digest:" + today
  let result = match before {
    "queued" | "prepared" if before == "queued" ||
      (digest && (stale || !morning)) =>
      replay_tracker(["moontractor", "receipt", key])
    "prepared" => replay_tracker(["moontractor", "submit"], input=row.text(0))
    _ =>
      return handoff({
        "key": Json::string(key),
        "status": Json::string(before),
      })
  }
  let status = label(result, "status")
  let expired = before == "prepared" && stale && status == "unknown"
  guard label(result, "key") == key &&
    (expired || status is ("queued" | "covered" | "delivered")) else {
    return handoff({
      "key": Json::string(key),
      "status": Json::string(before),
      "error_code": Json::string(label(property(result, "error"), "code")),
    })
  }
  if status != before {
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE submissions SET status=? WHERE key=? AND status=?", [
        Text(status),
        Text(key),
        Text(before),
      ])
      if changes(tx) == 1 {
        if digest && status is ("covered" | "delivered") {
          acknowledge(tx, @json.from_json(@json.parse(row.text(1))))
        }
        tx.change(
          kind="notice",
          id=key,
          from=Some(Json::string(before)),
          to=Some(Json::string(status)),
        )
      }
    })
    |> ignore
  }
  handoff(result)
}

///|
async fn reconcile_notices(store : @db.Store) -> Unit {
  let keys = store.read(tx => {
    tx
    .query(
      "SELECT key FROM submissions WHERE status IN ('prepared','queued')",
      [],
    )
    .map(r => r.text(0))
  })
  if !replaying() && !keys.is_empty() {
    // A previous build may have queued these after our store upgrade.
    store.write(dry_run=false, tx => {
      for key in keys {
        tx.execute(
          "UPDATE submissions SET status='retired' WHERE key=? AND status IN ('prepared','queued')",
          [Text(key)],
        )
        if changes(tx) == 1 {
          tx.change(kind="notice", id=key, from=None, to=Some("retired"))
        }
      }
    })
    |> ignore
    return
  }
  for key in keys {
    dispatch(store, key) |> ignore
  }
}

///|
/// A page of the historical notice stream. A pass reads eight at most, and the
/// passes after it read on from where it stopped.
let notice_page = 500

///|
/// Read the notice stream on from the cursor kept in tracker slot 2, a page
/// at a time, keeping each card key it carries with the cursor after it. A
/// full page is read past, never taken for an outage. A page that fails, or
/// answers changes without moving the cursor, stops the read where it
/// stood. A cursor the log refuses drops the keys kept with it: they are
/// another log's. None only when the read reached the log's end, else why
/// it stopped short.
async fn listen(store : @db.Store) -> String? {
  for _ in 0..<8 {
    let since = store.read(tx => {
      tx
      .query("SELECT cursor FROM tracker WHERE slot=2", [])
      .map(r => ["--since", r.text(0)])
      .get(0)
      .unwrap_or([])
    })
    let limit = ["--limit", notice_page.to_string()]
    match replay_tracker(["changes", "--kind", "notices", ..since, ..limit]) {
      { "changes": Array(events), "cursor": String(next), .. } if events.is_empty() ||
        since.get(1) != Some(next) => {
        store.write(dry_run=false, tx => {
          for
            e in events.filter(e => {
              label(e, "event") is ("Queued" | "NoticeSent")
            }) {
            tx.execute("INSERT OR REPLACE INTO notices VALUES(?)", [
              Text(label(property(e, "data"), "key")),
            ])
          }
          tx.execute("INSERT OR REPLACE INTO tracker VALUES(2,?,NULL)", [
            Text(next),
          ])
        })
        |> ignore
        if events.length() < notice_page {
          return None
        }
      }
      { "error": { "code": "bad_cursor", .. }, .. } if since != [] =>
        store.write(dry_run=false, tx => {
          tx.execute("DELETE FROM notices", [])
          tx.execute("DELETE FROM tracker WHERE slot=2", [])
        })
        |> ignore
      _ => return Some("notices")
    }
  }
  Some("notices:behind")
}

///|
/// The latest kept card key `wanted` names, by a seek on the key. Card keys
/// are ASCII, so `~` closes the span of keys a prefix ending in `@` names.
fn recall(tx : @db.Tx, wanted : String) -> String? raise {
  let last = if wanted.has_suffix("@") { wanted + "~" } else { wanted }
  tx
  .query(
    "SELECT key FROM notices WHERE key BETWEEN ? AND ? ORDER BY rowid DESC LIMIT 1",
    [Text(wanted), Text(last)],
  )
  .get(0)
  .map(r => r.text(0))
}

///|
/// Resolve candidate references against the archived notice stream only
/// when preparing a digest. A receipt or card is never work evidence. A
/// digest waits for a read that reached the stream's end, so it never
/// claims, or misses, coverage it has not seen. Returns resolved cards by
/// candidate index, or the reason the notice stream stopped short.
async fn match_cards(
  store : @db.Store,
  candidates : Array[Item],
) -> Result[Array[String?], String] {
  if candidates.is_empty() {
    return Ok([])
  }
  if listen(store) is Some(why) {
    return Err(why)
  }
  Ok(store.read(tx => candidates.map(item => recall(tx, item.card.unwrap()))))
}
