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
  tx.execute("INSERT INTO submissions VALUES(?,?,?,?)", [
    Text(key),
    Text(text),
    Text(refs),
    Text("planned"),
  ])
  tx.change(kind="notice", id=key, from=None, to=Some("planned"))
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
  if card is Some(_) {
    return @core.Answer::usage(
      "there is no card service, omit --card and use --plan for the director",
    )
  }
  let body = "\{text}\nRecommend \{recommend}\nWithout an answer \{without}"
  let payload : Json = {
    "kind": "alert",
    "id": Json::string(key),
    "reason": Json::string(reason),
    "text": Json::string(body),
  }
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
  let changes : Array[Json] = []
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
    changes.push({ "text": Json::string(text) })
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
/// Handoffs stay in the store until the director acknowledges them.
fn dispatch(store : @db.Store, key : String) -> @core.Answer raise {
  let status = store.read(tx => {
    tx.query("SELECT status FROM submissions WHERE key=?", [Text(key)])[0].text(
      0,
    )
  })
  handoff({ "key": Json::string(key), "status": Json::string(status) })
}

///|
fn move_notices(tx : @db.Tx, from : String, to : String) -> Unit raise {
  for
    row in tx.query(
      "UPDATE submissions SET status=? WHERE status=? RETURNING key",
      [Text(to), Text(from)],
    ) {
    tx.change(
      kind="notice",
      id=row.text(0),
      from=Some(Json::string(from)),
      to=Some(Json::string(to)),
    )
  }
}

///|
/// A previous build may have queued these after the store upgrade.
fn reconcile_notices(store : @db.Store) -> Unit raise {
  if store.read(tx => {
      !tx
      .query(
        "SELECT 1 FROM submissions WHERE status IN ('prepared','queued') LIMIT 1",
        [],
      )
      .is_empty()
    }) {
    store.write(dry_run=false, tx => {
      move_notices(tx, "prepared", "retired")
      move_notices(tx, "queued", "retired")
    })
    |> ignore
  }
}
