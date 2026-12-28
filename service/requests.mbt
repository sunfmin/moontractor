///|
/// The report field naming the issues whose open requests this work settled
/// (docs/adr/0060).
let handled_field : String = "handled"

///|
/// How many messages name an issue's open requests: the one that first
/// leaves them out, and the next after an answer left them open.
const REQUESTS_NAMED : Int32 = 2

///|
/// How a report says which open requests it settled.
let handling : String =
  #|People wrote these on followed issues, and no report has settled them. The read command gives each whole, with no tracker. Give handled beside fact, next and status, a list of the issues whose requests this work settled, as ["checkout#N"]: exactly those go. Without handled, the new ones this turn's linked evidence gives whole go with this report; older ones and those it cut or left out stay open.

///|
/// The comments of `people`, each with its place, that came after the read
/// which kept action `was` (`action_of`): those past its count, or the
/// newest alone when one it had counted now reads otherwise. None when one
/// was taken away.
fn since_kept(
  was : Json,
  now : Json,
  people : Array[(Int32, String, String)],
) -> Array[(Int32, String, String)] {
  let kept = if property(was, "people") is Number(n, ..) {
    n.to_int()
  } else {
    0
  }
  if property(was, "heard") == property(now, "heard") || people.length() < kept {
    return []
  }
  people[kept.min(people.length() - 1):].to_owned()
}

///|
/// Keep `asked`, what people newly wrote on `topic`, open for mandate `id`
/// until a report settles it: an enrolled one's alone, as only its turns
/// can. The words go with the request.
fn keep_requests(
  tx : @db.Tx,
  id : String,
  topic : String,
  asked : Array[(Int32, String, String)],
) -> Unit raise {
  for c in asked {
    tx.execute(
      "INSERT OR REPLACE INTO requests(id,topic,place,author,said,seen) SELECT id,?,?,?,?,? FROM enrollment WHERE id=?",
      [
        Text(topic),
        Int(c.0),
        Text(c.1),
        Text(c.2),
        Int64(@jobs.clock(tx)),
        Text(id),
      ],
    )
  }
}

///|
/// Mandate `id`'s open requests, how many and on which issues, and `read`,
/// the command that gives them, with the last one's serial: None without any.
fn open_requests(
  tx : @db.Tx,
  id : String,
  read : String,
) -> (Map[String, Json], Int64)? raise {
  let issues = tx.query(
    "SELECT topic,COUNT(*),MAX(serial) FROM requests WHERE id=? GROUP BY topic ORDER BY MIN(serial)",
    [Text(id)],
  )
  if issues.is_empty() {
    return None
  }
  let open : Map[String, Json] = {
    "id": Json::string(id),
    "count": ToJson::to_json(issues.fold(init=0, (n, r) => n + r.int(1))),
    "issues": Json::array(issues.map(r => Json::string(r.text(0)))),
    "read": Json::string(read),
  }
  Some((open, issues.fold(init=0L, (n, r) => n.max(r.int64(2)))))
}

///|
/// Every mandate's open requests, as status shows them.
fn requests_json(tx : @db.Tx) -> Json raise {
  Json::array(
    tx
    .query("SELECT DISTINCT id FROM requests ORDER BY id", [])
    .filter_map(r => {
      let id = r.text(0)
      open_requests(tx, id, "\{@core.binary} runner requests \{id}").map(o => {
        Json::object(o.0)
      })
    }),
  )
}

///|
/// `runner requests ID`: mandate `id`'s open requests, oldest first, whole,
/// from the store alone.
fn requests_read(tx : @db.Tx, id : String) -> @core.Answer raise {
  if latest(tx, id, now(tx)) is None {
    return @core.Answer::usage("no such mandate")
  }
  handoff({
    "id": Json::string(id),
    "requests": Json::array(
      tx
      .query(
        "SELECT topic,place,author,said,seen FROM requests WHERE id=? ORDER BY serial",
        [Text(id)],
      )
      .map(r => {
        "issue": Json::string(r.text(0)),
        "comment": ToJson::to_json(r.int(1)),
        "by": Json::string(r.text(2)),
        "text": Json::string(r.text(3)),
        "seen_ms": Json::number(r.int64(4).to_double()),
      }),
    ),
  })
}

///|
/// The issues whose open requests this turn's message names, since `news`,
/// what it tells, gives none of their words, or not one of them whole and
/// new (`left`): each named so in fewer than `REQUESTS_NAMED` messages before.
/// None on an exploration, which says only its question (docs/adr/0020).
fn Turn::requests_named(
  self : Turn,
  tx : @db.Tx,
  news : Array[News],
  left : Array[String],
) -> Array[String] raise {
  if is_exploration(self.plan.due_reason) {
    return []
  }
  let worded = told_topics(news)
    .iter()
    .take(TOPICS_SAID)
    .filter(t => !t.comments.is_empty())
    .map(t => t.link)
    .collect()
  tx
  .query(
    "SELECT topic FROM requests WHERE id=? GROUP BY topic HAVING MIN(named)<? ORDER BY MIN(serial)",
    [Text(self.plan.brief.id), Int(REQUESTS_NAMED)],
  )
  .map(r => r.text(0))
  .filter(t => left.contains(t) || !worded.contains(t))
}

///|
/// The topics `news` tells, those with no words of anyone's among them.
fn told_topics(news : Array[News]) -> Array[Moved] {
  news.map(n => if n is Linked(topics) { topics } else { [] }).flatten()
}

///|
/// Give the turn's `details` its mandate's open requests, and keep which of
/// them it shows: those new to the conversation (`news`) that its linked
/// evidence gives whole, and for a correction those of the turn it
/// corrects. Answers what its message says of the rest, if anything.
fn Turn::show_requests(
  self : Turn,
  tx : @db.Tx,
  details : Map[String, Json],
  news : Array[News],
  zh : Bool,
  read : String,
) -> String? raise {
  let id = self.plan.brief.id
  guard open_requests(tx, id, read) is Some((open, upto)) else { return None }
  // Told by its news: a new wake beside it names the phase (`plan_row`).
  if news.iter().any(n => n is Correction(_)) {
    tx.execute(
      "UPDATE requests SET turn=? WHERE id=?2 AND turn=(SELECT MAX(turn) FROM attempts WHERE id=?2 AND outcome='rejected')",
      [Int(self.number), Text(id)],
    )
  }
  let lines = whole_lines(linked_text(Json::object(details)).unwrap_or("")).0
  let left = []
  for t in told_topics(news).filter(t => !t.comments.is_empty()) {
    let lines = lines.filter(l => topic(id, l).0 == t.link)
    for
      r in tx.query(
        "SELECT serial,place,author,said,named FROM requests WHERE id=? AND topic=? AND turn IS NOT ?",
        [Text(id), Text(t.link), Int(self.number)],
      ) {
      // Its own words decide, never a mark its author may have written.
      let whole = whole_note(r.int(1), r.text(2), r.text(3))
      if t.places.contains(r.int(1)) && lines.iter().any(l => l.contains(whole)) {
        tx.execute("UPDATE requests SET turn=? WHERE serial=?", [
          Int(self.number),
          Int64(r.int64(0)),
        ])
      } else if r.int(4) < REQUESTS_NAMED {
        left.push(t.link)
      }
    }
  }
  let named = self.requests_named(tx, news, left)
  open["report"] = Json::string(handling)
  open["named"] = ToJson::to_json(named)
  // The last request it could have read of: a later one is never settled
  // by its report.
  open["upto"] = Json::number(upto.to_double())
  details["requests"] = Json::object(open)
  if named.is_empty() {
    None
  } else {
    Some(requests_said(zh, named, read))
  }
}

///|
/// Turn `number`'s message was typed, or may have been: count it for the
/// open requests it named.
fn told_requests(tx : @db.Tx, id : String, number : Int32) -> Unit raise {
  tx.execute(
    "UPDATE requests SET named=named+1 WHERE id=?1 AND EXISTS(SELECT 1 FROM attempts a,json_each(a.context,'$.requests.named') n WHERE a.turn=?2 AND a.id=?1 AND n.value=requests.topic AND requests.serial<=json_extract(a.context,'$.requests.upto'))",
    [Text(id), Int(number)],
  )
}

///|
/// The issues report `json` says it handled, None without the list. Err
/// when the list could settle something it does not name.
fn handled(json : Json) -> Result[Array[String]?, String] {
  guard json is Object(obj) && obj.get(handled_field) is Some(given) else {
    return Ok(None)
  }
  let refuse = "handled is a list of the issues whose open requests this work settled, each as checkout#N"
  guard given is Array(entries) else { return Err(refuse) }
  let issues = []
  for e in entries {
    guard e is String(s) && issue_ref(s) is Some(_) else { return Err(refuse) }
    issues.push(s)
  }
  Ok(Some(issues))
}

///|
/// Settle what this turn's applied report handled: with `issues`, exactly
/// the requests on them its turn could have read of; without, those its
/// turn showed (docs/adr/0060). Whether it settled any by name.
fn[Job] PlannedTurn::settle_requests(
  self : PlannedTurn[Job],
  tx : @db.Tx,
  issues : Array[String]?,
) -> Bool raise {
  let id = self.plan.brief.id
  let mut settled = false
  match issues {
    None =>
      tx.execute("DELETE FROM requests WHERE id=? AND turn=?", [
        Text(id),
        Int(self.number),
      ])
    Some(named) =>
      for issue in named {
        tx.execute(
          "DELETE FROM requests WHERE id=? AND topic=? AND serial<=(SELECT json_extract(context,'$.requests.upto') FROM attempts WHERE turn=?)",
          [Text(id), Text(issue), Int(self.number)],
        )
        settled = settled || changes(tx) > 0
      }
  }
  settled
}

///|
/// Mandate `id` is over or follows nothing by its owner's word: none of its
/// requests is open, and nothing waits to be told.
fn drop_requests(tx : @db.Tx, id : String) -> Unit raise {
  ungather(tx, id)
  tx.execute("DELETE FROM requests WHERE id=?", [Text(id)])
}

///|
/// What a message says of the open requests on `issues` it gives no words
/// of, and `read`, the command that does.
fn requests_said(zh : Bool, issues : Array[String], read : String) -> String {
  let listed = 5
  let names = issues.iter().take(listed).join(", ")
  let more = issues.length() - listed
  if zh {
    let rest = if more > 0 { " 等 \{issues.length()} 处" } else { "" }
    "\{names}\{rest} 还有没处理的留言，原文见 `\{read}`。"
  } else {
    let rest = if more > 0 { " and \{more} more" } else { "" }
    "Requests are still open on \{names}\{rest}; `\{read}` shows their words."
  }
}
