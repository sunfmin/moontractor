///|
/// How a criterion is read (docs/adr/0087): which way is better, and the
/// JSON-lines file its values are in, at a ref of a local repository.
priv struct Reading {
  id : String
  criterion : String
  better : String
  unit : String?
  source : Source?
  /// The file as last read, by git's name of its content.
  blob : String?
  unread : String?
}

///|
#derive(ToJson, @json.FromJson)
priv struct Source {
  repo : String
  git_ref : String
  file : String
  value_field : String
  subject_field : String?
  time_field : String?
}

///|
/// The readings of mandate `b`'s criteria as they are now, by their words:
/// one of a criterion a steer dropped is none.
fn readings(tx : @db.Tx, b : @core.Brief) -> Array[Reading] raise {
  tx
  .query(
    "SELECT criterion,better,unit,source,blob,unread FROM readings WHERE id=?",
    [Text(b.id)],
  )
  .map(r => {
    id: b.id,
    criterion: r.text(0),
    better: r.text(1),
    unit: opt_text(r, 2),
    source: opt_text(r, 3).map(s => @json.from_json(@json.parse(s))),
    blob: opt_text(r, 4),
    unread: opt_text(r, 5),
  })
  .filter(r => b.criteria.contains(r.criterion))
}

///|
/// A row's value, what it was made on and when, and what tells it from the
/// file's other rows: that, not its place, so a file rewritten adds none.
priv struct Row {
  mark : String
  value : Double
  subject : String?
  at : Int64?
}

///|
/// The most rows of a file kept as one series: the newest.
const ROWS_READ : Int32 = 1000

///|
/// The rows of `text` that hold the value `s` names.
fn Source::rows(self : Source, text : String) -> Array[Row] {
  let fields : Array[String] = self.value_field
    .split(" - ")
    .map(f => f.trim().to_owned())
    .collect()
  let number = (row : Json, name : String) => {
    if property(row, name) is Number(n, ..) {
      Some(n)
    } else {
      None
    }
  }
  let same : Map[String, Int32] = Map([])
  let out = []
  for l in text.split("\n") {
    let row = parse_json(l.to_owned())
    guard number(row, fields[0]) is Some(first) else { continue }
    let value = fields[1:]
      .iter()
      .fold(init=first, (v, f) => v - number(row, f).unwrap_or(0.0))
    let subject = self.subject_field
      .map(f => label(row, f))
      .filter(s => s != "")
    let at = self.time_field.bind(f => number(row, f)).map(t => t.to_int64())
    let named = "\{subject.unwrap_or("")}@\{at.map_or("", t => t.to_string())}"
    let nth = same.get(named).unwrap_or(0) + 1
    same[named] = nth
    out.push({ mark: "\{named}#\{nth}", value, subject, at, })
  }
  out[(out.length() - ROWS_READ).max(0):].to_owned()
}

///|
/// Read each source of the mandates `of_id` or, with none, of every
/// enrolled one, with git and no model: only a file whose content changed.
async fn read_sources(store : @db.Store, of_id? : String) -> Unit {
  let due = store.read(tx => {
    tx
    .query(
      "SELECT DISTINCT id FROM readings WHERE source IS NOT NULL AND (id=?1 OR (?1 IS NULL AND id IN (SELECT id FROM enrollment)))",
      [of_id.map_or(Null, id => Text(id))],
    )
    .filter_map(r => latest(tx, r.text(0), now(tx)))
    .filter(b => !b.ended())
    .map(b => readings(tx, b))
    .flatten()
  })
  for r in due {
    guard r.source is Some(s) else { continue }
    let git = async fn(args : Array[String]) {
      match exec("git", ["-C", s.repo, ..args], timeout_ms=15000) {
        Some(ran) if ran.exit_code == 0 => Some(ran.stdout_text())
        _ => None
      }
    }
    let name = "\{s.git_ref}:\{s.file}"
    let blob = git(["rev-parse", "--verify", "--quiet", name]).map(b => {
      b.trim().to_owned()
    })
    if blob is Some(_) && blob == r.blob {
      continue
    }
    let rows = match blob {
      None => None
      Some(b) => git(["cat-file", "blob", b]).map(text => s.rows(text))
    }
    let unread = match rows {
      None => Some("git gives no \{name} in \{s.repo}")
      Some([]) => Some("no row of \{name} holds a number \{s.value_field}")
      _ => None
    }
    if unread is Some(_) && unread == r.unread {
      continue
    }
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE readings SET blob=?,unread=? WHERE id=? AND criterion=? AND source=?",
        [
          if unread is None {
            blob.map_or(Null, b => Text(b))
          } else {
            Null
          },
          unread.map_or(Null, u => Text(u)),
          Text(r.id),
          Text(r.criterion),
          Text(ToJson::to_json(s).stringify()),
        ],
      )
      // Read another way meanwhile, or not at all.
      if changes(tx) == 1 && rows is Some(rows) {
        for row in rows {
          observe_goal(
            tx,
            r.id,
            r.criterion,
            row.mark,
            row.at.unwrap_or(now(tx)),
            value=Some(row.value),
            subject=row.subject,
          )
        }
        judge(tx, r)
      }
    })
    |> ignore
  }
}

///|
/// Keep one observation of a criterion beside those before it. The same
/// one read again takes the value its source gives now.
fn observe_goal(
  tx : @db.Tx,
  id : String,
  criterion : String,
  mark : String,
  at : Int64,
  value~ : Double?,
  subject~ : String?,
  met? : Bool,
) -> Unit raise {
  tx.execute(
    "INSERT INTO observations(id,criterion,mark,at,value,subject,met) VALUES(?,?,?,?,?,?,?) ON CONFLICT(id,criterion,mark) DO UPDATE SET value=excluded.value",
    [
      Text(id),
      Text(criterion),
      Text(mark),
      Int64(at),
      value.map_or(Null, v => Double(v)),
      subject.map_or(Null, s => Text(s)),
      met.map_or(Null, m => Int(if m { 1 } else { 0 })),
    ],
  )
}

///|
/// The values of a criterion's series, each with what it was made on, the
/// oldest first.
fn series(
  tx : @db.Tx,
  id : String,
  criterion : String,
) -> Array[(Double, String)] raise {
  tx
  .query(
    "SELECT value,COALESCE(subject,datetime(at,'unixepoch')) FROM observations WHERE id=? AND criterion=? AND value IS NOT NULL ORDER BY at,serial",
    [Text(id), Text(criterion)],
  )
  .map(r => (r.double(0), r.text(1)))
}

///|
/// The kinds of turn for the worse told to the person: a quantity that got
/// worse, and a verified criterion that failed.
let turned_worse : String = "worse"

///|
let turned_unmet : String = "unmet"

///|
/// Compare a criterion's series (`@core.worsened`): one that got worse is
/// to be told, once, until it has recovered.
fn judge(tx : @db.Tx, r : Reading) -> Unit raise {
  let values = series(tx, r.id, r.criterion)
  match @core.worsened(values.map(v => v.0), lower=r.better == "lower") {
    None => end_turning(tx, r.id, r.criterion, turned_worse)
    Some(w) => {
      let of = (span : (Int32, Int32)) => {
        "\{values[span.0].1} to \{values[span.1].1}"
      }
      turn_worse(tx, r.id, r.criterion, turned_worse, {
        "now": Json::number(w.now),
        "now_of": Json::string(of(w.now_of)),
        "best": Json::number(w.best),
        "best_of": Json::string(of(w.best_of)),
        "unit": Json::string(r.unit.unwrap_or("")),
      })
    }
  }
}

///|
/// A criterion turned for the worse: one row until it recovers, its figures
/// kept up while it is untold.
fn turn_worse(
  tx : @db.Tx,
  id : String,
  criterion : String,
  kind : String,
  said : Json,
) -> Unit raise {
  tx.execute(
    "INSERT INTO turnings(id,criterion,kind,said,due) VALUES(?,?,?,?,?) ON CONFLICT(id,criterion,kind) DO UPDATE SET said=excluded.said WHERE told IS NULL",
    [
      Text(id),
      Text(criterion),
      Text(kind),
      Text(said.stringify()),
      Int64(@jobs.clock(tx)),
    ],
  )
}

///|
fn end_turning(
  tx : @db.Tx,
  id : String,
  criterion : String,
  kind : String,
) -> Unit raise {
  tx.execute("DELETE FROM turnings WHERE id=? AND criterion=? AND kind=?", [
    Text(id),
    Text(criterion),
    Text(kind),
  ])
}

///|
/// Keep what report `verb` under `key`, applied as `after`, observed of
/// the goal, and compare it. Where the runner reads a source,
/// that alone gives the series its values.
fn observe_report(
  tx : @db.Tx,
  verb : @core.MandateVerb,
  key : String,
  after : @core.Brief,
  agent_failed~ : Bool,
) -> Unit raise {
  guard verb
    is Report(check~, withdraw~, measured~, value~, subject~, failed~, ..) else {
    return
  }
  let id = after.id
  let known = readings(tx, after)
  for i, criterion in after.criteria {
    let n = i + 1
    let met = if withdraw == Some(n) {
      Some(false)
    } else if check == Some(n) {
      Some(!agent_failed)
    } else {
      None
    }
    let valued = value is Some(_) &&
      (if measured is None { check } else { measured }) == Some(n)
    guard met is Some(_) || valued else { continue }
    let reading = known.iter().find_first(r => r.criterion == criterion)
    let value = if valued && !(reading is Some({ source: Some(_), .. })) {
      value.map(v => @string.parse_double(v))
    } else {
      None
    }
    let held = met_on(tx, id, criterion)
    observe_goal(
      tx,
      id,
      criterion,
      "report:" + key,
      now(tx),
      value~,
      subject~,
      met?,
    )
    if reading is Some(r) && value is Some(_) {
      judge(tx, r)
    }
    match met {
      Some(true) => end_turning(tx, id, criterion, turned_unmet)
      Some(false) if held is Some(met_on) =>
        turn_worse(tx, id, criterion, turned_unmet, {
          "why": Json::string(failed.unwrap_or("")),
          "subject": Json::string(subject.unwrap_or("")),
          "met_on": Json::string(met_on),
        })
      _ => ()
    }
  }
}

///|
/// What a criterion last judged met was observed on, with its value, or its
/// date. None when it was last judged not met, or never.
fn met_on(tx : @db.Tx, id : String, criterion : String) -> String? raise {
  tx
  .query(
    "SELECT COALESCE(subject,date(at,'unixepoch'))||COALESCE(', '||CAST(value AS TEXT),''),met FROM observations WHERE id=? AND criterion=? AND met IS NOT NULL ORDER BY at DESC,serial DESC LIMIT 1",
    [Text(id), Text(criterion)],
  )
  .get(0)
  .filter(r => r.int(1) == 1)
  .map(r => r.text(0))
}

///|
/// The checks of `b` whose criterion was observed again since its pass.
fn superseded(tx : @db.Tx, b : @core.Brief) -> Array[Int32] raise {
  let out = []
  for i, criterion in b.criteria {
    if b.verified_at(i + 1) is Some(at) &&
      !tx
      .query("SELECT 1 FROM observations WHERE id=? AND criterion=? AND at>?", [
        Text(b.id),
        Text(criterion),
        Double(at),
      ])
      .is_empty() {
      out.push(i + 1)
    }
  }
  out
}

///|
/// Brief `b` as a turn and a reader are given it (`@core.Brief::told`), with
/// each criterion's series: its latest value, never an older one as so now.
fn told_brief(tx : @db.Tx, b : @core.Brief) -> Json raise {
  let json = b.told(superseded(tx, b), at => {
    let r = tx.query(
        "SELECT COUNT(*),COUNT(DISTINCT subject) FROM observations WHERE id=? AND at>?",
        [Text(b.id), Double(at)],
      )[0]
    (r.int(0), r.int(1))
  })
  let measured : Array[Json] = []
  for r in readings(tx, b) {
    let values = series(tx, r.id, r.criterion)
    let entry : Map[String, Json] = {
      "check": ToJson::to_json(b.criteria.search(r.criterion).unwrap() + 1),
      "better": Json::string(r.better),
      "observations": ToJson::to_json(values.length()),
    }
    if values.last() is Some((value, subject)) {
      entry["latest"] = Json::number(value)
      entry["latest_of"] = Json::string(subject)
    }
    if r.unit is Some(u) {
      entry["unit"] = Json::string(u)
    }
    if r.unread is Some(why) {
      entry["unread"] = Json::string(why)
    }
    measured.push(Json::object(entry))
  }
  if !measured.is_empty() && json is Object(fields) {
    fields["measured"] = Json::array(measured)
  }
  json
}

///|
/// What turned for the worse of `b`'s criteria and is not told yet, said to
/// turn `number`'s conversation: the first thing in its message.
fn turnings_said(
  tx : @db.Tx,
  b : @core.Brief,
  number : Int32,
  zh : Bool,
) -> String? raise {
  let parts = []
  for
    r in tx.query(
      "SELECT criterion,kind,said FROM turnings WHERE id=? AND told IS NULL ORDER BY due",
      [Text(b.id)],
    ) {
    guard b.criteria.search(r.text(0)) is Some(i) else { continue }
    let said = @json.parse(r.text(2))
    let n = i + 1
    let figure = (name : String) => {
      let v = @string.parse_double(label(said, name)) catch { _ => 0.0 }
      let short = (v * 100.0).round() / 100.0
      "\{short} \{label(said, "unit")}".trim().to_owned()
    }
    let on = label(said, "subject")
    parts.push(
      match (r.text(1) == turned_worse, zh) {
        (true, true) =>
          "任务 \{b.id} 的第 \{n} 条标准变差了：最近 10 次的中位数是 \{figure("now")}（\{label(said, "now_of")}），之前最好时是 \{figure("best")}（\{label(said, "best_of")}）。"
        (true, false) =>
          "Criterion \{n} of \{b.id} got worse: the median of its newest 10 is \{figure("now")} (\{label(said, "now_of")}), against \{figure("best")} at its best (\{label(said, "best_of")})."
        (false, true) =>
          "任务 \{b.id} 的第 \{n} 条标准曾经达到（\{label(said, "met_on")}），现在没有达到\{if on == "" { "" } else { "（\{on}）" }}：\{sentence(true, label(said, "why"))}"
        (false, false) =>
          "Criterion \{n} of \{b.id} was met (\{label(said, "met_on")}) and is not now\{if on == "" { "" } else { " (\{on})" }}: \{sentence(false, label(said, "why"))}"
      },
    )
  }
  guard !parts.is_empty() else { return None }
  tx.execute("UPDATE turnings SET shown=? WHERE id=? AND told IS NULL", [
    Int(number),
    Text(b.id),
  ])
  parts.push(
    if zh {
      "先把这件事连同数字告诉对方，再查原因。"
    } else {
      "Tell the person this first, with its figures, then find why."
    },
  )
  Some(parts.join(if zh { "" } else { " " }))
}

///|
/// Hold what turned for the worse of mandate `id`, untold, at least `wait`
/// ms more: its delivery was put off.
fn put_off_turnings(tx : @db.Tx, id : String, wait : Int64) -> Unit raise {
  tx.execute("UPDATE turnings SET due=MAX(due,?) WHERE id=? AND told IS NULL", [
    Int64(@jobs.clock(tx) + wait),
    Text(id),
  ])
}

///|
/// What turn `number` said turned for the worse is told, never again until
/// it has recovered.
fn told_turnings(tx : @db.Tx, id : String, number : Int32) -> Unit raise {
  tx.execute("UPDATE turnings SET told=shown WHERE id=? AND shown=?", [
    Text(id),
    Int(number),
  ])
}

///|
/// `mandate measure`: how a criterion is read, kept until it is said again,
/// off, or a steer changes the criterion's words; its source read at once.
async fn measure(store : @db.Store, verb : @core.MandateVerb) -> @core.Answer {
  guard verb
    is Measure(
      id~,
      revision~,
      dry_run~,
      check~,
      unit~,
      better~,
      repo~,
      git_ref~,
      file~,
      value_field~,
      subject_field~,
      time_field~,
      off~,
    ) else {
    return @core.Answer::usage("expected mandate measure")
  }
  let source = match (repo, git_ref, file, value_field) {
    (Some(repo), Some(git_ref), Some(file), Some(value_field)) =>
      Some({
        repo: absolute(repo),
        git_ref,
        file,
        value_field,
        subject_field,
        time_field,
      })
    _ => None
  }
  let any = [repo, git_ref, file, value_field, subject_field, time_field]
    .iter()
    .any(x => x is Some(_))
  if (any && source is None) ||
    git_ref is Some("" | ['-', ..]) ||
    !(off || better is Some("lower" | "higher")) {
    return @core.Answer::usage(
      "give --better lower or higher, and for a source all of --repo, --git-ref, --file and --value-field",
    )
  }
  let refused = store.write(dry_run~, tx => {
      guard latest(tx, id, now(tx)) is Some(b) &&
        b.revision == revision &&
        !b.ended() &&
        check is Some(n) &&
        b.criteria.get(n - 1) is Some(criterion) else {
        return Some(
          @core.Answer::usage(
            "read the mandate and supply its current revision, and --check with one of its criteria",
          ),
        )
      }
      let same = readings(tx, b)
        .iter()
        .find_first(r => r.criterion == criterion)
      if same is Some(r) &&
        !off &&
        Some(r.better) == better &&
        r.unit == unit &&
        ToJson::to_json(r.source) == ToJson::to_json(source) {
        return None
      }
      if off {
        tx.execute("DELETE FROM readings WHERE id=? AND criterion=?", [
          Text(id),
          Text(criterion),
        ])
      } else if better is Some(better) {
        // Another file's values are another series.
        if ToJson::to_json(same.bind(r => r.source)) != ToJson::to_json(source) {
          tx.execute(
            "DELETE FROM observations WHERE id=? AND criterion=? AND mark NOT LIKE 'report:%'",
            [Text(id), Text(criterion)],
          )
        }
        tx.execute(
          "INSERT OR REPLACE INTO readings(id,criterion,better,unit,source) VALUES(?,?,?,?,?)",
          [
            Text(id),
            Text(criterion),
            Text(better),
            unit.map_or(Null, u => Text(u)),
            source.map_or(Null, s => Text(ToJson::to_json(s).stringify())),
          ],
        )
      }
      end_turning(tx, id, criterion, turned_worse)
      if better is Some(better) && !off {
        judge(tx, {
          id,
          criterion,
          better,
          unit,
          source,
          blob: None,
          unread: None,
        })
      }
      tx.change(
        kind="reading",
        id~,
        from=None,
        to=Some(ToJson::to_json(@core.Request::Mandate(verb))),
      )
      None
    }).0
  if refused is Some(answer) {
    return answer
  }
  if !dry_run {
    read_sources(store, of_id=id)
  }
  mandate(store, Show(id~))
}
