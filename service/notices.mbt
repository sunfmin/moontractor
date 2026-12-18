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
  tx.execute("INSERT INTO submissions VALUES(?,?,?,'prepared')", [
    Text(key),
    Text(text),
    Text(refs),
  ])
  tx.change(kind="notice", id=key, from=None, to=Some("prepared"))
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
/// A prepared request may already have reached Factorium. Repeat exactly
/// that request to establish identity. A queued one needs only a receipt.
async fn dispatch(store : @db.Store, key : String) -> @core.Answer {
  let row = store.read(tx => {
    tx.query("SELECT payload,marks,status FROM submissions WHERE key=?", [
      Text(key),
    ])[0]
  })
  let before = row.text(2)
  let (today, morning) = store.read(calendar)
  let digest = key.has_prefix("digest:")
  let stale = digest && key != "digest:" + today
  let result = match before {
    "prepared" if digest && (stale || !morning) =>
      factorium(["moontractor", "receipt", key])
    "prepared" => factorium(["moontractor", "submit"], input=row.text(0))
    "queued" => factorium(["moontractor", "receipt", key])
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
      if tx.query("SELECT changes()", [])[0].int(0) == 1 {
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
  for key in keys {
    dispatch(store, key) |> ignore
  }
}

///|
/// A page of Factorium's notice stream, and how many pages one pass reads
/// at most: a longer backlog is read on over the passes after it.
let notice_page = 500

///|
let notice_pages = 8

///|
/// Read the notice stream on from where the last pass stopped, a page at a
/// time, keeping each card key it carries. A full page is read past, never
/// taken for an outage. A page that fails, or that answers changes without
/// moving the cursor, stops the read where it stood. True only when the
/// read reached the log's end.
async fn listen(p : Picture) -> Bool {
  for _ in 0..<notice_pages {
    let since = p.heard.map_or([], c => ["--since", c])
    match
      factorium(
        [
          "changes",
          "--kind",
          "notices",
          ..since,
          "--limit",
          notice_page.to_string(),
        ],
      ) {
      { "changes": Array(events), "cursor": String(next), .. } if events.is_empty() ||
        p.heard != Some(next) => {
        for event in events {
          let key = label(property(event, "data"), "key")
          if label(event, "event") is ("Queued" | "NoticeSent") && key != "" {
            p.fresh.push(key)
          }
        }
        p.heard = Some(next)
        if events.length() < notice_page {
          return true
        }
      }
      // A cursor this log never handed out: the keys kept with it are
      // another log's, and prove no coverage here.
      { "error": { "code": "bad_cursor", .. }, .. } if p.heard is Some(_) &&
        !p.renew => {
        p.heard = None
        p.renew = true
        p.fresh.clear()
      }
      _ => {
        p.unavailable.push("notices")
        return false
      }
    }
  }
  p.unavailable.push("notices:behind")
  false
}

///|
fn covers(wanted : String, key : String) -> Bool {
  key == wanted || (wanted.has_suffix("@") && key.has_prefix(wanted))
}

///|
/// The latest kept card key `wanted` names, by a seek on the key: a prefix
/// ending in `@` spans the keys from it up to the same prefix ending in `A`.
fn recall(tx : @db.Tx, wanted : String) -> String? raise {
  let rows = match wanted.strip_suffix("@") {
    Some(stem) =>
      tx.query(
        "SELECT key FROM notices WHERE key>=? AND key<? ORDER BY rowid DESC LIMIT 1",
        [Text(wanted), Text(stem.to_owned() + "A")],
      )
    None => tx.query("SELECT key FROM notices WHERE key=?", [Text(wanted)])
  }
  rows.get(0).map(r => r.text(0))
}

///|
/// Keep what this pass read of the notice stream, the cursor with its keys,
/// in the transaction that prepares the digest, so an interrupted pass
/// reads the same pages again and a finished one never does.
fn remember(tx : @db.Tx, p : Picture) -> Unit raise {
  if p.renew {
    tx.execute("DELETE FROM notices", [])
    tx.execute("DELETE FROM tracker WHERE slot=2", [])
  }
  for key in p.fresh {
    tx.execute("INSERT OR REPLACE INTO notices VALUES(?)", [Text(key)])
  }
  if p.heard is Some(cursor) {
    tx.execute("INSERT OR REPLACE INTO tracker VALUES(2,?,NULL)", [Text(cursor)])
  }
}

///|
/// Resolve candidate references against Factorium's notice stream only
/// when preparing a digest. A receipt or card is never work evidence. A
/// digest waits for a read that reached the stream's end, so it never
/// claims, or misses, coverage it has not seen.
async fn match_cards(store : @db.Store, p : Picture) -> Unit {
  let candidates = p
    .delta()
    .filter(i => i.card is Some(_) && p.digest.contains(i.mark.id))
  if candidates.is_empty() {
    return
  }
  if !listen(p) {
    p.morning = false
    return
  }
  for item in candidates {
    let wanted = item.card.unwrap()
    item.card = None
    for key in p.fresh {
      if covers(wanted, key) {
        item.card = Some(key)
      }
    }
    if item.card is None && !p.renew {
      item.card = store.read(tx => recall(tx, wanted))
    }
  }
}
