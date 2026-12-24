///|
/// What became of a question a report gave (docs/adr/0085).
priv enum Fate {
  /// Queued under its number, with the open question that gave way to it.
  Queued(Int64, Candidate?)
  /// Merged into the question of this number.
  Merged(Int64)
  /// Refused, and why; the question it repeats, or its own number, when it
  /// has one.
  Refused(Int64?, String)
}

///|
/// The report field naming the queued questions its giver still wants
/// asked, by number (docs/adr/0085).
let hold_field : String = "hold"

///|
/// How many landings after a question was given, or last held, make its
/// subject one that moved on, whatever it names: several releases' worth.
const LANDINGS_MOVED : Int32 = 50

///|
/// How many questions a full queue's refusal names: the lowest ranked.
const ROOM_NAMED : Int32 = 3

///|
/// `f` as `runner answer` says it of `question`.
fn Fate::show(self : Fate, question : String) -> Json {
  let out : Map[String, Json] = { "question": Json::string(question) }
  let number = (n : Int64) => Json::number(n.to_double())
  match self {
    Queued(n, out_of) => {
      out["became"] = "queued"
      out["number"] = number(n)
      if out_of is Some(c) {
        out["put_out"] = {
          "number": number(c.serial),
          "question": Json::string(c.question),
          "why": "the queue is full and it ranked lowest: give it again, with new evidence if you have any, when it still matters",
        }
      }
    }
    Merged(n) => {
      out["became"] = "merged"
      out["into"] = number(n)
    }
    Refused(n, why) => {
      out["became"] = "refused"
      if n is Some(n) {
        out["number"] = number(n)
      }
      out["why"] = Json::string(why)
    }
  }
  Json::object(out)
}

///|
/// Queue the questions report `json` of mandate `b`'s turn `turn` gives, and
/// keep and answer what became of each. Done as the report is received, once:
/// whatever becomes of the report, its giver has been told. Those it says it
/// holds are asked about no more until something moves on again; those it
/// answers take no place.
fn intake(
  tx : @db.Tx,
  b : @core.Brief,
  turn : Int32,
  json : Json,
  explores~ : Bool,
) -> Array[Json] raise {
  let at = @jobs.clock(tx)
  let out : Array[Json] = []
  if json is Object(obj) && obj.get(hold_field) is Some(given) {
    let held = if given is Array(all) { all } else { [given] }
    for n in held {
      let known = n is Number(d, ..) &&
        !tx
        .query(
          "UPDATE backlog SET held=? WHERE id=? AND serial=? AND state='open' RETURNING serial",
          [Int64(at), Text(b.id), Int64(d.to_int64())],
        )
        .is_empty()
      out.push(
        if known {
          { "number": n, "became": "held" }
        } else {
          {
            "number": n,
            "became": "refused",
            "why": "hold lists open questions by number, and this is none",
          }
        },
      )
    }
  }
  let resolves = if json is { "resolved_problems": Array(all), .. } {
    all.map(e => clipped(e, "problem", 80))
  } else {
    []
  }
  if json is { "resolved": true, .. } && field(json, "failed") == "" {
    resolves.push(clipped(json, "problem", 80))
  }
  let leaving = answers(tx, b.id, json).unwrap_or(Map([])).keys().collect()
  for entry in proposed(json, at, b.criteria.length()) {
    let (question, fate) = match entry {
      Err((question, why)) => (question, Fate::Refused(None, why))
      Ok(c) if !explores =>
        (
          c.question,
          Fate::Refused(
            None,
            "this mandate explores nothing: `runner status` shows the rule",
          ),
        )
      Ok(c) => (c.question, take(tx, b.id, c, resolves~, leaving~))
    }
    out.push(fate.show(question))
  }
  tx.execute("UPDATE attempts SET questions=? WHERE turn=?", [
    Text(Json::array(out).stringify()),
    Int(turn),
  ])
  out
}

///|
/// Keep mandate `id`'s open questions to `OPEN_KEPT`, now that `serial` is
/// queued: past it the lowest ranked goes, the newcomer among them, kept as
/// refused with why. The runner's own experiments take no place, nor do
/// those `leaving` with the same report.
fn make_room(
  tx : @db.Tx,
  id : String,
  serial : Int64,
  leaving : Array[Int64],
) -> Fate raise {
  let open = open_questions(tx, id).filter(c => {
    c.source != "research" && !leaving.contains(c.serial)
  })
  let refuse = (n : Int64, why : String) => {
    tx.execute("UPDATE backlog SET state='refused',fate=? WHERE serial=?", [
      Text(why),
      Int64(n),
    ])
  }
  guard open.length() > OPEN_KEPT && open.last() is Some(lowest) else {
    return Queued(serial, None)
  }
  if lowest.serial != serial {
    refuse(lowest.serial, "it gave way to question \{serial}, the queue full")
    reset_to_wait(tx, id, Lead(lowest.serial))
    return Queued(serial, Some(lowest))
  }
  let others = open[:open.length() - 1]
  let lowest = others[others.length() - ROOM_NAMED:]
    .iter()
    .map(c => {
      let moved = if c.moved == "" { "" } else { " (since then \{c.moved})" }
      "\{c.serial} “\{line(c.question, 80)}”\{moved}"
    })
    .collect()
    .join("; ")
  let why = "the queue is full, \{OPEN_KEPT} open, each ranked above it. One of these would have to go first: \{lowest}. Settle one by its number in answered, with why it no longer matters, and give this again in the same report"
  refuse(serial, why)
  Refused(Some(serial), why)
}

///|
/// What moved on for a question of mandate `id` whose words are `text`,
/// since `since` ms: a landing it names, or `LANDINGS_MOVED` of any; empty
/// when neither. Read from the landings kept, with no model.
fn moved_since(
  tx : @db.Tx,
  id : String,
  text : String,
  since : Int64,
) -> String raise {
  for number in numbers_in(text) {
    for
      r in tx.query(
        "SELECT topic,sha FROM landings WHERE id=? AND substr(topic,instr(topic,'#'))=? AND at>?",
        [Text(id), Text(number), Int64(since)],
      ) {
      let (topic, sha) = (r.text(0), r.text(1))
      if names_landing(
          text,
          topic,
          sha,
          rivals(tx, id, topic, sha, @jobs.clock(tx)),
        ) {
        return "\{topic} landed"
      }
    }
  }
  let n = tx.query("SELECT COUNT(*) FROM landings WHERE id=? AND at>?", [
    Text(id),
    Int64(since),
  ])[0].int(0)
  if n >= LANDINGS_MOVED {
    "\{n} changes landed"
  } else {
    ""
  }
}

///|
/// What paces mandate's questions (docs/adr/0085): when the last was told,
/// if any was, when its last turn ended, and until when the explorations in
/// a row that found nothing slow it.
priv struct Pace {
  now : Int64
  asked : Int64?
  first : Int64
  last : Int64
  slow_until : Int64
}

///|
/// How long a slowdown lasts after the exploration that brought it, unless
/// another finds nothing: it ends with time alone.
const SLOW_ENDS_MS : Int64 = 86400000L

///|
/// How long a question whose time has come waits for a turn that goes out
/// anyway, before it goes with any, or alone.
const PATIENCE_MS : Int64 = 21600000L

///|
/// How many of a mandate's latest turns are read for its last exploration.
const PACE_TURNS : Int32 = 200

///|
/// Mandate `id`'s pace, `quiet` explorations in a row having found nothing
/// and `last_turn` its last turn.
fn pace_of(
  tx : @db.Tx,
  id : String,
  quiet : Int32,
  last_turn : Int32,
) -> Pace raise {
  let now = @jobs.clock(tx)
  let explored = tx
    .query(
      "SELECT ended FROM (SELECT turn,ended,wake,outcome FROM attempts WHERE id=? ORDER BY turn DESC LIMIT \{PACE_TURNS}) WHERE ended IS NOT NULL AND wake LIKE ? AND outcome NOT IN ('deferred','undelivered','superseded') ORDER BY turn DESC LIMIT 1",
      [Text(id), Text(exploration_why + "%")],
    )
    .get(0)
    .map(r => r.int64(0))
  let told = opt_int64(
    tx.query("SELECT MAX(told) FROM backlog WHERE id=?", [Text(id)])[0],
    0,
  )
  let ended = (sql : String, arg : @moondb.Value) => {
    tx.query(sql, [arg]).get(0).map_or(now, r => r.int64(0))
  }
  {
    now,
    asked: match (explored, told) {
      (Some(a), Some(b)) => Some(a.max(b))
      (a, None) => a
      (None, b) => b
    },
    first: ended(
      "SELECT ended FROM attempts WHERE id=? AND ended IS NOT NULL ORDER BY turn LIMIT 1",
      Text(id),
    ),
    last: ended(
      "SELECT ended FROM attempts WHERE turn=? AND ended IS NOT NULL",
      Int(last_turn),
    ),
    // Counted from an exploration, never from a question told along.
    slow_until: match explored {
      Some(at) if quiet >= SLOW_AFTER => at + SLOW_ENDS_MS
      _ => 0L
    },
  }
}

///|
/// Whether explorations that found nothing slow its questions now.
fn Pace::slowed(self : Pace) -> Bool {
  self.now < self.slow_until
}

///|
/// When question `c`'s time comes, to go with a turn that goes out anyway:
/// by its benefit after the last question told and after it was given;
/// slowed, 6 hours after that last one. No turn for other work moves it.
fn Pace::due(self : Pace, c : Candidate) -> Int64 {
  // A question chosen now was seen at 0.
  let given = if c.seen > 0L { c.seen } else { self.first }
  let due = self.asked.unwrap_or(given).max(c.seen) + benefit_wait(c)
  match self.asked {
    Some(asked) if self.slowed() =>
      due.max((asked + SLOWED_MS).min(self.slow_until))
    _ => due
  }
}

///|
/// When question `c` goes in a message of its own: once its time has come
/// and the mandate has rested as long as its benefit asks, or, however busy,
/// `PATIENCE_MS` after its time.
fn Pace::alone(self : Pace, c : Candidate) -> Int64 {
  let due = self.due(c)
  due.max((self.last + benefit_wait(c)).min(due + PATIENCE_MS))
}

///|
/// How long question `c` waits, by its benefit.
fn benefit_wait(c : Candidate) -> Int64 {
  if c.value >= 2 {
    HIGH_LEAD_MS
  } else {
    LEAD_MS
  }
}

///|
/// Whether this turn tells routine news: linked evidence with no words of a
/// person's that no message has named yet, which have the turn to themselves.
fn Turn::routine(self : Turn, tx : @db.Tx) -> Bool raise {
  self.plan.due_reason.has_prefix(linked_evidence_prefix) &&
  tx
  .query("SELECT 1 FROM requests WHERE id=? AND named=0 AND turn IS NULL", [
    Text(self.plan.brief.id),
  ])
  .is_empty()
}

///|
/// Of `open`, best first, the question this turn takes along though it does
/// not work on its problem: one whose time has come, on routine news; one
/// that waited `PATIENCE_MS` more, on any. One that asks for research goes
/// alone (docs/adr/0029), as does a lead about the code's structure
/// (docs/adr/0071); one that moved on is asked about first.
fn Turn::aside(
  self : Turn,
  tx : @db.Tx,
  open : Array[Candidate],
) -> Candidate? raise {
  let id = self.plan.brief.id
  let pace = pace_of(tx, id, self.plan.quiet, self.plan.last_turn)
  let routine = self.routine(tx)
  let unasked = unasked(tx, id, open)
  open
  .iter()
  .find_first(c => {
    c.research is None &&
    c.architecture is None &&
    (
      (routine && pace.due(c) <= pace.now && !unasked.contains(c.serial)) ||
      pace.due(c) + PATIENCE_MS <= pace.now
    )
  })
}

///|
/// The numbers of those of `open` that moved on and whose giver was not
/// asked since whether they still matter.
fn unasked(
  tx : @db.Tx,
  id : String,
  open : Array[Candidate],
) -> Array[Int64] raise {
  let asked = tx
    .query(
      "SELECT serial FROM backlog WHERE id=? AND state='open' AND checked>MAX(seen,COALESCE(held,0))",
      [Text(id)],
    )
    .map(r => r.int64(0))
  open
  .filter(c => c.moved != "" && !asked.contains(c.serial))
  .map(c => c.serial)
}

///|
/// How a report answers whether questions that moved on still matter.
let holding : String =
  #|Work landed since you left these questions, and may have answered them. For each, either give its number in hold, a list of numbers, to keep it queued, or settle it in answered, [{"number":N,"fact":"what answered it, or why it no longer matters"}]. One you say nothing of stays, ranked last, and is the first to give way in a full queue.

///|
/// On routine news, ask this turn's conversation which of its queued
/// questions that moved on still matter: each once, in `details`, those told
/// `together` with it left out. Answers what the message says of them.
fn Turn::ask_moved(
  self : Turn,
  tx : @db.Tx,
  details : Map[String, Json],
  together : Together?,
) -> String? raise {
  let b = self.plan.brief
  guard self.plan.explore &&
    b.priority != "urgent" &&
    !details.contains("pending") &&
    self.routine(tx) else {
    return None
  }
  let open = open_questions(tx, b.id)
  let carried = together.map_or([], t => t.questions.map(c => c.serial))
  let numbers = unasked(tx, b.id, open).filter(n => !carried.contains(n))
  guard !numbers.is_empty() else { return None }
  let moved = open.filter(c => numbers.contains(c.serial))
  details["moved_on"] = {
    "questions": Json::array(
      kept_questions(tx, moved.map(c => c.serial)).mapi((i, q) => {
        merged_json(q, "since", moved[i].moved)
      }),
    ),
    "report": Json::string(holding),
  }
  let named = moved
    .iter()
    .take(ROOM_NAMED)
    .map(c => "\{c.serial} (\{c.moved})")
    .collect()
    .join(", ")
  let n = moved.length()
  Some(
    if chinese(b.words + b.outcome + b.next) {
      "你排队的问题里有 \{n} 个的情况已经变了：\{named}。还要问就保留，不用问就了结；每个问题和写法见细节。"
    } else {
      "Work has landed since you left \{n} of your queued questions: \{named}. Hold or drop each; the details give their words and how."
    },
  )
}

///|
/// `json` with string field `name` set to `value`.
fn merged_json(json : Json, name : String, value : String) -> Json {
  if json is Object(fields) {
    fields[name] = Json::string(value)
  }
  json
}

///|
/// Turn `number`'s message was typed, or may have been: the questions it
/// asked about are asked about no more until something moves on again.
fn told_moved(tx : @db.Tx, id : String, number : Int32) -> Unit raise {
  tx.execute(
    "UPDATE backlog SET checked=?1 WHERE id=?2 AND serial IN (SELECT json_extract(q.value,'$.number') FROM attempts a,json_each(a.context,'$.moved_on.questions') q WHERE a.turn=?3 AND a.id=?2)",
    [Int64(@jobs.clock(tx)), Text(id), Int(number)],
  )
}

///|
/// `runner questions ID`: mandate `id`'s open questions, best first, those
/// told and not answered, and the last refused, each by its number and
/// whole, from the store alone.
fn questions_read(tx : @db.Tx, id : String) -> @core.Answer raise {
  guard plan_for(tx, id) is Some(p) else {
    return @core.Answer::usage("no enrolled mandate `\{id}`")
  }
  let pace = pace_of(tx, id, p.quiet, p.last_turn)
  let open = open_questions(tx, id)
  let shown = kept_questions(tx, open.map(c => c.serial))
  for i, c in open {
    guard shown[i] is Object(q) else { continue }
    q["value"] = Json::string(benefits[c.value.min(2)])
    q["cost"] = Json::string(costs[c.cost.min(2)])
    q["given_ms"] = Json::number(c.seen.to_double())
    q["due_ms"] = Json::number(pace.due(c).to_double())
    if c.moved != "" {
      q["since"] = Json::string(c.moved)
    }
  }
  let out : Map[String, Json] = {
    "id": Json::string(id),
    "open": Json::array(shown),
    "room": ToJson::to_json((OPEN_KEPT - open.length()).max(0)),
    "refused": Json::array(
      tx
      .query(
        "SELECT serial,question,COALESCE(fate,'') FROM backlog WHERE id=? AND state='refused' ORDER BY serial DESC LIMIT \{OPEN_KEPT}",
        [Text(id)],
      )
      .map(r => {
        "number": Json::number(r.int64(0).to_double()),
        "question": Json::string(r.text(1)),
        "why": Json::string(r.text(2)),
      }),
    ),
    "report": "a report's answered, [{\"number\":N,\"fact\":\"what settles it, or why it no longer matters\"}], settles any of open or unanswered; hold, [N], keeps an open one whose subject moved on (since)",
  }
  show_unanswered(tx, id, out)
  handoff(Json::object(out))
}
