///|
/// The fields of one tracker request, flat beside the report's or in an
/// entry of `tracker_writes` (docs/adr/0081).
let tracker_fields : Array[String] = [
  "tracker", "tracker_checkout", "tracker_issue", "tracker_title", "tracker_seen",
  "tracker_do", "tracker_check", "tracker_why", "tracker_lessens",
]

///|
/// The report's list of tracker requests, each with the fields a single one
/// has: several distinct ones of one turn.
let writes_field : String = "tracker_writes"

///|
/// The longest a text field of a tracker request may be, in characters.
const TEXT_LIMIT : Int32 = 1200

///|
/// The statuses of a write that is not settled: the same action is not asked
/// for again beside it.
let unsettled : String = "'planned','prepared','sending','uncertain'"

///|
/// Whether this mandate can propose work for the director.
fn may_write(tx : @db.Tx, id : String) -> Bool raise {
  !tx.query("SELECT 1 FROM enrollment WHERE id=?", [Text(id)]).is_empty() &&
  latest(tx, id, now(tx)) is Some(b) &&
  b.order == "validate" &&
  b.status is ("ready" | "waiting" | "blocked")
}

///|
/// Ends every write of `id` kept and not sent, as its mandate is steered,
/// stopped or disabled: it was asked for under what held before.
fn withdraw_writes(tx : @db.Tx, id : String, why : String) -> Unit raise {
  for
    r in tx.query(
      "SELECT key,status FROM actions WHERE id=? AND status IN ('planned','prepared','held')",
      [Text(id)],
    ) {
    conclude(
      tx,
      r.text(0),
      r.text(1),
      "withdrawn",
      if r.text(1) == "planned" {
        "the mandate was \{why} before the director took the plan"
      } else {
        "the mandate was \{why} before it was sent"
      },
    )
  }
}

///|
/// The checkouts mandate `id`'s own project is: the one its origin works in
/// (`identify`), and the one named for it on a store from before.
fn home_checkouts(tx : @db.Tx, id : String) -> Array[String] raise {
  tx
  .query(
    "SELECT checkout FROM origins WHERE id=?1 AND ended IS NULL AND checkout<>'' UNION SELECT checkout FROM projects WHERE id=?1 ORDER BY 1",
    [Text(id)],
  )
  .map(r => r.text(0))
}

///|
/// The checkouts mandate `id`'s trusted context names: its project's, its
/// followed issue's and its followed goal's members'. Never one that only
/// an issue's text or a wait names.
fn known_checkouts(tx : @db.Tx, id : String) -> Array[String] raise {
  let known = home_checkouts(tx, id)
  for
    r in tx.query("SELECT source,checkouts FROM following WHERE id=?", [
      Text(id),
    ]) {
    let named = match issue_ref(r.text(0)) {
      Some((repo, _)) => [repo]
      None =>
        opt_text(r, 1)
        .unwrap_or("")
        .split(" ")
        .filter(w => w != "")
        .map(w => w.to_owned())
        .collect()
    }
    for c in named {
      if !known.contains(c) {
        known.push(c)
      }
    }
  }
  known
}

///|
/// Where a write that names no checkout goes: the project's own, `home`,
/// when it is one, else the only one `known`; none when that is ambiguous.
fn usual(home : Array[String], known : Array[String]) -> String? {
  match (home, known) {
    ([only], _) | ([], [only]) => Some(only)
    _ => None
  }
}

///|
/// The checkout a request goes to: the one it names, when the mandate's
/// context or its owner's own words name it too, else the usual one.
/// What is missing or ambiguous needs a name, never a permission.
fn target(
  named : String,
  home : Array[String],
  known : Array[String],
  words : String,
) -> Result[String, String] {
  let listed = known.join(", ")
  if named != "" {
    return if checkout_name(named) &&
      (known.contains(named) || names_word(words, named)) {
      Ok(named)
    } else {
      Err(
        "tracker_checkout names no checkout of this mandate's project (known: \{if known.is_empty() { "none" } else { listed }}): name that project in the mandate's own words",
      )
    }
  }
  match usual(home, known) {
    Some(only) => Ok(only)
    None if known.is_empty() =>
      Err(
        "no checkout is identified for this mandate: ask again with tracker_checkout, one its own words name",
      )
    None => Err("say which checkout in tracker_checkout: \{listed}")
  }
}

///|
/// The owner's own words for mandate `b`, which may name a checkout.
fn owned_words(b : @core.Brief) -> String {
  "\{b.words} \{b.outcome} \{b.scope}"
}

///|
/// Learn the project from the repository of the bound origin. This is a
/// label for the director, never a path to enter or a worker to launch.
async fn identify(store : @db.Store, id : String) -> Unit {
  let asked = store.read(tx => {
    tx
    .query(
      "SELECT serial,dir FROM origins WHERE id=? AND ended IS NULL AND checkout IS NULL",
      [Text(id)],
    )
    .get(0)
    .map(r => (r.int(0), opt_text(r, 1)))
  })
  guard asked is Some((serial, dir)) else { return }
  let repository = match dir {
    Some(d) =>
      match
        exec(
          "git",
          ["-C", d, "rev-parse", "--path-format=absolute", "--git-common-dir"],
          timeout_ms=5000,
        ) {
        Some(ran) if ran.exit_code == 0 => {
          let path = ran.stdout_text().trim().to_owned()
          path.strip_suffix("/.git").map_or(path, p => p.to_owned())
        }
        _ => ""
      }
    _ => ""
  }
  let checkout = repository
    .split("/")
    .last()
    .map(n => n.to_owned())
    .filter(checkout_name)
    .unwrap_or("")
  store.write(dry_run=false, tx => {
    tx.execute("UPDATE origins SET checkout=? WHERE serial=?", [
      Text(checkout),
      Int(serial),
    ])
  })
  |> ignore
}

///|
fn checkout_name(s : String) -> Bool {
  s.length() <= 64 &&
  !s.is_empty() &&
  !s.has_prefix("-") &&
  !s.has_prefix(".") &&
  s.iter().all(c => token_char(c) || c == '.')
}

///|
fn clip(s : String, n : Int32) -> String {
  String::from_iter(s.iter().take(n))
}

///|
/// The issues mandate `id` follows, as `checkout#N`: its briefing source,
/// and those its own writes opened.
fn follows(tx : @db.Tx, id : String) -> Array[String] raise {
  tx
  .query(
    "SELECT source FROM following WHERE id=?1 UNION SELECT checkout||'#'||issue FROM actions WHERE id=?1 AND kind='open' AND status='done' ORDER BY 1",
    [Text(id)],
  )
  .map(r => r.text(0))
  .filter(s => issue_ref(s) is Some(_))
}

///|
/// Projects, retained issue references and recent receipts for a turn.
fn context(tx : @db.Tx, id : String, hint : String) -> Json raise {
  let past = tx
    .query(
      (
        #|SELECT kind,issue,status,detail,checkout,title FROM actions WHERE id=? AND NOT (status='refused' AND detail IN
        #| ('no live tracker grant','the grant has no writes left','the turn was shown no grant, or another than the one live now'))
        #|ORDER BY rowid DESC LIMIT 5
      ),
      [Text(id)],
    )
    .map(fn(r) -> Json raise {
      {
        "kind": ToJson::to_json(r.text(0)),
        "checkout": ToJson::to_json(r.text(4)),
        "issue": number_at(r, 1),
        "title": text_at(r, 5),
        "status": ToJson::to_json(r.text(2)),
        "detail": opt_text(r, 3).map_or(Json::null(), d => {
          ToJson::to_json(clip(d, 200))
        }),
      }
    })
  let known = known_checkouts(tx, id)
  {
    "checkout": usual(home_checkouts(tx, id), known).map_or(
      Json::null(),
      Json::string,
    ),
    "checkouts": ToJson::to_json(known),
    "issues": Json::string(hint),
    "followed": ToJson::to_json(follows(tx, id)),
    "writes": Json::array(past),
  }
}

///|
/// What every turn and review is told about proposed work (docs/adr/0090).
let tracker_instructions : String =
  #|Propose work for the director in your report. The runner keeps a local plan. It never starts Ringmaster workers or posts issues. For each verified problem give tracker "open" with tracker_title (one line, 10 to 120 characters), tracker_seen (command and result or file and line), tracker_do (specific change), tracker_check (how to prove it done) and tracker_why (why the mandate needs it). For several distinct problems give tracker_writes, a list of objects with those fields. Use tracker_checkout only for a project the mandate identifies. A retained issue in tracker.followed may receive a proposed evidence review with tracker "comment", tracker_issue, tracker_seen and tracker_why. Keep each field plain, nonblank and at most 1200 characters. Omit secrets and prompts. Check tracker.writes for earlier work. Only the director may take the plan with moontractor runner status --plan and run ringmaster plan in their Rex pane. Keep deferred work in GitHub issues. A plan or a report verifies no criterion.

///|
/// Words that look like a credential or this prompt's own text.
fn leaks(text : String) -> Bool {
  if [
      "-----BEGIN", "PRIVATE KEY", "Perform one bounded read-only step", "Return ONLY a JSON object",
      "Report ONLY a JSON object", "Take the next step toward this mandate", "You are an independent reviewer",
      "The owner granted this mandate", "is open to this mandate", "Propose work for the director in your report",
    ]
    .iter()
    .any(p => text.contains(p)) {
    return true
  }
  let prefixes = [
    "sk-", "ghp_", "gho_", "ghs_", "ghu_", "github_pat_", "xoxb-", "xoxp-", "AKIA",
    "glpat-", "AIza",
  ]
  let words = []
  let word = StringBuilder()
  for c in text + " " {
    if c
      is (' '
      | '\n'
      | '\t'
      | '"'
      | '\''
      | '='
      | ':'
      | ','
      | ';'
      | '('
      | ')'
      | '<'
      | '>'
      | '['
      | ']'
      | '{'
      | '}'
      | '`') {
      words.push(word.to_string())
      word.reset()
    } else {
      word.write_char(c)
    }
  }
  words
  .iter()
  .any(w => w.length() >= 20 && prefixes.iter().any(p => w.has_prefix(p)))
}

///|
fn normal(title : String) -> String {
  line(title.to_lower(), title.length())
}

///|
/// A validated proposal to keep for the director.
priv struct Ask {
  kind : String
  issue : Int32?
  title : String?
  text : String
}

///|
/// Check the proposed work and any reference against the mandate.
fn ask(
  json : Json,
  checkout : String,
  followed : Array[String],
) -> Result[Ask, String] {
  let kind = field(json, "tracker")
  let names = match kind {
    "open" =>
      [
        "tracker_title", "tracker_seen", "tracker_do", "tracker_check", "tracker_why",
      ]
    "comment" => ["tracker_seen", "tracker_why"]
    _ => return Err("tracker is open or comment")
  }
  for name in names {
    let value = field(json, name)
    guard plain(value) && value.length() <= TEXT_LIMIT && !leaks(value) else {
      return Err(
        "\{name} must be plain nonblank text of at most \{TEXT_LIMIT} characters, with nothing like a key or token",
      )
    }
  }
  let seen = field(json, "tracker_seen")
  let why = field(json, "tracker_why")
  if kind == "open" {
    let title = field(json, "tracker_title")
    guard !title.contains("\n") && title.length() >= 10 && title.length() <= 120 else {
      return Err("tracker_title is one line of 10 to 120 characters")
    }
    guard !title.has_prefix("-") else {
      return Err("tracker_title starts with a letter or digit, not -")
    }
    let text =
      $|What was seen:
      $|\{seen}
      $|
      $|What to do:
      $|\{field(json, "tracker_do")}
      $|
      $|Acceptance:
      $|- \{field(json, "tracker_check")}
      $|
      $|Why: \{why}
    return Ok({ kind, issue: None, title: Some(title), text, })
  }
  guard json is { "tracker_issue": Number(n, ..), .. } &&
    n == n.to_int().to_double() &&
    n >= 1 else {
    return Err("tracker_issue is the number of an issue of \{checkout}")
  }
  let n = n.to_int()
  guard followed.contains("\{checkout}#\{n}") else {
    return Err("the mandate does not follow \{checkout}#\{n}")
  }
  Ok({
    kind,
    issue: Some(n),
    title: None,
    text: "\{seen}\n\nWhy it matters: \{why}",
  })
}

///|
/// The report's own proposal followed by each entry in its list.
fn asked_writes(report : Json) -> Array[Json] {
  let asks = []
  if report is { "tracker": _, .. } {
    asks.push(report)
  }
  if report is { "tracker_writes": Array(entries), .. } {
    asks.append(entries)
  }
  asks
}

///|
/// Keep proposals and attach their receipts in the same transaction as
/// the report. A rejected proposal does not hide others in the turn.
fn propose(
  tx : @db.Tx,
  turn : Turn,
  report : Json,
  result : Json,
) -> Json raise {
  let receipts = []
  for i, json in asked_writes(report) {
    let key = "runner-\{turn.number}" + (if i == 0 { "" } else { "-\{i + 1}" })
    turn.keep_write(tx, json, report, key, field(result, "runner"))
    receipts.push(receipt(tx, key))
  }
  if !receipts.is_empty() && result is Object(fields) {
    fields["tracker"] = Json::array(receipts)
  }
  result
}

///|
/// An outstanding proposal bars a duplicate. A director taking it ends
/// that hold. Only comments actually sent are barred after settlement.
fn asked_before(
  tx : @db.Tx,
  id : String,
  checkout : String,
  ask : Ask,
) -> String? raise {
  match ask {
    { kind: "comment", issue: Some(n), text, .. } =>
      if tx
        .query(
          "SELECT 1 FROM actions WHERE id=? AND checkout=? AND kind='comment' AND issue=? AND text=? AND status IN ('done',\{unsettled})",
          [Text(id), Text(checkout), Int(n), Text(text)],
        )
        .is_empty() {
        None
      } else {
        Some("the same evidence for \{checkout}#\{n} was already requested")
      }
    { title: Some(title), .. } =>
      tx
      .query(
        "SELECT title,status FROM actions WHERE id=? AND checkout=? AND kind='open' AND title IS NOT NULL AND status IN ('held',\{unsettled})",
        [Text(id), Text(checkout)],
      )
      .iter()
      .find_first(r => normal(r.text(0)) == normal(title))
      .map(r => "this mandate already has a \{r.text(1)} repair with this title")
    _ => None
  }
}

///|
/// Record one proposal or its refusal for the director.
fn Turn::keep_write(
  self : Turn,
  tx : @db.Tx,
  json : Json,
  report : Json,
  key : String,
  outcome : String,
) -> Unit raise {
  let b = self.plan.brief
  let at = @jobs.clock(tx)
  let mut checkout = ""
  let mut lessens : String? = None
  let checked = if outcome is ("rejected" | "superseded") {
    Err("the turn's report was not applied")
  } else if !may_write(tx, b.id) {
    Err("the mandate is not enrolled, validating and active")
  } else if field(json, "tracker") == "answer" {
    Err(
      "the earlier tracker is archived, propose the current work with tracker open",
    )
  } else if asked(tx, b.id, self.plan.due_reason, self.number) is Some(_) &&
    !(report is { "research": { "decision": "accepted", .. }, .. }) {
    // A citation alone cannot justify a repair (docs/adr/0029).
    Err(
      "test the research locally first and propose the repair with the accepted result",
    )
  } else {
    let named = field(json, "tracker_checkout")
    let known = known_checkouts(tx, b.id)
    let project = if named == "" && known.is_empty() {
      Ok("current project")
    } else {
      target(named, home_checkouts(tx, b.id), known, owned_words(b))
    }
    match project {
      Err(why) => Err(why)
      Ok(c) => {
        checkout = c
        match ask(json, c, follows(tx, b.id)) {
          Err(why) => Err(why)
          Ok(a) =>
            match (asked_before(tx, b.id, c, a), lessened(tx, b.id, c, json)) {
              (Some(why), _) | (None, Err(why)) => Err(why)
              (None, Ok(said)) => {
                lessens = said
                Ok(a)
              }
            }
        }
      }
    }
  }
  let marker = fingerprint("\{b.id}\n\{key}\n\{at}")
  let kept = checked.to_option()
  let whose = match lessens {
    None => ""
    Some("none") => "\n\nLessens the harm to no mandate."
    Some(harm) => "\n\nLessens the harm to a mandate: \{harm}."
  }
  let status = if kept is None { "refused" } else { "planned" }
  tx.execute(
    "INSERT INTO actions(key,id,turn,checkout,kind,issue,title,text,body,marker,status,job,runner,prepared,ended,detail,lessens) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
    [
      Text(key),
      Text(b.id),
      Int(self.number),
      Text(checkout),
      Text(kept.map_or(clip(field(json, "tracker"), 20), a => a.kind)),
      value(kept.bind(a => a.issue).map(n => @moondb.Value::Int(n))),
      value(kept.bind(a => a.title).map(t => @moondb.Value::Text(t))),
      value(kept.map(a => @moondb.Value::Text(a.text))),
      value(kept.map(a => @moondb.Value::Text(a.text + whose))),
      Text(marker),
      Text(status),
      Text(self.job.id),
      Int(@jobs.pid()),
      Int64(at),
      if kept is None {
        Int64(at)
      } else {
        Null
      },
      match checked {
        Err(why) => Text(why)
        Ok(_) => Null
      },
      value(lessens.map(h => @moondb.Value::Text(h))),
    ],
  )
  tx.change(kind="tracker", id=key, from=None, to=Some(ToJson::to_json(status)))
}

///|
/// A column's value, `NULL` for none.
fn value(v : @moondb.Value?) -> @moondb.Value {
  v.unwrap_or(Null)
}

///|
/// Record a decision only if the proposal still has the expected status.
/// Leave the historical issue number and receipt marker intact.
fn conclude(
  tx : @db.Tx,
  key : String,
  from : String,
  status : String,
  detail : String,
) -> Unit raise {
  tx.execute(
    "UPDATE actions SET status=?,detail=?,ended=? WHERE key=? AND status=?",
    [
      Text(status),
      Text(detail),
      if status == "uncertain" {
        Null
      } else {
        Int64(@jobs.clock(tx))
      },
      Text(key),
      Text(from),
    ],
  )
  if changes(tx) == 0 {
    return
  }
  tx.change(
    kind="tracker",
    id=key,
    from=Some(ToJson::to_json(from)),
    to=Some(ToJson::to_json(status)),
  )
}

///|
/// Record the director taking the plan, or resolving an uncertain historic
/// write. Neither counts as a task completed.
fn resolve_actions(tx : @db.Tx, turn : String) -> Int32 raise {
  let rows = tx.query(
    "SELECT key,COALESCE(detail,''),status FROM actions WHERE turn=? AND status IN ('uncertain','planned')",
    [Text(turn)],
  )
  for r in rows {
    if r.text(2) == "planned" {
      conclude(tx, r.text(0), "planned", "taken", "taken by the director")
    } else {
      conclude(tx, r.text(0), "uncertain", "resolved", r.text(1))
    }
  }
  rows.length()
}

///|
/// A previous build may finish preparing a write after migration. Once
/// its lease ends, keep an interrupted submission uncertain. Never resend.
fn settle(job : @jobs.Job) -> Unit raise {
  guard job.store.read(writes_open) else { return }
  job.store.write(dry_run=false, tx => {
    for
      row in tx.query(
        "SELECT key,status,job,runner FROM actions WHERE status IN ('prepared','sending')",
        [],
      ) {
      if !row.is_null(2) &&
        !row.is_null(3) &&
        @jobs.owns(tx, row.text(2), row.int(3)) {
        continue
      }
      if row.text(1) == "prepared" {
        conclude(
          tx,
          row.text(0),
          "prepared",
          "withdrawn",
          "the tracker retired before this write was sent",
        )
      } else {
        conclude(
          tx,
          row.text(0),
          "sending",
          "uncertain",
          "its runner ended mid-call, never resent",
        )
      }
    }
  })
  |> ignore
}

///|
/// The writes unsettled and the last 20, newest first.
fn tracker_status(tx : @db.Tx) -> Json raise {
  Json::array(
    tx
    .query(
      (
        $|SELECT key,id,turn,checkout,kind,issue,status,detail,marker,prepared,ended FROM actions
        $|WHERE ended IS NULL OR rowid IN (SELECT rowid FROM actions ORDER BY rowid DESC LIMIT 20)
        $|ORDER BY rowid DESC
      ),
      [],
    )
    .map(fn(r) -> Json raise {
      {
        "key": ToJson::to_json(r.text(0)),
        "id": ToJson::to_json(r.text(1)),
        "turn": ToJson::to_json(r.int(2)),
        "checkout": ToJson::to_json(r.text(3)),
        "kind": ToJson::to_json(r.text(4)),
        "issue": number_at(r, 5),
        "status": ToJson::to_json(r.text(6)),
        "detail": text_at(r, 7),
        "marker": ToJson::to_json(r.text(8)),
        "prepared_ms": number_at(r, 9),
        "ended_ms": number_at(r, 10),
      }
    }),
  )
}

///|
/// The receipts of the writes turn `turn` asked for.
fn receipts(tx : @db.Tx, turn : Int32) -> Array[Json] raise {
  tx
  .query("SELECT key FROM actions WHERE turn=? ORDER BY rowid", [Int(turn)])
  .map(r => receipt(tx, r.text(0)))
}

///|
/// The write `key` as a pass answers it.
fn receipt(tx : @db.Tx, key : String) -> Json raise {
  guard tx
    .query(
      "SELECT status,issue,detail,checkout,kind FROM actions WHERE key=?",
      [Text(key)],
    )
    .get(0)
    is Some(r) else {
    return Json::null()
  }
  {
    "key": ToJson::to_json(key),
    "kind": ToJson::to_json(r.text(4)),
    "checkout": ToJson::to_json(r.text(3)),
    "status": ToJson::to_json(r.text(0)),
    "issue": number_at(r, 1),
    "detail": text_at(r, 2),
  }
}
