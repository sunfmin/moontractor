///|
/// An exploring mandate's policy, as `enrollment.explore` keeps it
/// (docs/adr/0027): off, evidence-only (a report's leads and what the
/// runner measured) or proactive (also a question the runner chooses from
/// the mandate's own evidence when nothing else is queued).
fn policy_name(explore : Int32) -> String {
  match explore {
    0 => "off"
    1 => "evidence"
    _ => "proactive"
  }
}

///|
/// The policy `name` names, as the store keeps it.
fn policy_of(name : String) -> Int32? {
  match name {
    "off" => Some(0)
    "evidence" => Some(1)
    "proactive" => Some(2)
    _ => None
  }
}

///|
/// How long after the last turn a lead the agent rated high waits, and an
/// ordinary one; a question the runner chooses, with nothing queued; and
/// any speculative investigation after `SLOW_AFTER` in a row found nothing.
/// A measured anomaly waits for none of them.
const HIGH_LEAD_MS : Int64 = 900000L

///|
const LEAD_MS : Int64 = 1800000L

///|
const CHOSEN_MS : Int64 = 7200000L

///|
const SLOWED_MS : Int64 = 21600000L

///|
const SLOW_AFTER : Int32 = 3

///|
/// How many open questions a mandate's backlog keeps, and how many told
/// ones it remembers: the newest.
const OPEN_KEPT : Int32 = 12

///|
const TRIED_KEPT : Int32 = 100

///|
/// Why an exploration of a question the runner chose is due.
fn chosen_why(question : String) -> String {
  "\{exploration_why}, a question the runner chose: \{question}"
}

///|
/// The question a chosen exploration's wake `why` names, or None.
fn chosen_of(why : String) -> String? {
  why.strip_prefix(chosen_why("")).map(q => q.to_owned())
}

///|
/// Words that say nothing of what a question is about.
let filler : Array[String] = [
  "the", "and", "for", "with", "that", "this", "whether", "why", "what", "how", "does",
  "are", "was", "were", "from", "into", "its", "can", "could", "should", "would",
  "when", "which", "there", "been", "have", "has", "not", "any", "all", "than", "then",
  "they", "each", "only", "also", "more", "less", "out", "find", "check", "see",
  "look", "about", "whose", "since", "still", "same", "one",
]

///|
/// What a question is about, as a sorted set of terms: its numbers, its
/// words of three letters or more, filler and a plural's s dropped, and each pair of
/// Chinese characters in a row. Two wordings of one question share most.
fn terms(text : String) -> Array[String] {
  let out : Array[String] = []
  let word = StringBuilder()
  let mut han : Char? = None
  let flush_word = () => {
    let w = word.to_string()
    word.reset()
    let w = if w.length() > 4 && w.has_suffix("s") && !w.has_suffix("ss") {
      w[:w.length() - 1].to_owned()
    } else {
      w
    }
    let number = w != "" && w.iter().all(c => c >= '0' && c <= '9')
    if number || (w.length() >= 3 && !filler.contains(w)) {
      out.push(w)
    }
  }
  for c in text {
    if c >= '\u{4E00}' && c <= '\u{9FFF}' {
      flush_word()
      if han is Some(p) {
        out.push([p, c].iter() |> String::from_iter)
      }
      han = Some(c)
      continue
    }
    han = None
    if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') {
      word.write_char(c)
    } else if c >= 'A' && c <= 'Z' {
      word.write_char((c.to_int() + 32).unsafe_to_char())
    } else {
      flush_word()
    }
  }
  flush_word()
  out.sort()
  out.dedup()
  out
}

///|
/// Whether two questions' terms are one question reworded: they share at
/// least three fifths of the terms either has.
fn alike(a : Array[String], b : Array[String]) -> Bool {
  if a.is_empty() || b.is_empty() {
    return false
  }
  let shared = a.iter().filter(t => b.binary_search(t) is Ok(_)).count()
  let either = a.length() + b.length() - shared
  shared * 5 >= either * 3
}

///|
/// A question for the backlog, from a report or from the runner.
priv struct Candidate {
  /// "measured", "agent" or "runner".
  source : String
  question : String
  /// Why it matters, as it was given.
  why : String
  /// The runner's own sentence, in English and Chinese.
  said : Json?
  /// The stable name of the problem it is about, or empty.
  problem : String
  /// What new evidence it rests on, or empty.
  evidence : String
  /// Expected benefit: 2 high, 1 ordinary.
  value : Int32
  /// Cost to verify: 0 low, 1 medium, 2 high.
  cost : Int32
  /// Whether it is back on evidence new since it was told.
  renewed : Bool
  /// Whether no problem the mandate already named is its subject.
  novel : Bool
  /// When it was first queued, clock ms; 0 for one the runner chose now.
  seen : Int64
  /// Its row, or 0.
  serial : Int64
}

///|
/// How a candidate ranks: new evidence first, then twice its benefit less
/// its cost plus its novelty, then the one queued first, then the row
/// first: the same backlog chooses the same question, every time.
fn Candidate::rank(self : Candidate) -> (Int32, Int32, Int64, Int64) {
  (
    if self.renewed {
      1
    } else {
      0
    },
    2 * self.value - self.cost + (if self.novel { 1 } else { 0 }),
    -self.seen,
    -self.serial,
  )
}

///|
/// The rating a report gives as `name`, `high`, among `words`.
fn rated(
  json : Json,
  name : String,
  words : Array[String],
  default : Int32,
) -> Int32 {
  let said = field(json, name)
  match words.search(said) {
    Some(i) => i
    None => default
  }
}

///|
/// The questions a report proposes: its one `lead`, rated high, and each entry of its
/// `leads`, `{question, why, value: high or ordinary, cost: low, medium or
/// high, problem, evidence}`, the first 10.
fn proposed(json : Json, at : Int64) -> Array[Candidate] {
  let out = []
  let lead = line(field(json, lead_field), 200)
  if lead != "" {
    out.push({
      source: "agent",
      question: lead,
      why: "",
      said: None,
      problem: "",
      evidence: "",
      // The one lead a report named before leads were rated was explored
      // 15 minutes after its turn (docs/adr/0020): it keeps that.
      value: 2,
      cost: 1,
      renewed: false,
      novel: true,
      seen: at,
      serial: 0L,
    })
  }
  if json is Object(obj) && obj.get(leads_field) is Some(Array(entries)) {
    for e in entries[:entries.length().min(10)] {
      let question = line(field(e, "question"), 200)
      if question == "" {
        continue
      }
      out.push({
        source: "agent",
        question,
        why: line(field(e, "why"), 300),
        said: None,
        problem: line(field(e, "problem"), 80),
        evidence: line(field(e, "evidence"), 300),
        value: rated(e, "value", ["", "ordinary", "high"], 1).max(1),
        cost: rated(e, "cost", ["low", "medium", "high"], 1),
        renewed: false,
        novel: true,
        seen: at,
        serial: 0L,
      })
    }
  }
  out
}

///|
/// The report field that lists follow-up questions (docs/adr/0027).
let leads_field : String = "leads"

///|
/// Queue the questions a report of mandate `id` proposes (docs/adr/0027).
/// One already queued, by its problem or reworded, is merged into it, and
/// renewed when it brings evidence it did not have; one already told, or
/// about a problem verified resolved, is dropped unless it brings evidence
/// new since, when it is queued again as renewed. At capacity the lowest
/// ranked open question gives way, the newcomer among them. Answers how
/// many were queued or renewed.
fn intake(tx : @db.Tx, id : String, json : Json) -> Int32 raise {
  let at = @jobs.clock(tx)
  let mut taken = 0
  for c in proposed(json, at) {
    if take(tx, id, c) {
      taken += 1
    }
  }
  taken
}

///|
/// Queue `c` for mandate `id`: whether it was queued or renewed.
fn take(tx : @db.Tx, id : String, c : Candidate) -> Bool raise {
  let at = @jobs.clock(tx)
  let mine = terms(c.question)
  let rows = tx.query(
    "SELECT serial,state,terms,COALESCE(problem,''),evidence,value FROM backlog WHERE id=? ORDER BY state='open' DESC,serial DESC",
    [Text(id)],
  )
  let same = rows
    .iter()
    .find_first(r => {
      (c.problem != "" && r.text(3) == c.problem) ||
      alike(mine, r.text(2).split(" ").map(t => t.to_owned()).collect())
    })
  let fresh = c.evidence != ""
  // A question about a problem verified resolved waits for new evidence.
  let resolved = c.problem != "" &&
    !tx
    .query(
      "SELECT 1 FROM problems WHERE id=? AND problem=? AND status='resolved'",
      [Text(id), Text(c.problem)],
    )
    .is_empty()
  // A lead an earlier build explored is tried, as its wake shows.
  let explored = !tx
    .query("SELECT 1 FROM attempts WHERE id=? AND wake=? LIMIT 1", [
      Text(id),
      Text(lead_why(c.question)),
    ])
    .is_empty()
  let renewed = match same {
    Some(r) if r.text(1) == "open" => {
      tx.execute(
        "UPDATE backlog SET hits=hits+1,value=MAX(value,?),evidence=CASE WHEN ? THEN ? ELSE evidence END,renewed=CASE WHEN ? THEN 1 ELSE renewed END WHERE serial=?",
        [
          Int(c.value),
          Int(if fresh && c.evidence != r.text(4) { 1 } else { 0 }),
          Text(c.evidence),
          Int(if fresh && c.evidence != r.text(4) { 1 } else { 0 }),
          Int64(r.int64(0)),
        ],
      )
      return fresh && c.evidence != r.text(4)
    }
    Some(r) => {
      if !fresh || c.evidence == r.text(4) {
        tx.execute("UPDATE backlog SET hits=hits+1 WHERE serial=?", [
          Int64(r.int64(0)),
        ])
        return false
      }
      true
    }
    None if (resolved || explored) && !fresh => return false
    None => resolved || explored
  }
  tx.execute(
    "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,renewed) VALUES(?,?,?,?,?,?,?,?,?,'open',?,?)",
    [
      Text(id),
      Text(c.source),
      Text(c.question),
      Text(c.why),
      if c.problem == "" {
        Null
      } else {
        Text(c.problem)
      },
      Text(c.evidence),
      Text(mine.join(" ")),
      Int(c.value),
      Int(c.cost),
      Int64(at),
      Int(if renewed { 1 } else { 0 }),
    ],
  )
  let serial = tx.query("SELECT last_insert_rowid()", [])[0].int64(0)
  // At capacity the lowest ranked open question gives way, the newcomer
  // among them.
  let open = open_questions(tx, id)
  if open.length() > OPEN_KEPT {
    let last = open[open.length() - 1]
    tx.execute("DELETE FROM backlog WHERE serial=?", [Int64(last.serial)])
    return last.serial != serial
  }
  true
}

///|
/// Mandate `id`'s open questions, best first.
fn open_questions(tx : @db.Tx, id : String) -> Array[Candidate] raise {
  let open = tx
    .query(
      "SELECT serial,source,question,why,COALESCE(problem,''),evidence,value,cost,seen,renewed,(problem IS NULL OR NOT EXISTS (SELECT 1 FROM problems p WHERE p.id=b.id AND p.problem=b.problem)) FROM backlog b WHERE id=? AND state='open'",
      [Text(id)],
    )
    .map(r => {
      serial: r.int64(0),
      source: r.text(1),
      question: r.text(2),
      why: r.text(3),
      said: None,
      problem: r.text(4),
      evidence: r.text(5),
      value: r.int(6),
      cost: r.int(7),
      seen: r.int64(8),
      renewed: r.int(9) == 1,
      novel: r.int(10) == 1,
    })
  open.sort_by((a, b) => b.rank().compare(a.rank()))
  open
}

///|
/// The power of two a quantity is in: a fingerprint that changes only when
/// it doubles or halves.
fn magnitude(n : Int64) -> Int32 {
  let mut v = n
  let mut bits = 0
  while v > 0L {
    v = v >> 1
    bits += 1
  }
  bits
}

///|
/// A question the runner chose from mandate `b`'s own evidence: its key
/// (the problem it is about), the evidence it rests on, its English and
/// Chinese sentence, its benefit and cost.
fn grounded(
  key : String,
  evidence : String,
  en : String,
  zh : String,
  value : Int32,
  cost : Int32,
) -> Candidate {
  {
    source: "runner",
    question: en,
    why: "",
    said: Some(Json::object({ "en": Json::string(en), "zh": Json::string(zh) })),
    problem: key,
    evidence,
    value,
    cost,
    renewed: false,
    novel: true,
    seen: 0L,
    serial: 0L,
  }
}

///|
/// The questions mandate `b`'s own evidence grounds, each with the numbers
/// it rests on, and none without them (docs/adr/0027): a criterion with no
/// evidence, the time its last measurement took, its history's growth over
/// a year, a call the runner repeated or the slowest one, reports refused.
/// No model, no baseline the store does not hold, no stock text.
fn grounded_questions(tx : @db.Tx, b : @core.Brief) -> Array[Candidate] raise {
  let id = b.id
  let out = []
  let turns = tx.query("SELECT COUNT(*) FROM attempts WHERE id=?", [Text(id)])[0].int(
    0,
  )
  let shown = ToJson::to_json(b)
  let checked = match shown {
    { "evidence": Array(all), .. } =>
      all.map(e => {
        match e {
          { "check": Number(n, ..), .. } => n.to_int()
          _ => 0
        }
      })
    _ => []
  }
  for i, criterion in b.criteria {
    if checked.contains(i + 1) || turns < 2 {
      continue
    }
    let c = line(criterion, 120)
    out.push(
      grounded(
        "runner:unevidenced:\{i + 1}",
        "no evidence",
        "Criterion \{i + 1}, “\{c}”, has no evidence after \{turns} turns: is there a cheaper or earlier check that would show it, so the mandate verifies it sooner?",
        "验收标准 \{i + 1}「\{c}」经过 \{turns} 轮仍没有证据：有没有更便宜或更早的检查能证明它，让任务早点验证？",
        1,
        1,
      ),
    )
  }
  if shown
    is { "findings": { "after_seconds": Number(after, ..), .. } as f, .. } &&
    after >= 1.0 {
    let before = match f {
      { "before_seconds": Number(s, ..), .. } => " (\{s} s before)"
      _ => ""
    }
    let quality = match f {
      { "quality": String(q), .. } => ", quality “\{line(q, 80)}”"
      _ => ""
    }
    out.push(
      grounded(
        "runner:measured-time",
        "2^\{magnitude(after.to_int64())} s",
        "Its last measurement took \{after} s\{before}\{quality}: can that time be cut at equal quality?",
        "最近一次测量耗时 \{after} 秒\{before}\{quality}：能否在质量不变的情况下缩短？",
        2,
        1,
      ),
    )
  }
  let r = tx.query(
      "SELECT COUNT(*),COALESCE(SUM(length(request)+COALESCE(length(brief),0)),0),MIN(at),MAX(at) FROM history WHERE id=?",
      [Text(id)],
    )[0]
  let (rows, bytes) = (r.int(0), r.int64(1))
  let age = if r.is_null(2) { 0L } else { r.int64(3) - r.int64(2) }
  if rows >= 10 && age >= 3600L && bytes > 0L {
    let year = bytes * (365L * 86400L) / age
    let kb = bytes / 1024L
    let mb = year / 1048576L
    out.push(
      grounded(
        "runner:growth",
        "2^\{magnitude(year)} bytes a year",
        "Its history grew to \{kb} KB in \{age / 3600L} h; at that rate a year holds about \{mb} MB: do its reads and status stay fast with a year of data?",
        "它的历史在 \{age / 3600L} 小时内长到 \{kb} KB，照这个速度一年约 \{mb} MB：有一年的数据时，读取和状态还快吗？",
        1,
        0,
      ),
    )
  }
  for
    s in tx.query(
      "SELECT kind,key,samples,base FROM signals WHERE id=? AND opened IS NULL ORDER BY kind,key",
      [Text(id)],
    ) {
    let samples = match @json.parse(s.text(2)) {
      Array(values) =>
        values.map(v => {
          match v {
            Number(n, ..) => n.to_int64()
            _ => 0L
          }
        })
      _ => []
    }
    let op = s.text(1).split(" ~2^").next().map_or(s.text(1), w => w.to_owned())
    if s.text(0) == repeated {
      let most = samples.iter().fold(init=0L, Int64::max)
      if most > 0L {
        out.push(
          grounded(
            "runner:repeated:\{s.text(1)}",
            "\{most} repeats",
            "The runner repeated `\{line(op, 80)}` \{most} more time(s) in one round with the same answer: can the mandate's work make it once?",
            "运行器在一轮里把 `\{line(op, 80)}` 多做了 \{most} 次，答复相同：任务的流程能只做一次吗？",
            1,
            0,
          ),
        )
      }
    } else if s.text(0) == latency &&
      !s.is_null(3) &&
      samples.length() >= BASELINE {
      let m = median(samples[:])
      if m >= SLOWER_BY {
        out.push(
          grounded(
            "runner:slow:\{op}",
            "2^\{magnitude(m)} ms",
            "`\{line(op, 80)}` takes a median \{m} ms over its last \{samples.length()} calls for this mandate: can it be avoided or made faster at equal quality?",
            "`\{line(op, 80)}` 为这个任务最近 \{samples.length()} 次调用的中位耗时是 \{m} 毫秒：能否省掉或在质量不变时更快？",
            2,
            1,
          ),
        )
      }
    }
  }
  let last = tx.query(
      "SELECT COUNT(*),COALESCE(SUM(outcome='rejected'),0) FROM (SELECT outcome FROM attempts WHERE id=? ORDER BY turn DESC LIMIT 20)",
      [Text(id)],
    )[0]
  if last.int(1) > 0 {
    out.push(
      grounded(
        "runner:refused",
        "\{magnitude(last.int(1).to_int64())} refused",
        "\{last.int(1)} of its last \{last.int(0)} reports were refused and sent again: what in the report or the workflow causes it, and can it be simpler?",
        "最近 \{last.int(0)} 份回报里有 \{last.int(1)} 份被拒后重发：是回报格式还是流程造成的，能不能更简单？",
        1,
        0,
      ),
    )
  }
  out
}

///|
/// Of the questions mandate `b`'s evidence grounds, those not yet told on
/// the same evidence, best first: one told before on other evidence is
/// renewed.
fn fresh_questions(tx : @db.Tx, b : @core.Brief) -> Array[Candidate] raise {
  let out = []
  for c in grounded_questions(tx, b) {
    let told = tx.query(
      "SELECT evidence FROM backlog WHERE id=? AND problem=? AND state='tried'",
      [Text(b.id), Text(c.problem)],
    )
    if told.iter().any(r => r.text(0) == c.evidence) {
      continue
    }
    out.push({ ..c, renewed: !told.is_empty(), })
  }
  out.sort_by((x, y) => {
    let order = y.rank().compare(x.rank())
    if order != 0 {
      order
    } else {
      x.problem.compare(y.problem)
    }
  })
  out
}

///|
/// Which of an exploring mandate's questions is next and when it is
/// eligible, by the one path every source takes (docs/adr/0027): a newly
/// measured anomaly at once; else the best ranked open question, a high
/// one 15 minutes after the last turn and an ordinary one 30; else, when
/// proactive, the best question its own evidence grounds, 2 hours after.
/// After `SLOW_AFTER` investigations in a row found nothing, a speculative
/// one waits 6 hours. Only a mandate free for one is given it: waiting
/// with nothing due, out, held, pending or under review, or with only a
/// speculative wake a measured anomaly now goes before. With none to give
/// it stays quiet. Code decides, with no model.
fn select(tx : @db.Tx, p : Plan) -> Unit raise {
  let id = p.brief.id
  let at = @jobs.clock(tx)
  guard tx
    .query(
      "SELECT explore,quiet,why,due IS NULL,last_turn FROM enrollment WHERE id=? AND explore>0 AND phase<>'review' AND pending IS NULL",
      [Text(id)],
    )
    .get(0)
    is Some(e) &&
    p.explore &&
    !p.held else {
    return
  }
  let why = if e.is_null(2) { "" } else { e.text(2) }
  let untold = tx
    .query(
      "SELECT kind,key,episodes FROM signals WHERE id=? AND opened IS NOT NULL AND offered IS NULL ORDER BY opened LIMIT 1",
      [Text(id)],
    )
    .get(0)
  let waits = e.int(3) == 1 &&
    p.due_ms is None &&
    p.awaits is Some(_) &&
    (
      why == "" ||
      why.has_prefix("the agent await") ||
      why.has_prefix("the agent waits")
    )
  // A speculative wake not yet told gives way to a measured anomaly.
  let replaced = e.int(3) == 0 &&
    untold is Some(_) &&
    (lead_of(why) is Some(_) || chosen_of(why) is Some(_))
  guard waits || replaced else { return }
  let quiet = e.int(1)
  let slowed = quiet >= SLOW_AFTER
  // The last turn's end: every delay counts from it.
  let base = tx
    .query("SELECT ended FROM attempts WHERE turn=? AND ended IS NOT NULL", [
      Int(e.int(4)),
    ])
    .get(0)
    .map_or(at, r => r.int64(0))
  let open = open_questions(tx, id)
  let (wake, eligible, chosen) : (String, Int64, Map[String, Json]) = match
    untold {
    Some(r) =>
      (
        measured_why(r.text(0), r.text(1), r.int(2)),
        at,
        {
          "source": "measured",
          "question": Json::string("\{r.text(0)} of \{r.text(1)}"),
          "reason": Json::string(
            "a newly measured anomaly: investigated on the next eligible pass, ahead of \{open.length()} queued question(s) and of any slowdown",
          ),
        },
      )
    None =>
      match open.get(0) {
        Some(c) => {
          let delay = if slowed {
            SLOWED_MS
          } else if c.value >= 2 {
            HIGH_LEAD_MS
          } else {
            LEAD_MS
          }
          (
            lead_why(c.question),
            at.max(base.max(c.seen) + delay),
            {
              "source": "agent",
              "question": Json::string(c.question),
              "why": Json::string(c.why),
              "reason": Json::string(reason(c, open.length(), slowed~)),
            },
          )
        }
        None if e.int(0) >= 2 =>
          match fresh_questions(tx, p.brief) {
            [c, ..] as all =>
              (
                chosen_why(c.question),
                at.max(base + (if slowed { SLOWED_MS } else { CHOSEN_MS })),
                {
                  "source": "runner",
                  "question": Json::string(c.question),
                  "key": Json::string(c.problem),
                  "evidence": Json::string(c.evidence),
                  "said": c.said.unwrap_or(Json::null()),
                  "reason": Json::string(
                    "nothing is queued: of \{all.length()} question(s) the mandate's own evidence grounds, " +
                    reason(c, all.length(), slowed~),
                  ),
                },
              )
            [] => ("", 0L, Map([]))
          }
        None => ("", 0L, Map([]))
      }
  }
  if wake == "" {
    tx.execute("UPDATE enrollment SET looked=?,chosen=NULL WHERE id=?", [
      Int64(at),
      Text(id),
    ])
    return
  }
  chosen["eligible_ms"] = Json::string(eligible.to_string())
  tx.execute(
    "UPDATE enrollment SET due=?,hold=0,phase='explore',why=?,chosen=?,looked=? WHERE id=?",
    [
      Int64(eligible),
      Text(wake),
      Text(Json::object(chosen).stringify()),
      Int64(at),
      Text(id),
    ],
  )
}

///|
/// Why `c` won, of `n`, for status.
fn reason(c : Candidate, n : Int32, slowed~ : Bool) -> String {
  let benefit = if c.value >= 2 { "high" } else { "ordinary" }
  let cost = match c.cost {
    0 => "low"
    1 => "medium"
    _ => "high"
  }
  "ranked first of \{n}: " +
  (if c.renewed { "new evidence, " } else { "" }) +
  "\{benefit} benefit, \{cost} cost to verify, " +
  (if c.novel { "a new subject" } else { "a problem already named" }) +
  (if slowed {
    "; slowed to 6 h after \{SLOW_AFTER} investigations in a row found nothing"
  } else {
    ""
  })
}

///|
/// Select for each exploring mandate that has not been looked at since its
/// last turn, or that a measured anomaly waits for: as a pass begins, so
/// that a check's evidence goes first. Every other pass reads two columns.
fn select_all(tx : @db.Tx) -> Unit raise {
  let due = tx.query(
    "SELECT id FROM enrollment e WHERE explore>0 AND ((due IS NULL AND looked IS NULL) OR EXISTS (SELECT 1 FROM signals s WHERE s.id=e.id AND opened IS NOT NULL AND offered IS NULL))",
    [],
  )
  if due.is_empty() {
    return
  }
  let ids = due.map(r => r.text(0))
  for p in schedule(tx) {
    if ids.contains(p.brief.id) {
      select(tx, p)
    }
  }
}

///|
/// Select for mandate `id` alone.
fn offer(tx : @db.Tx, id : String) -> Unit raise {
  for p in schedule(tx) {
    if p.brief.id == id {
      select(tx, p)
    }
  }
}

///|
/// The question turn `number`, due for `why`, typed (or maybe typed) to
/// mandate `id`'s conversation: it is told, never again on the same
/// evidence, and kept as history for the next selection.
fn told_question(
  tx : @db.Tx,
  id : String,
  why : String,
  number : Int32,
) -> Unit raise {
  let at = @jobs.clock(tx)
  match (lead_of(why), chosen_of(why)) {
    (Some(q), _) =>
      tx.execute(
        "UPDATE backlog SET state='tried',told=?,turn=? WHERE id=? AND state='open' AND question=?",
        [Int64(at), Int(number), Text(id), Text(q)],
      )
    (_, Some(q)) => {
      guard tx
        .query(
          "SELECT chosen FROM enrollment WHERE id=? AND chosen IS NOT NULL",
          [Text(id)],
        )
        .get(0)
        is Some(r) &&
        @json.parse(r.text(0)) is Object(c) else {
        return
      }
      let text = (name : String) => {
        match c.get(name) {
          Some(String(s)) => s
          _ => ""
        }
      }
      tx.execute(
        "INSERT INTO backlog(id,source,question,why,said,problem,evidence,terms,value,cost,state,seen,told,turn) VALUES(?,'runner',?,'',?,?,?,?,1,1,'tried',?,?,?)",
        [
          Text(id),
          Text(q),
          Text(c.get("said").unwrap_or(Json::null()).stringify()),
          Text(text("key")),
          Text(text("evidence")),
          Text(terms(q).join(" ")),
          Int64(at),
          Int64(at),
          Int(number),
        ],
      )
    }
    _ => return
  }
  tx.execute(
    "DELETE FROM backlog WHERE id=? AND state='tried' AND serial NOT IN (SELECT serial FROM backlog WHERE id=? AND state='tried' ORDER BY serial DESC LIMIT ?)",
    [Text(id), Text(id), Int(TRIED_KEPT)],
  )
}

///|
/// The sentence a chosen exploration of mandate `id` says, in the owner's
/// language (`zh`).
fn chosen_said(tx : @db.Tx, id : String, zh : Bool) -> String? raise {
  tx
  .query("SELECT chosen FROM enrollment WHERE id=? AND chosen IS NOT NULL", [
    Text(id),
  ])
  .get(0)
  .bind(r => {
    match @json.parse(r.text(0)) {
      { "said": { "en": String(en), "zh": String(cn), .. }, .. } =>
        Some(if zh { cn } else { en })
      _ => None
    }
  })
}

///|
/// Why the agent named the lead `question`, as its report said, or "".
fn lead_rationale(tx : @db.Tx, id : String, question : String) -> String raise {
  tx
  .query(
    "SELECT why FROM backlog WHERE id=? AND source='agent' AND question=? ORDER BY serial DESC LIMIT 1",
    [Text(id), Text(question)],
  )
  .get(0)
  .map_or("", r => r.text(0))
}

///|
/// Mandate `id`'s exploration, as status shows it: its policy and how to
/// change it, the explorations in a row that found nothing and whether
/// speculative ones are slowed, the question selected, why it won and when
/// it is eligible, and the open questions, best first.
fn exploration_of(
  tx : @db.Tx,
  id : String,
  explore : Int32,
  quiet : Int32,
  chosen : String?,
) -> Json raise {
  let open = open_questions(tx, id)
  let tried = tx.query(
      "SELECT COUNT(*),COALESCE(SUM(found),0) FROM backlog WHERE id=? AND state='tried'",
      [Text(id)],
    )[0]
  let out : Map[String, Json] = {
    "policy": Json::string(policy_name(explore)),
    "quiet": ToJson::to_json(quiet),
    "slowed": Json::boolean(quiet >= SLOW_AFTER),
    "told": ToJson::to_json(tried.int(0)),
    "found": ToJson::to_json(tried.int(1)),
    "change": Json::string(
      "runner explore \{id} --policy proactive|evidence|off: proactive also asks a question its own evidence grounds when nothing is queued, evidence only the leads reports name and what the runner measures, off nothing; each keeps the wait, history and backlog",
    ),
  }
  if chosen is Some(c) {
    out["selected"] = @json.parse(c)
  }
  if !open.is_empty() {
    out["queued"] = Json::array(
      open[:open.length().min(5)].map(c => {
        Json::object({
          "question": Json::string(c.question),
          "value": Json::string(if c.value >= 2 { "high" } else { "ordinary" }),
          "cost": Json::string(
            match c.cost {
              0 => "low"
              1 => "medium"
              _ => "high"
            },
          ),
          "renewed": Json::boolean(c.renewed),
        })
      }),
    )
    out["queued_count"] = ToJson::to_json(open.length())
  }
  Json::object(out)
}
