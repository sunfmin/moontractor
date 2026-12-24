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
/// The level a policy nobody chose has: the default every mandate shares
/// (docs/adr/0056), proactive for ongoing validation work; any other
/// explores nothing of its own.
fn inherited_level(b : @core.Brief) -> Int32 {
  if b.mode == "ongoing" && b.order == "validate" {
    2
  } else {
    0
  }
}

///|
/// Mandate `b`'s exploration policy as status says it, with the rule that
/// set it, `rule` as the store keeps it (docs/adr/0056).
fn rule_of(b : @core.Brief, explore : Int32, rule : Int32) -> String {
  if b.order != "validate" {
    return "none: notify-only work explores nothing"
  }
  if b.mode != "ongoing" {
    return "none: \{b.mode} work explores nothing of its own and is never extended; steered to ongoing it takes the shared default, unless its owner chose a policy"
  }
  let name = policy_name(explore)
  (match rule {
    0 =>
      "\{name}: inherited, the default every ongoing validation mandate shares"
    1 => "\{name}: the owner's choice"
    _ =>
      "\{name}: kept from an earlier build, which left no record of whether the owner chose this restriction; `runner explore \{b.id} --policy proactive` lifts it, `--policy \{name}` confirms it"
  }) +
  (if b.status is ("ready" | "waiting" | "blocked") {
    ""
  } else {
    "; nothing is asked while the mandate is \{b.status}"
  })
}

///|
/// How long after the last question a question of high benefit waits, and an
/// ordinary one, whether the agent named it or the runner chose it
/// (docs/adr/0032, 0085); and any after `SLOW_AFTER` investigations in a row
/// found nothing. A measured anomaly waits for none of them.
const HIGH_LEAD_MS : Int64 = 900000L

///|
const LEAD_MS : Int64 = 1800000L

///|
const SLOWED_MS : Int64 = 21600000L

///|
const SLOW_AFTER : Int32 = 3

///|
/// How many open questions a mandate's backlog keeps, and how many told
/// ones it remembers: the newest.
const OPEN_KEPT : Int32 = 12

///|
/// How many entries of a report's `leads` are taken.
const LEADS_TAKEN : Int32 = 10

///|
const TRIED_KEPT : Int32 = 100

///|
/// How many earlier evidence strings a question keeps from while it was
/// queued, the newest (docs/adr/0030).
const EARLIER_KEPT : Int32 = 8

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
/// words of three letters or more, filler and a plural's s dropped, and
/// its Chinese characters. Two wordings of one question share most.
fn terms(text : String) -> Array[String] {
  let out : Array[String] = []
  let word = StringBuilder()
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
      out.push(c.to_string())
      continue
    }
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
/// least three quarters of the terms either has.
fn alike(a : Array[String], b : Array[String]) -> Bool {
  if a.is_empty() || b.is_empty() {
    return false
  }
  let shared = a.iter().filter(t => b.binary_search(t) is Ok(_)).count()
  let either = a.length() + b.length() - shared
  shared * 4 >= either * 3
}

///|
/// A question for the backlog, from a report or from the runner.
priv struct Candidate {
  /// "measured", "agent" or "runner".
  source : String
  question : String
  /// Why it matters, as it was given.
  why : String
  /// The runner's own sentence, in English and Chinese, the changes a
  /// reconsideration's leaves out, `left_out`, when it does, and the calls a
  /// slow-operation question is about, `asked_of` (`asks_of`).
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
  /// Whether it is about the product or its use, not its internals
  /// (docs/adr/0056).
  product : Bool
  /// When it was first queued, clock ms; 0 for one the runner chose now.
  seen : Int64
  /// Its row, or 0.
  serial : Int64
  /// What a question that asks for research keeps: the decision a result
  /// could change and the thread it answers (docs/adr/0029); None for any
  /// other.
  research : Json?
  /// Of a lead about the cost of changing or testing the code, how to check
  /// it (docs/adr/0071); None for any other.
  architecture : String?
  /// What moved on since it was given or last held, or empty (docs/adr/0085).
  moved : String
  /// Whether something moved on since its giver was last asked of it.
  unasked : Bool
}

///|
/// How a candidate ranks: one about architecture after every other, so it
/// takes no other's turn or room (docs/adr/0071); then one whose subject
/// moved on (docs/adr/0085); new evidence first, then
/// twice its benefit less its cost plus its novelty, then the one queued
/// first, then the row first: the same backlog chooses the same question,
/// every time.
fn Candidate::rank(self : Candidate) -> (Bool, Bool, Bool, Int32, Int64, Int64) {
  (
    self.architecture is None,
    self.moved == "",
    self.renewed,
    2 * self.value - self.cost + (if self.novel { 1 } else { 0 }),
    -self.seen,
    -self.serial,
  )
}

///|
/// The benefit and cost labels a report rates with, by their value.
let benefits : Array[String] = ["", "ordinary", "high"]

///|
let costs : Array[String] = ["low", "medium", "high"]

///|
/// The questions a report proposes: its one `lead`, rated high, and each
/// entry of its `leads`, `{question, why, value: high or ordinary, cost:
/// low, medium or high, problem, evidence}`, the first 10; one of kind
/// product also rests on one of the mandate's `criteria`, and one of kind
/// architecture names its problem, cost, evidence and check. Err is one that
/// asks nothing the backlog takes: its question and why (docs/adr/0085).
fn proposed(
  json : Json,
  at : Int64,
  criteria : Int32,
) -> Array[Result[Candidate, (String, String)]] {
  let entries : Array[Json] = []
  // The one lead a report named before leads were rated was explored 15
  // minutes after its turn (docs/adr/0020): it keeps that.
  let lead = field(json, lead_field)
  if lead != "" {
    entries.push({ "question": Json::string(lead), "value": "high" })
  }
  if json is Object(obj) && obj.get(leads_field) is Some(Array(listed)) {
    entries.append(listed)
  }
  let taken = LEADS_TAKEN + (if lead != "" { 1 } else { 0 })
  let rated = (e : Json, name : String, labels : Array[String]) => {
    labels.search(field(e, name)).unwrap_or(1)
  }
  // Research is asked only tied to the work: why it matters here, the
  // decision a result could change, and the problem or evidence it rests
  // on (docs/adr/0029). An unrelated trend is none. A product question
  // rests on evidence of a need that recurred, on a criterion of this
  // mandate; once is no need (docs/adr/0056).
  entries.mapi((i, e) => {
    let has = (name : String) => field(e, name) != ""
    let question = clipped(e, "question", 200)
    let unfit = match field(e, "kind") {
      _ if question == "" => "it asks no question"
      _ if i >= taken =>
        "a report gives at most \{LEADS_TAKEN} leads: give it again with the next"
      "research" if !(has("why") &&
        has("decides") &&
        (has("problem") || has("evidence"))) =>
        "one of kind research needs why, decides, and a problem or evidence"
      "product" if !(has("why") &&
        has("decides") &&
        has("evidence") &&
        e is { "times": Number(times, ..), "criterion": Number(n, ..), .. } &&
        times >= FRICTION_AT.to_double() &&
        n >= 1.0 &&
        n <= criteria.to_double() &&
        n == n.to_int().to_double()) =>
        "one of kind product needs why, decides, evidence, times of \{FRICTION_AT} or more and the number of a criterion"
      "architecture" if !["problem", "why", "evidence", "verify"]
        .iter()
        .all(has) =>
        "one of kind architecture needs problem, why, evidence and verify"
      _ => ""
    }
    if unfit != "" {
      return Err((question, unfit))
    }
    Ok({
      source: "agent",
      question,
      why: clipped(e, "why", 300),
      said: None,
      problem: clipped(e, "problem", 80),
      evidence: clipped(e, "evidence", 300),
      value: rated(e, "value", benefits).max(1),
      cost: rated(e, "cost", costs),
      renewed: false,
      novel: true,
      product: field(e, "kind") == "product",
      seen: at,
      serial: 0L,
      // A product question is researched: how others met the need.
      research: if field(e, "kind") is ("research" | "product") {
        Some(
          Json::object({ "decides": Json::string(clipped(e, "decides", 300)) }),
        )
      } else {
        None
      },
      architecture: if field(e, "kind") == "architecture" {
        Some(clipped(e, "verify", 300))
      } else {
        None
      },
      moved: "",
      unasked: false,
    })
  })
}

///|
/// The report field that lists follow-up questions (docs/adr/0027).
let leads_field : String = "leads"

///|
/// Queue `c` for mandate `id`, and answer what became of it (docs/adr/0027).
/// One already queued, by its problem or reworded, is merged into it, and
/// renewed when it brings evidence it did not have; one already told, or
/// about a problem verified resolved (`resolves`, those the same report
/// resolves), is refused unless it brings evidence new since, when it is
/// queued again as renewed. Research experiments skip `concluded()` so they
/// are not dropped against the conclusion just recorded, dedup only among
/// `source='research'` rows, share `EARLIER_KEPT` and take no place of
/// `OPEN_KEPT`: the runner's own put no question of a report out.
fn take(
  tx : @db.Tx,
  id : String,
  c : Candidate,
  resolves~ : Array[String] = [],
  leaving~ : Array[Int64] = [],
) -> Fate raise {
  let at = @jobs.clock(tx)
  let mine = terms(c.question)
  let is_exp = c.source == "research"
  // A question research already concluded, by its problem or reworded, is
  // answered: dropped on the evidence it was concluded on, with no lookup
  // again; on new evidence it reopens that thread once, as research
  // (docs/adr/0029). Evidence a conclusion it superseded was reached on is
  // as old as the current one's (docs/adr/0030).
  let reopened = match
    (if is_exp { None } else { concluded(tx, id, c.problem, mine) }) {
    Some((_, before)) if c.evidence == "" || before.contains(c.evidence) =>
      return Refused(
        None,
        "research already concluded it on this evidence: `runner research` shows how; new evidence reopens it",
      )
    // An architecture lead stays one: it asks for no research.
    Some(_) if c.architecture is Some(_) => None
    Some((thread, _)) => {
      // Its research, on the thread it reopens.
      let kept = match c.research {
        Some(Object(r)) => r
        _ => Map([])
      }
      kept["thread"] = Json::string(thread)
      Some(Json::object(kept))
    }
    None => None
  }
  let c = if reopened is Some(_) { { ..c, research: reopened, } } else { c }
  let rows = tx.query(
    "SELECT serial,state,terms,COALESCE(problem,''),evidence,earlier,\{unanswered_row},source='agent' AND research IS NULL FROM backlog b WHERE id=? AND state<>'refused' AND (? OR source='research') ORDER BY state='open' DESC,serial DESC",
    [Text(id), Int(if is_exp { 0 } else { 1 })],
  )
  // What every retained row of the question rested on, the open one first:
  // its evidence, then what it took in while queued, the newest last.
  let same = []
  // The one of them `c` is: worded alike, or, where either cannot share a
  // turn, about the same problem (docs/adr/0057).
  let mut own = None
  for r in rows {
    let reworded = alike(mine, spaced(r.text(2)))
    if (c.problem != "" && r.text(3) == c.problem) || reworded {
      if own is None && (reworded || !c.shares() || r.int(7) == 0) {
        own = Some(same.length())
      }
      let rested = r
        .text(5)
        .split("\n")
        .filter(e => e != "")
        .map(e => e.to_owned())
        .collect()
      same.push((r.int64(0), r.text(1), r.text(4), rested, r.int(6) == 1))
    }
  }
  let fresh = c.evidence != ""
  // A question about a problem verified resolved waits for new evidence.
  let resolved = c.problem != "" &&
    (
      resolves.contains(c.problem) ||
      !tx
      .query(
        "SELECT 1 FROM problems WHERE id=? AND problem=? AND status='resolved'",
        [Text(id), Text(c.problem)],
      )
      .is_empty()
    )
  // A lead an earlier build explored is tried, as its wake shows.
  let explored = !tx
    .query("SELECT 1 FROM attempts WHERE id=? AND wake=? LIMIT 1", [
      Text(id),
      Text(lead_why(c.question)),
    ])
    .is_empty()
  // New only when no retained row of the question rested on it: a later
  // observation does not make an earlier one new again (docs/adr/0030).
  // Of an architecture lead, neither does the same evidence reworded or
  // counted again (docs/adr/0071).
  let about = terms(c.evidence)
  let news = fresh &&
    !same
    .iter()
    .any(s => {
      s.2 == c.evidence ||
      s.3.contains(c.evidence) ||
      (
        c.architecture is Some(_) &&
        [s.2, ..s.3].iter().any(e => alike(about, terms(e)))
      )
    })
  let told = same.iter().any(s => s.1 != "open")
  let renewed = match same.get(own.unwrap_or(0)) {
    // Another question about the problem, on evidence of its own or before
    // any was told, is kept beside them, to be told together; else it
    // repeats the first about it.
    Some(_) if own is None && (news || !told) => resolved || explored || told
    Some((serial, state, evidence, earlier, left)) => {
      // One told and not answered takes new evidence in as one queued does,
      // and is queued again.
      let open = state == "open" || (left && news)
      // Merged into the one queued, or a repeat of one told: kept once. New
      // evidence replaces the queued one's, which it keeps among the newest
      // `EARLIER_KEPT` it took in.
      if open || !news {
        let earlier = if open && news && evidence != "" {
          [..earlier, evidence]
        } else {
          earlier
        }
        let earlier = earlier[(earlier.length() - EARLIER_KEPT).max(0):]
        tx.execute(
          "UPDATE backlog SET state=CASE WHEN ? THEN 'open' ELSE state END,value=MAX(value,?),evidence=CASE WHEN ? THEN ? ELSE evidence END,earlier=?,renewed=CASE WHEN ? THEN 1 ELSE renewed END,product=MAX(product,?),research=COALESCE(research,?),architecture=CASE WHEN NOT ? OR (state='open' AND architecture IS NULL) THEN architecture ELSE ? END,held=CASE WHEN ? THEN ? ELSE held END WHERE serial=?",
          [
            Int(if open { 1 } else { 0 }),
            // Rated again on nothing new, an architecture lead is no more.
            Int(
              if open && (news || c.architecture is None) {
                c.value
              } else {
                0
              },
            ),
            Int(if open && news { 1 } else { 0 }),
            Text(c.evidence),
            Text(earlier.to_owned().join("\n")),
            Int(if open && news { 1 } else { 0 }),
            // One queued that turns out to be about the product becomes a
            // product question.
            Int(if open && c.product { 1 } else { 0 }),
            match c.research {
              Some(r) if open && c.product => Text(r.stringify())
              _ => Null
            },
            // Queued as another kind, or now asked as one, it goes as that
            // kind does.
            Int(if open { 1 } else { 0 }),
            c.architecture.map_or(Null, v => Text(v)),
            // What it now rests on is as new as this.
            Int(if open && news { 1 } else { 0 }),
            Int64(at),
            Int64(serial),
          ],
        )
        return if open {
          Merged(serial)
        } else {
          Refused(
            Some(serial),
            "it was asked before, as question \{serial}, and this gives no evidence new since",
          )
        }
      }
      true
    }
    None if (resolved || explored) && !fresh =>
      return Refused(
        None,
        if resolved {
          "its problem \{quote(false, c.problem)} is verified resolved: new evidence reopens it"
        } else {
          "it was explored before: new evidence reopens it"
        },
      )
    None => resolved || explored
  }
  tx.execute(
    "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,renewed,research,product,architecture) VALUES(?,?,?,?,?,?,?,?,?,'open',?,?,?,?,?)",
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
      Int(if c.renewed || renewed || reopened is Some(_) { 1 } else { 0 }),
      c.research.map_or(Null, r => Text(r.stringify())),
      Int(if c.product { 1 } else { 0 }),
      c.architecture.map_or(Null, v => Text(v)),
    ],
  )
  let serial = tx.query("SELECT last_insert_rowid()", [])[0].int64(0)
  if is_exp {
    return Queued(serial, None)
  }
  make_room(tx, id, serial, leaving)
}

///|
/// Mandate `id`'s open questions, best first.
fn open_questions(tx : @db.Tx, id : String) -> Array[Candidate] raise {
  let open = tx
    .query(
      "SELECT serial,source,question,why,COALESCE(problem,''),evidence,value,cost,seen,renewed,(problem IS NULL OR NOT EXISTS (SELECT 1 FROM problems p WHERE p.id=b.id AND p.problem=b.problem)),research,product,architecture,MAX(seen,COALESCE(held,0)),COALESCE(checked,0) FROM backlog b WHERE id=? AND state='open'",
      [Text(id)],
    )
    .map(r => {
      let moved = moved_since(
        tx,
        id,
        "\{r.text(2)}\n\{r.text(3)}\n\{r.text(5)}",
        r.int64(14),
      )
      {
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
        product: r.int(12) == 1,
        research: if r.is_null(11) {
          None
        } else {
          Some(@json.parse(r.text(11)))
        },
        architecture: opt_text(r, 13),
        moved,
        unasked: moved != "" && r.int64(15) <= r.int64(14),
      }
    })
  open.sort_by((a, b) => b.rank().compare(a.rank()))
  open
}

///|
/// The power of two a quantity is in: a fingerprint that changes only when
/// it doubles or halves.
fn magnitude(n : Int64) -> Int32 {
  if n <= 0L {
    0
  } else {
    64 - n.clz()
  }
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
    product: false,
    seen: 0L,
    serial: 0L,
    research: None,
    architecture: None,
    moved: "",
    unasked: false,
  }
}

///|
/// The last pair mandate `id`'s reports gave as measured work since its
/// last steer, when it took a second or more: its seconds before and after
/// and the quality stated, the one timing its elapsed-work questions rest on
/// (docs/adr/0033): a planned interval, a simulated clock step, pickup lag
/// or a pair of unstated kind is evidence, never execution time, and a
/// later one of them hides no earlier work.
/// Read backwards to the latest steer or measured work, whichever came
/// last, and no further: rows before it decide nothing, and a year of them
/// is the cost of reading them.
fn measured_work(tx : @db.Tx, id : String) -> Work? raise {
  last_work(tx, id).filter(w => w.after >= 1.0)
}

///|
/// A report's measured work (docs/adr/0033): when it was kept, s; its
/// seconds before and after, the quality and the case (`reference`) it
/// states, and what it says it left unknown.
priv struct Work {
  at : Int64
  before : Double
  after : Double
  quality : String
  reference : String
  unknowns : String
}

///|
/// The last measured work mandate `id`'s reports gave since its last steer,
/// whatever it took: read backwards to the latest steer or measured work,
/// whichever came last, and no further.
fn last_work(tx : @db.Tx, id : String) -> Work? raise {
  for
    r in tx.query(
      (
        #|SELECT json_extract(request,'$.verb'),json_extract(request,'$.before'),
        #| json_extract(request,'$.after'),COALESCE(json_extract(request,'$.quality'),''),
        #| COALESCE(json_extract(request,'$.reference'),''),
        #| COALESCE(json_extract(request,'$.unknowns'),''),at
        #|FROM history WHERE id=?1 AND brief IS NOT NULL
        #| AND (json_extract(request,'$.verb')='steer'
        #|  OR (json_extract(request,'$.verb')='report'
        #|   AND json_extract(request,'$.timing')='work'))
        #|ORDER BY seq DESC LIMIT 1
      ),
      [Text(id)],
    ) {
    if r.text(0) == "steer" {
      return None
    }
    return Some({
      at: r.int64(6),
      before: @string.parse_double(r.text(1)),
      after: @string.parse_double(r.text(2)),
      quality: r.text(3),
      reference: r.text(4),
      unknowns: r.text(5),
    })
  }
  None
}

///|
/// How a closed issue's reason names the commit it landed as.
let landed_as : String = "landed as "

///|
/// How many landings a reconsideration may list: the newest of those it may
/// be about, whatever else landed (docs/adr/0069). The others stay kept: they
/// show a number or digits ambiguous (docs/adr/0063).
const LANDINGS_LISTED : Int32 = 20

///|
/// Keep landing `topic` of mandate `id`, seen landed as `sha` at `at` ms:
/// no report has named it yet (docs/adr/0048). Those not judged yet are
/// judged first, while each may still be listed (docs/adr/0053).
fn keep_landing(
  tx : @db.Tx,
  id : String,
  topic : String,
  sha : String,
  at : Int64,
) -> Unit raise {
  judge_landings(tx, id)
  tx.execute(
    "INSERT OR IGNORE INTO landings(id,topic,sha,at,covered) VALUES(?,?,?,?,0)",
    [Text(id), Text(topic), Text(sha), Int64(at)],
  )
}

///|
/// Whether report `text` names landing `topic` (`sha`) among the landings
/// `seen`, each its topic and commit (lower case), covered ones too: its
/// issue, its number unqualified where no other checkout of `seen` landed
/// that number (docs/adr/0053), or its commit (docs/adr/0051).
fn names_landing(
  text : String,
  topic : String,
  sha : String,
  seen : Array[(String, String)],
) -> Bool {
  let checkout = topic.split("#").next().map_or("", c => c.to_owned())
  let number = topic[checkout.length():].to_owned()
  names_word(text, topic) ||
  (
    names_word(text, number) &&
    seen.iter().all(s => s.0 == topic || !s.0.has_suffix(number))
  ) ||
  names_commit(text, sha, seen.map(s => s.1))
}

///|
/// Of all mandate `id`'s landings seen by `until` ms, each its topic and
/// commit (lower case), those that may make a report naming landing `topic`
/// (`sha`) ambiguous: of its number or its first seven digits, itself among
/// them. Each by an index, however many are kept (docs/adr/0063).
fn rivals(
  tx : @db.Tx,
  id : String,
  topic : String,
  sha : String,
  until : Int64,
) -> Array[(String, String)] raise {
  tx
  .query(
    (
      #|SELECT topic,lower(sha) FROM landings WHERE id=?1 AND +at<=?2
      #| AND substr(topic,instr(topic,'#'))=substr(?3,instr(?3,'#'))
      #|UNION SELECT topic,lower(sha) FROM landings WHERE id=?1 AND +at<=?2
      #| AND lower(substr(sha,1,7))=lower(substr(?4,1,7))
    ),
    [Text(id), Int64(until), Text(topic), Text(sha)],
  )
  .map(r => (r.text(0), r.text(1)))
}

///|
/// Of mandate ?1's landings seen by ?2 ms and uncovered, or not judged yet
/// when ?3 is 1, those of a number in ?4 or first seven digits in ?5, JSON
/// arrays: each by an index.
let named_query : String =
  #|SELECT rowid,topic,sha FROM landings WHERE id=?1 AND +at<=?2
  #| AND CASE ?3 WHEN 1 THEN covered IS NULL ELSE COALESCE(covered,0)=0 END
  #| AND substr(topic,instr(topic,'#')) IN (SELECT value FROM json_each(?4))
  #|UNION SELECT rowid,topic,sha FROM landings WHERE id=?1 AND +at<=?2
  #| AND CASE ?3 WHEN 1 THEN covered IS NULL ELSE COALESCE(covered,0)=0 END
  #| AND lower(substr(sha,1,7)) IN (SELECT value FROM json_each(?5))

///|
/// Mandate `id`'s report `request`, kept at `at` s: each landing seen by
/// then that it names is covered from then on, however many reports follow
/// (docs/adr/0048). With `judging`, only those not judged yet (NULL). Seen
/// by then is kept by `until` ms, by default the end of that second. Only
/// landings of a number or first seven digits the report holds are read,
/// however many are kept (docs/adr/0069).
fn cover(
  tx : @db.Tx,
  id : String,
  at : Int64,
  request : String,
  until~ : Int64 = at * 1000L + 999L,
  judging~ : Bool = false,
) -> Unit raise {
  fn keys(all : Array[String]) -> @moondb.Value {
    Text(Json::array(all.map(Json::string)).stringify())
  }

  let numbers = keys(numbers_in(request))
  let digits = keys(hashes_in(request).map(w => w[:7].to_owned()))
  for
    r in tx.query(named_query, [
      Text(id),
      Int64(until),
      Int(if judging { 1 } else { 0 }),
      numbers,
      digits,
    ]) {
    let (topic, sha) = (r.text(1), r.text(2))
    // Its rivals are read only for one the report may name.
    if names_landing(request, topic, sha, []) &&
      names_landing(request, topic, sha, rivals(tx, id, topic, sha, until)) {
      tx.execute("UPDATE landings SET covered=? WHERE rowid=?", [
        Int64(at),
        Int64(r.int64(0)),
      ])
    }
  }
}

///|
/// Mandate `id`'s landings not judged yet (`covered` NULL: kept before
/// coverage was, or covered by a wider rule), judged once from every report
/// kept since the oldest, and kept (docs/adr/0048). A turn's report was kept
/// at the millisecond its turn ended; of any other only the second is known
/// (docs/adr/0054). With none, no report is read.
fn judge_landings(tx : @db.Tx, id : String) -> Unit raise {
  let oldest = tx.query(
      "SELECT MIN(at) FROM landings WHERE id=? AND covered IS NULL",
      [Text(id)],
    )[0]
  if oldest.is_null(0) {
    return
  }
  for
    r in tx.query(
      (
        #|SELECT h.at,h.request,MIN(h.at*1000+999,COALESCE(a.ended,h.at*1000+999))
        #|FROM history h LEFT JOIN attempts a ON a.turn=h.turn AND a.id=h.id
        #|WHERE h.id=? AND h.brief IS NOT NULL AND h.at>=?
        #| AND json_extract(h.request,'$.verb')='report' ORDER BY h.seq
      ),
      [Text(id), Int64(oldest.int64(0) / 1000L)],
    ) {
    cover(tx, id, r.int64(0), r.text(1), until=r.int64(2), judging=true)
  }
  tx.execute("UPDATE landings SET covered=0 WHERE id=? AND covered IS NULL", [
    Text(id),
  ])
}

///|
/// The key every reconsideration is kept under in the backlog.
let reconsider_key : String = "runner:reconsider"

///|
/// How many open changes a reconsideration shows, the newest. Evidence kept
/// by every build so far lists those it showed first (docs/adr/0055).
const CHANGES_SHOWN : Int32 = 3

///|
/// Each checkout mandate ?1 has an open landing of, one seek of an index a
/// checkout, however many landings are kept.
let open_checkouts_query : String =
  #|WITH RECURSIVE c(name) AS (
  #| SELECT (SELECT MIN(substr(topic,1,instr(topic,'#')-1)) FROM landings WHERE id=?1 AND covered=0)
  #| UNION ALL SELECT (SELECT MIN(substr(topic,1,instr(topic,'#')-1)) FROM landings
  #|  WHERE id=?1 AND covered=0 AND substr(topic,1,instr(topic,'#')-1)>name) FROM c WHERE name IS NOT NULL)
  #|SELECT name FROM c WHERE name IS NOT NULL

///|
/// Mandate ?1's newest open landings since ?3 ms in the checkouts ?2, a JSON
/// array: no more than are listed read of each (docs/adr/0069).
let relevant_query : String =
  $|SELECT l.topic,l.sha FROM json_each(?2) c CROSS JOIN landings l ON l.rowid IN (
  $| SELECT rowid FROM landings WHERE id=?1 AND covered=0
  $| AND substr(topic,1,instr(topic,'#')-1)=c.value AND at>=?3
  $| ORDER BY at DESC,topic LIMIT \{LANDINGS_LISTED})
  $|ORDER BY l.at DESC,l.topic LIMIT \{LANDINGS_LISTED}

///|
/// The reconsideration mandate `b`'s evidence grounds once every ordinary
/// question is told (docs/adr/0044): its last optimization (measured work
/// since the last steer, faster after than before, on a case it names)
/// against the changes that landed since in a checkout it may act on (the
/// project's, or one the optimization names), none named by a report
/// since it landed, by issue or commit: as kept with the landing, never
/// from a window of recent reports (docs/adr/0048). A later measurement had the change
/// in place; a source the last pass could not read whole is no evidence.
/// One question showing the newest `CHANGES_SHOWN`, its evidence the
/// optimization and every open commit, those shown first; with no model, from the store alone.
/// The question counts those it leaves out, and `said` keeps each for its
/// turn's details (docs/adr/0065).
fn reconsideration(tx : @db.Tx, b : @core.Brief) -> Array[Candidate] raise {
  // The checkouts with an open landing first, those from before judged:
  // none, and nothing else is read.
  judge_landings(tx, b.id)
  let checkouts = tx
    .query(open_checkouts_query, [Text(b.id)])
    .map(r => r.text(0))
  guard !checkouts.is_empty() &&
    last_work(tx, b.id) is Some(w) &&
    w.after > 0.0 &&
    w.after < w.before &&
    w.reference != "" &&
    tx
    .query("SELECT 1 FROM following WHERE id=? AND retry=1", [Text(b.id)])
    .is_empty() else {
    return []
  }
  let home = home_checkouts(tx, b.id)
  let optimized = "\{w.reference} \{w.unknowns}"
  let relevant = checkouts.filter(c => {
    home.contains(c) || names_word(optimized, c)
  })
  // Each open change by its whole commit: two that share their first
  // digits are two changes.
  let open : Array[(String, String)] = []
  for
    r in tx.query(relevant_query, [
      Text(b.id),
      Text(Json::array(relevant.map(Json::string)).stringify()),
      Int64((w.at + 1L) * 1000L),
    ]) {
    let sha = r.text(1).to_lower()
    if !open.iter().any(o => o.1 == sha) {
      open.push((r.text(0), sha))
    }
  }
  guard open.length() > 0 else { return [] }
  let shown = open[:open.length().min(CHANGES_SHOWN)].map(o => {
    "\{o.0} (\{o.1[:o.1.length().min(7)]})"
  })
  let changes = shown.join(", ")
  let left_out = open[shown.length():].map(o => {
    Json::object({ "issue": Json::string(o.0), "commit": Json::string(o.1) })
  })
  let (more, zh_more) = match left_out.length() {
    0 => ("", "")
    n =>
      (
        " \{n} more such change\{if n == 1 { "" } else { "s" }} landed too: the turn's details name each by issue and commit.",
        "另有 \{n} 项同样的改动也已合入，这里没有列出：这一轮的细节写明了每一项的票号和提交。",
      )
  }
  let evidence = "\{w.at}: " + open.map(o => o.1).join(" ")
  let reference = line(w.reference, 120)
  let quality = if w.quality == "" {
    ""
  } else {
    ", quality “\{line(w.quality, 80)}”"
  }
  let (untested, zh_untested) = match line(w.unknowns, 160) {
    "" => ("", "")
    u =>
      (
        " It left untested: “\{u}”.",
        "当时留下未验证的：「\{u}」。",
      )
  }
  let c = grounded(
    reconsider_key,
    evidence,
    "Its last optimization took “\{reference}” from \{w.before} s to \{w.after} s\{quality}; since then \{changes} landed and no report has named it.\{more}\{untested} Does the optimization still hold with that change in place? Rerun the same case on a build with it and compare: a time past \{w.after} s or another outcome shows the two interact, the same shows they do not.",
    "最近一次优化把「\{reference}」从 \{w.before} 秒降到 \{w.after} 秒\{quality}；之后 \{changes} 已合入，没有回报提到它。\{zh_more}\{zh_untested}带上这项改动，优化还成立吗？用包含它的构建重跑同一用例并对比：超过 \{w.after} 秒或结果不同说明两者相互影响，相同则没有。",
    1,
    1,
  )
  if c.said is Some(Object(said)) && !left_out.is_empty() {
    said["left_out"] = Json::array(left_out)
  }
  [
    {
      ..c,
      why: "every question its own evidence grounds was told on the same evidence, and \{changes} landed after its last optimization with no report naming it: one bounded check from the store, no model, no new session",
    },
  ]
}

///|
/// The commits a reconsideration on `evidence` shows: the first of those it
/// lists, whichever build kept it (docs/adr/0055).
fn shown_commits(evidence : String) -> Array[String] {
  evidence
  .split(" ")
  .drop(1)
  .take(CHANGES_SHOWN)
  .map(c => c.to_owned())
  .collect()
}

///|
/// The optimization a reconsideration on `evidence` is of, by its time.
fn optimization_of(evidence : String) -> String {
  evidence.split(" ").next().map_or("", w => w.to_owned())
}

///|
/// Whether each commit the reconsideration on evidence `now` would show was
/// shown before, by one or another of those told on `told` for the same
/// optimization (docs/adr/0055). A build before docs/adr/0048 kept a commit,
/// told or chosen, by its first seven digits: they are the commit only while one whole
/// commit among the landings mandate `id` keeps has them, under however
/// many issues (docs/adr/0051).
fn all_shown(
  tx : @db.Tx,
  id : String,
  told : Array[String],
  now : String,
) -> Bool raise {
  let optimization = optimization_of(now) + " "
  let before = []
  for t in told {
    if t.has_prefix(optimization) {
      before.append(shown_commits(t))
    }
  }
  for sha in shown_commits(now) {
    if sha.length() != 7 && before.contains(sha) {
      continue
    }
    guard before.contains(sha[:sha.length().min(7)].to_owned()) &&
      tx.query(
        "SELECT COUNT(DISTINCT lower(sha)) FROM landings WHERE id=? AND lower(substr(sha,1,7))=?",
        [Text(id), Text(sha[:7].to_owned())],
      )[0].int(0) ==
      1 else {
      return false
    }
  }
  true
}

///|
/// Whether `c` continues a name or number: "app#1" is not "myapp#1" or
/// "app#10", "#1" not "web#1".
fn name_part(c : Char?) -> Bool {
  c is Some(c) &&
  (c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '-' || c == '_')
}

///|
/// Whether `text` names `word` as a word: not as part of a longer name or
/// number before it or after it.
fn names_word(text : String, word : String) -> Bool {
  if word.length() < 2 {
    return false
  }
  let mut from = 0
  while text[from:].find(word) is Some(i) {
    let at = from + i
    let end = at + word.length()
    let before = if at == 0 {
      None
    } else {
      text[:at].to_owned().rev_iter().next()
    }
    if !name_part(before) && !name_part(text[end:].get_char(0)) {
      return true
    }
    from = at + 1
  }
  false
}

///|
/// Whether `text` names commit `sha`: a word of seven hex digits or more,
/// in either case, that `sha` begins with or that begins with `sha`, and
/// that no other commit of `seen` (lower case) begins with or begins; a
/// longer hash that only shares its first digits is another commit, and
/// digits two commits share name neither.
fn names_commit(text : String, sha : String, seen : Array[String]) -> Bool {
  let sha = sha.to_lower()
  fn matches(w : String, s : String) {
    s.has_prefix(w) || w.has_prefix(s)
  }
  hashes_in(text)
  .iter()
  .any(w => matches(w, sha) && seen.iter().all(s => s == sha || !matches(w, s)))
}

///|
/// The words of `text`, in lower case, that may name a commit: seven hex
/// digits or more.
fn hashes_in(text : String) -> Array[String] {
  let words = []
  let word = StringBuilder()
  let mut hex = true
  for c in text.to_lower() + " " {
    if c.is_ascii_alphabetic() || c.is_ascii_digit() {
      word.write_char(c)
      hex = hex && (c.is_ascii_digit() || (c >= 'a' && c <= 'f'))
      continue
    }
    let w = word.to_string()
    if hex && w.length() >= 7 {
      words.push(w)
    }
    word.reset()
    hex = true
  }
  words
}

///|
/// The issue numbers `text` holds, each as "#N", whatever stands before or
/// after it: `names_word` says whether one is named.
fn numbers_in(text : String) -> Array[String] {
  text
  .split("#")
  .drop(1)
  .map(rest => {
    "#" + String::from_iter(rest.iter().take_while(c => c.is_ascii_digit()))
  })
  .collect()
}

///|
/// The least a year of history must be projected to hold, in bytes, to be
/// asked about: the first whole MB the question shows (docs/adr/0074).
const GROWTH_ASKED : Int64 = 1048576L

///|
/// The questions mandate `b`'s own evidence grounds, each with the numbers
/// it rests on, and none without them (docs/adr/0027): a criterion with no
/// evidence, the time its last measured work took, its history's growth over
/// a year in UTF-8 bytes from `GROWTH_ASKED` on, a call the runner repeated or the slowest one, reports refused,
/// an extra step the owner took by hand, repeated.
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
    if checked.contains(i + 1) {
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
  if measured_work(tx, id) is Some({ before, after, quality, .. }) {
    let before = " (\{before} s before)"
    let quality = if quality == "" {
      ""
    } else {
      ", quality “\{line(quality, 80)}”"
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
      "SELECT COUNT(*),COALESCE(SUM(octet_length(request)+COALESCE(octet_length(brief),0)),0),MIN(at),MAX(at) FROM history WHERE id=?",
      [Text(id)],
    )[0]
  let (rows, bytes) = (r.int(0), r.int64(1))
  let age = if r.is_null(2) { 0L } else { r.int64(3) - r.int64(2) }
  let year = if age >= 3600L { bytes * (365L * 86400L) / age } else { 0L }
  if rows >= 10 && year >= GROWTH_ASKED {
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
      "SELECT kind,key,samples,base,json_extract(observed,'$.since_told') FROM signals WHERE id=? AND opened IS NULL ORDER BY kind,key",
      [Text(id)],
    ) {
    let samples = parse_int64_array(s.text(2))
    let op = s.text(1).split(SIZED).next().map_or(s.text(1), w => w.to_owned())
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
    } else if s.text(0) == latency && !s.is_null(3) {
      // Those a told slowdown covers are answered (docs/adr/0077).
      let fresh = samples[(samples.length() - opt_int(s, 4).unwrap_or(KEPT)).max(
          0,
        ):]
      guard fresh.length() >= BASELINE else { continue }
      let m = median(fresh)
      if m >= SLOWER_BY {
        // Slow at another size of answer is other work, asked about apart
        // (docs/adr/0080).
        let size = s.text(1).strip_prefix(op).unwrap_or("")
        let (en_sizes, zh_sizes) = sizes_said(s.text(1))
        let c = grounded(
          "runner:slow:\{op}",
          "2^\{magnitude(m)} ms\{size}",
          "`\{line(op, 80)}` takes a median \{m} ms over its last \{fresh.length()} calls for this mandate (\{en_sizes}): can it be avoided or made faster at equal quality?",
          "`\{line(op, 80)}` 为这个任务最近 \{fresh.length()} 次调用的中位耗时是 \{m} 毫秒（\{zh_sizes}）：能否省掉或在质量不变时更快？",
          2,
          1,
        )
        out.push({ ..c, said: c.said.map(said => asks_of(said, s.text(1))), })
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
  // What the owner is made to do by hand is about the product's use.
  out.append(friction_questions(tx, b).map(c => { ..c, product: true, }))
  out.append(research_questions(tx, b))
  out
}

///|
/// How many of a mandate's latest turns, and of its latest kept writes,
/// its friction questions read: a bounded read, whatever its history holds.
const FRICTION_TURNS : Int32 = 20

///|
const FRICTION_WRITES : Int32 = 50

///|
/// How many times an extra step by hand recurs before it is asked about:
/// one is a mistake, not friction.
const FRICTION_AT : Int32 = 2

///|
/// Two turns or more, named in English ("turns 3, 5 and 7") and in
/// Chinese ("第 3、5、7 轮").
fn turns_named(turns : Array[Int32]) -> (String, String) {
  let shown = turns.map(t => t.to_string())
  let most = shown[:shown.length() - 1].to_owned().join(", ")
  (
    "turns \{most} and \{shown[shown.length() - 1]}",
    "第 \{shown.join("、")} 轮",
  )
}

///|
/// The columns of a kept write `withdrawn_checks` reads.
let check_columns : String = "turn,COALESCE(json_extract(request,'$.verb'),''),COALESCE(json_extract(request,'$.check'),0),COALESCE(json_extract(request,'$.validation'),'')<>'' AND TRIM(COALESCE(json_extract(request,'$.failed'),''))='',COALESCE(json_extract(request,'$.withdraw'),0)"

///|
/// Of a mandate's kept `writes`, oldest first, each its turn (NULL by hand),
/// verb, check, whether it attests it, and the check it withdraws: the turns
/// whose attested check was withdrawn by hand, in order, and how many turns
/// attested one (docs/adr/0043).
fn withdrawn_checks(writes : Array[@moondb.Row]) -> (Array[Int32], Int32) raise {
  // Each check's live attestation: the agent's turn that wrote it, or
  // None for the owner's own.
  let attested : Map[Int32, Int32?] = Map([])
  let corrected = []
  let mut attesting = 0
  for w in writes {
    let turn = opt_int(w, 0)
    let (check, attests, withdraw) = (w.int(2), w.int(3) == 1, w.int(4))
    if w.text(1) is ("finish" | "steer") {
      attested.clear()
    }
    if w.text(1) != "report" {
      continue
    }
    if check > 0 {
      if attests {
        attested[check] = turn
        if turn is Some(_) {
          attesting = attesting + 1
        }
      } else {
        attested.remove(check)
      }
    }
    if withdraw > 0 {
      if turn is None &&
        attested.get(withdraw) is Some(Some(t)) &&
        !corrected.contains(t) {
        corrected.push(t)
      }
      attested.remove(withdraw)
    }
  }
  corrected.sort()
  (corrected, attesting)
}

///|
/// The questions recurring handoff friction grounds (docs/adr/0041): an
/// extra step the owner took by hand, attributable to the handoff and
/// repeated since the last steer, each with the step, its count, its cost
/// and the comparison a simpler flow is tested by. A turn given up with
/// `runner resolve` (an automatic recovery is none), and a check the agent's
/// accepted report attested that the owner withdrew by hand with `mandate
/// report --withdraw` (docs/adr/0043): a report beside the agent's, a new
/// check, a milestone, a steer, a pause, or a withdrawal of the owner's own
/// check is none. Read from the store's structured fields, with no model,
/// no text, and no write.
fn friction_questions(tx : @db.Tx, b : @core.Brief) -> Array[Candidate] raise {
  let out = []
  let since = tx.query(
      "SELECT COALESCE(MAX(seq),0),COALESCE(MAX(json_extract(brief,'$.revision')),0) FROM history WHERE id=? AND brief IS NOT NULL AND json_extract(request,'$.verb')='steer'",
      [Text(b.id)],
    )[0]
  let (steer_seq, steer_revision) = (since.int64(0), since.int(1))
  let recovered = tx.query(
    "SELECT turn,ended-started FROM (SELECT turn,outcome,started,ended FROM attempts WHERE id=? AND revision>=? ORDER BY turn DESC LIMIT \{FRICTION_TURNS}) WHERE outcome='resolved' AND ended IS NOT NULL ORDER BY turn",
    [Text(b.id), Int(steer_revision)],
  )
  let n = recovered.length()
  if n >= FRICTION_AT {
    let (turns, zh_turns) = turns_named(recovered.map(r => r.int(0)))
    let waited = recovered.map(r => r.int64(1).max(0L))
    let minutes = median(waited[:]) / 60000L
    out.push(
      grounded(
        "runner:friction:recovered",
        "2^\{magnitude(n.to_int64())} recovered",
        "The owner recovered its handoff by hand \{n} times since the last steer: \{turns} were given up with `runner resolve` after a median \{minutes} min outstanding, 2 steps each (read `runner status`, run `runner resolve`), \{2 * n} in all. What keeps the handoff from finishing, or recovering, on its own, and would a flow with none of those steps finish as often? Compare the owner's steps per handoff before and after.",
        "从上次转向以来，负责人手工恢复了它的交接 \{n} 次：\{zh_turns}在中位挂起 \{minutes} 分钟后用 `runner resolve` 放弃，每次 2 步（读 `runner status`、执行 `runner resolve`），共 \{2 * n} 步。是什么让交接不能自己完成或自己恢复？一个不需要这些步骤的流程能同样完成吗？比较前后每次交接负责人的步数。",
        1,
        0,
      ),
    )
  }
  // Kept writes since the last steer, the newest, oldest first: each
  // report's check, whether it attests it, and the check it withdraws.
  let writes = tx.query(
    "SELECT \{check_columns} FROM (SELECT seq,turn,request FROM history WHERE id=? AND seq>? AND brief IS NOT NULL ORDER BY seq DESC LIMIT \{FRICTION_WRITES}) ORDER BY seq",
    [Text(b.id), Int64(steer_seq)],
  )
  let (corrected, _) = withdrawn_checks(writes)
  let n = corrected.length()
  if n >= FRICTION_AT {
    let (turns, zh_turns) = turns_named(corrected)
    out.push(
      grounded(
        "runner:friction:corrected",
        "2^\{magnitude(n.to_int64())} corrected",
        "The owner corrected its handoff by hand \{n} times since the last steer: withdrew with `mandate report --withdraw` the check the agent's accepted report of \{turns} attested, \{n} extra steps to undo a result the agent had called verified. What did the agent's check miss that the owner found, and would a check or instructions that catch it leave nothing to withdraw? Compare the owner's withdrawals per attested check before and after.",
        "从上次转向以来，负责人手工纠正了它的交接 \{n} 次：用 `mandate report --withdraw` 撤回了代理在\{zh_turns}已被接受的回报里证实的检查，多了 \{n} 步来撤销代理称为已验证的结果。代理的检查漏掉了什么被负责人发现？能捕捉到它的检查或说明能不能让负责人无需撤回？比较前后每个已证实检查的撤回次数。",
        1,
        0,
      ),
    )
  }
  out
}

///|
/// The research questions mandate `b`'s own evidence grounds
/// (docs/adr/0029): how others solved the problem it last named and still
/// has open, and how others reach its last measured work's result faster;
/// each with the decision a result could change.
fn research_questions(tx : @db.Tx, b : @core.Brief) -> Array[Candidate] raise {
  let asks = (
    c : Candidate,
    thread : String,
    problem : String,
    en : String,
    zh : String,
  ) => {
    ..c,
    research: Some(
      Json::object({
        "thread": Json::string(thread),
        "problem": Json::string(problem),
        "decides": Json::string(en),
        "decides_zh": Json::string(zh),
      }),
    ),
  }
  let out = []
  for
    r in tx.query(
      "SELECT problem,fact FROM problems WHERE id=? AND status='open' ORDER BY turn DESC LIMIT 1",
      [Text(b.id)],
    ) {
    let p = line(r.text(0), 80)
    let fact = line(r.text(1), 160)
    let last = if fact == "" { "" } else { " (last: “\{fact}”)" }
    let zh_last = if fact == "" { "" } else { "（最近：「\{fact}」）" }
    out.push(
      asks(
        grounded(
          "runner:research:\{p}",
          "open",
          "Problem “\{p}” is still open\{last}: how have others solved this kind of problem, why that way and at what cost, and what of it would transfer here?",
          "问题「\{p}」仍未解决\{zh_last}：别人怎么解决这类问题、为什么那样做、代价是什么，哪些能搬到这里？",
          2,
          1,
        ),
        p,
        p,
        "how this mandate deals with “\{p}”",
        "这个任务怎么处理「\{p}」",
      ),
    )
  }
  if measured_work(tx, b.id) is Some({ after, .. }) {
    out.push(
      asks(
        grounded(
          "runner:research:measured-time",
          "2^\{magnitude(after.to_int64())} s",
          "Its last measurement took \{after} s: how do comparable tools or methods reach the same result faster, and would that transfer here at equal quality?",
          "最近一次测量耗时 \{after} 秒：同类工具或方法怎样更快得到同样的结果，在质量不变时能搬到这里吗？",
          1,
          1,
        ),
        "runner:research:measured-time",
        "",
        "whether to try another method for this measurement",
        "要不要为这次测量换一种方法",
      ),
    )
  }
  if open_choice(tx, b) is Some((decide, options, criterion, evidence)) {
    let shown = options.map(o => "“\{o}”")
    let en_options = shown.join(" or ")
    let zh_options = shown.join("还是")
    let c = line(b.criteria[criterion - 1], 80)
    let key = "runner:research:choice:\{decide}"
    out.push({
      ..asks(
        grounded(
          key,
          evidence,
          "Work on criterion \{criterion}, “\{c}”, left a choice open, \{decide}: \{en_options} (\{evidence}). How do comparable products handle this choice, why that way and at what cost, and which part would transfer here?",
          "验收标准 \{criterion}「\{c}」的工作留下一个未定的选择，\{decide}：\{zh_options}（\{evidence}）。同类产品怎么处理这个选择、为什么那样做、代价是什么，哪部分能搬到这里？",
          1,
          1,
        ),
        key,
        "",
        "\{decide}: \{en_options}",
        "\{decide}：\{zh_options}",
      ),
      product: true,
    })
  }
  // Concluded on the same evidence: answered, never looked up again.
  out.filter(c => {
    !(concluded(
      tx,
      b.id,
      c.research.map_or("", r => field(r, "thread")),
      terms(c.question),
    )
    is Some((_, before)) &&
    before.contains(c.evidence))
  })
}

///|
/// The report field naming the product choice a turn's work left open
/// (docs/adr/0038).
let choice_field : String = "choice"

///|
/// The product choice mandate `b`'s work left open, as the latest turn
/// that named one since its last steer said it (docs/adr/0038): what to
/// decide, its options, the number of the criterion it bears on and the
/// evidence of the work that exposed it. None when that turn settled it
/// (`chosen`), or named a wish rather than a decision: no two distinct
/// options, no evidence, or no criterion of this mandate. Code reads it,
/// with no model; a choice said again on the same evidence is the same.
fn open_choice(
  tx : @db.Tx,
  b : @core.Brief,
) -> (String, Array[String], Int32, String)? raise {
  // Turns claimed after the last steer: a steer's revision and later.
  guard tx
    .query(
      "SELECT json_extract(detail,'$.\{choice_field}') FROM attempts WHERE id=?1 AND revision>=(SELECT COALESCE(MAX(json_extract(brief,'$.revision')),0) FROM history WHERE id=?1 AND brief IS NOT NULL AND json_extract(request,'$.verb')='steer') AND outcome NOT IN ('reviewed','rejected') AND json_extract(detail,'$.\{choice_field}') IS NOT NULL ORDER BY turn DESC LIMIT 1",
      [Text(b.id)],
    )
    .get(0)
    is Some(r) &&
    @json.parse(r.text(0))
    is ({ "options": Array(listed), "criterion": Number(n, ..), .. } as said) else {
    return None
  }
  let decide = line(field(said, "decide"), 120)
  let evidence = line(field(said, "evidence"), 160)
  let options : Array[String] = []
  for o in listed {
    if o is String(text) &&
      line(text, 60) is o &&
      o != "" &&
      !options.contains(o) {
      options.push(o)
    }
  }
  let criterion = n.to_int()
  guard decide != "" &&
    evidence != "" &&
    options.length() >= 2 &&
    criterion.to_double() == n &&
    criterion >= 1 &&
    criterion <= b.criteria.length() &&
    field(said, "chosen") == "" else {
    return None
  }
  Some((decide, options, criterion, evidence))
}

///|
/// Of the questions mandate `b`'s evidence grounds, those not yet told on
/// the same evidence, best first: one told before on other evidence is
/// renewed.
fn fresh_questions(tx : @db.Tx, b : @core.Brief) -> Array[Candidate] raise {
  match untold(tx, b, grounded_questions(tx, b)) {
    [] => untold(tx, b, reconsideration(tx, b))
    out => out
  }
}

///|
/// Of `grounded`, those not yet told on the same evidence, best first; a
/// reconsideration, those that show a change not shown yet.
fn untold(
  tx : @db.Tx,
  b : @core.Brief,
  grounded : Array[Candidate],
) -> Array[Candidate] raise {
  let out = []
  for c in grounded {
    let told = told_on(tx, b.id, c.problem)
    // One told by a build before docs/adr/0080 rests on a line a size.
    if told.iter().any(t => t.split("\n").contains(c.evidence)) ||
      (c.problem == reconsider_key && all_shown(tx, b.id, told, c.evidence)) {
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
/// The evidence each question told to mandate `id` under `problem` rests on.
fn told_on(tx : @db.Tx, id : String, problem : String) -> Array[String] raise {
  tx
  .query(
    "SELECT evidence FROM backlog WHERE id=? AND problem=? AND state='tried'",
    [Text(id), Text(problem)],
  )
  .map(r => r.text(0))
}

///|
/// Withdraw each reconsideration now due, none of its mandate's turns out,
/// that would show only changes shown before: one an earlier build chose
/// (docs/adr/0055). Its mandate waits again and is selected for, its
/// landings as they were. With none due it reads the enrollments alone.
fn withdraw_shown(tx : @db.Tx) -> Unit raise {
  for
    r in tx.query(
      "SELECT id,json_extract(chosen,'$.evidence') FROM enrollment e WHERE due<=? AND wake_kind='chosen' AND json_extract(chosen,'$.key')=? AND NOT EXISTS (SELECT 1 FROM attempts a WHERE a.id=e.id AND ended IS NULL)",
      [Int64(@jobs.clock(tx)), Text(reconsider_key)],
    ) {
    let id = r.text(0)
    if all_shown(tx, id, told_on(tx, id, reconsider_key), r.text(1)) {
      reset_to_wait(tx, id, Chosen)
    }
  }
}

///|
/// How many technical explorations in a row a product question then goes
/// before (docs/adr/0056).
const TECHNICAL_ROW : Int32 = 2

///|
/// Whether mandate `id`'s last `TECHNICAL_ROW` explorations its conversation
/// answered were all about internals: read from its own attempts, so a
/// restart, a deferral, one never answered or another mandate's moves
/// nothing.
fn turned_inward(tx : @db.Tx, id : String) -> Bool raise {
  let last = tx.query(
    "SELECT EXISTS(SELECT 1 FROM backlog b WHERE b.id=a.id AND b.turn=a.turn AND product=1) FROM attempts a WHERE id=? AND wake LIKE ? AND outcome IN ('verified','unchanged','waiting','progress','rejected') ORDER BY turn DESC LIMIT \{TECHNICAL_ROW}",
    [Text(id), Text(exploration_why + "%")],
  )
  last.length() == TECHNICAL_ROW && last.iter().all(r => r.int(0) == 0)
}

///|
/// Whether `c` is about a severe failure of mandate `id`: of high benefit,
/// on a problem still open whose last attempt failed. No product question
/// goes before it.
fn severe(tx : @db.Tx, id : String, c : Candidate) -> Bool raise {
  let problem = match c.research.map_or("", r => field(r, "problem")) {
    "" => c.problem
    p => p
  }
  c.value >= 2 &&
  !tx
  .query(
    "SELECT 1 FROM problems WHERE id=? AND problem=? AND status='open' AND failed IS NOT NULL",
    [Text(id), Text(problem)],
  )
  .is_empty()
}

///|
/// Mandate `b`'s next question of those queued (`open`, best first) and,
/// `proactive`, those its own evidence grounds, with why it won but for its
/// pace: the best queued, else the best grounded; but proactive, once its
/// explorations turned inward, the best about the product or its use, queued
/// first, unless a severe failure leads (docs/adr/0056). With none of these,
/// a queued architecture lead, only of high benefit (docs/adr/0071).
fn next_question(
  tx : @db.Tx,
  b : @core.Brief,
  open : Array[Candidate],
  proactive~ : Bool,
  slowed~ : Bool,
) -> (Candidate, String)? raise {
  let upkeep = open
    .iter()
    .find_first(c => c.architecture is Some(_) && c.value >= 2)
  let open = open.filter(c => c.architecture is None)
  let inward = proactive && turned_inward(tx, b.id)
  let fresh = if proactive && (open.is_empty() || inward) {
    fresh_questions(tx, b)
  } else {
    []
  }
  let pool = if open.is_empty() { fresh } else { open }
  guard pool.get(0) is Some(top) else {
    return upkeep.map(c => {
      (c, "nothing else to ask: an architecture lead, " + paced(c, slowed~))
    })
  }
  let all = [..open, ..fresh]
  let product = if inward && !top.product {
    all.iter().find_first(c => c.product)
  } else {
    None
  }
  // Whichever way a product question would win, a severe failure goes first.
  if product is Some(_) || top.product {
    for c in all {
      if severe(tx, b.id, c) {
        return Some(
          (
            c,
            "a severe failure, ahead of a product question: " +
            paced(c, slowed~),
          ),
        )
      }
    }
  }
  if product is Some(c) {
    return Some(
      (
        c,
        "a product question after \{TECHNICAL_ROW} technical explorations in a row, ahead of \{pool.length()} question(s) otherwise next: " +
        paced(c, slowed~),
      ),
    )
  }
  let why = reason(top, pool.length(), slowed~)
  Some(
    (
      top,
      if open.is_empty() {
        "nothing is queued: of \{pool.length()} question(s) the mandate's own evidence grounds, " +
        why
      } else {
        why
      },
    ),
  )
}

///|
/// Which of an exploring mandate's questions is next and when it is
/// eligible, by the one path every source takes (docs/adr/0027): a newly
/// measured anomaly at once; else its `next_question`, when its pace lets it
/// go alone (`Pace::alone`). Only a mandate free for one is given it: waiting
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
  let why = opt_text(e, 2).unwrap_or("")
  let untold = tx
    .query(
      "SELECT kind,key,episodes,COALESCE(json_extract(observed,'$.cost'),'null') FROM signals WHERE id=? AND opened IS NOT NULL AND offered IS NULL ORDER BY opened,COALESCE(json_extract(observed,'$.cost.failed'),json_extract(observed,'$.cost.excess'),0) DESC LIMIT 1",
      [Text(id)],
    )
    .get(0)
  let waits = e.int(3) == 1 &&
    p.due_ms is None &&
    p.awaits is Some(_) &&
    is_waiting_wake(why)
  // A speculative wake not yet told gives way to a measured anomaly, but for
  // harm to a mandate, which goes before it (docs/adr/0088).
  let replaced = e.int(3) == 0 &&
    (p.due_ms is Some(_) || p.unread is Some(_)) &&
    untold is Some(_) &&
    (lead_of(why) is Some(_) || chosen_of(why) is Some(_)) &&
    !(chosen_json(tx, id) is Some(c) && field(c, "key").has_prefix(harm_key))
  guard waits || replaced else { return }
  let harm = if e.int(0) >= 2 { harm_question(tx, p.brief) } else { None }
  let pace = pace_of(tx, id, e.int(1), e.int(4))
  let slowed = pace.slowed()
  let open = open_questions(tx, id)
  let (wake, kind_meta, eligible, chosen) : (
    String,
    WakeKind?,
    Int64,
    Map[String, Json],
  ) = match untold {
    Some(r) if harm is None =>
      (
        measured_why(r.text(0), r.text(1), r.int(2)),
        Some(Measured(r.text(0), r.text(1), r.int(2))),
        at,
        {
          "source": "measured",
          "question": Json::string("\{r.text(0)} of \{r.text(1)}"),
          "cost": @json.parse(r.text(3)),
          "reason": Json::string(
            "a newly measured anomaly: investigated on the next eligible pass, ahead of \{open.length()} queued question(s) and of any slowdown",
          ),
        },
      )
    _ => {
      let next = match harm {
        Some(c) =>
          Some(
            (
              c,
              "harm done to a mandate, ahead of \{open.length()} queued question(s) and of any cost of the runner's own: " +
              paced(c, slowed~),
            ),
          )
        None =>
          next_question(tx, p.brief, open, proactive=e.int(0) >= 2, slowed~)
      }
      match next {
        Some((c, reason)) => {
          // Queued, it has a row; chosen from the evidence now, none.
          let queued = c.serial > 0L
          let shown : Map[String, Json] = {
            "source": if queued {
              "agent"
            } else {
              "runner"
            },
            "question": Json::string(c.question),
            "reason": Json::string(reason),
          }
          let others = beside(open, c)
          if !others.is_empty() {
            shown["reason"] = Json::string(
              "\{reason}; with \{others.length()} more question(s) about \{quote(false, c.problem)}, in one message",
            )
            shown["together"] = Json::array(
              others.map(o => Json::string(o.question)),
            )
          }
          if queued {
            shown["why"] = Json::string(c.why)
          } else {
            c.rests(shown)
          }
          (
            if queued {
              lead_why(c.question)
            } else {
              chosen_why(c.question)
            },
            Some(if queued { Lead(c.serial) } else { Chosen }),
            at.max(pace.alone(c)),
            asking(c, shown),
          )
        }
        None => ("", None, 0L, Map([]))
      }
    }
  }
  guard kind_meta is Some(k) else {
    // A source read in part may hide what a reconsideration rests on: not
    // looked at, it is selected for again once read whole (docs/adr/0064).
    tx.execute(
      "UPDATE enrollment SET looked=CASE WHEN NOT EXISTS (SELECT 1 FROM following f WHERE f.id=enrollment.id AND retry=1) THEN ? END,chosen=NULL,wake_kind=NULL,wake_ref=NULL WHERE id=?",
      [Int64(at), Text(id)],
    )
    return
  }
  let (wk, wr) = k.columns()
  chosen["eligible_ms"] = Json::string(eligible.to_string())
  tx.execute(
    "UPDATE enrollment SET due=?,hold=0,phase='explore',why=?,wake_kind=?,wake_ref=?,chosen=?,looked=? WHERE id=?",
    [
      Int64(eligible),
      Text(wake),
      Text(wk),
      Text(wr),
      Text(Json::object(chosen).stringify()),
      Int64(at),
      Text(id),
    ],
  )
}

///|
/// Keep in `chosen` what question `self`, the runner's own, rests on.
fn Candidate::rests(self : Candidate, chosen : Map[String, Json]) -> Unit {
  chosen["key"] = Json::string(self.problem)
  chosen["evidence"] = Json::string(self.evidence)
  chosen["said"] = self.said.unwrap_or(Json::null())
}

///|
/// Plan `p` as its turn is about to be typed: a reconsideration chosen
/// before later landings were read is asked of those too, its question,
/// reason and evidence kept as one, when it was due (docs/adr/0064). Any
/// other plan as it is; so is one whose last optimization is another since,
/// or whose landings now ground no question not told. Err names the source
/// it waits for, read in part since the turn was claimed. From the store
/// alone, once a delivery.
fn refreshed(tx : @db.Tx, p : Plan) -> Result[Plan, String] raise {
  let kept = tx.query(
    "SELECT chosen,(SELECT source FROM following f WHERE f.id=e.id AND retry=1) FROM enrollment e WHERE id=?",
    [Text(p.brief.id)],
  )
  guard kept.get(0) is Some(r) &&
    reconsiders(p.due_reason, opt_text(r, 0)) is Some(chosen) else {
    return Ok(p)
  }
  if opt_text(r, 1) is Some(source) {
    return Err(source)
  }
  guard chosen.get("evidence") is Some(String(before)) &&
    untold(tx, p.brief, reconsideration(tx, p.brief)).get(0) is Some(c) &&
    c.evidence != before &&
    optimization_of(c.evidence) == optimization_of(before) else {
    return Ok(p)
  }
  chosen["question"] = Json::string(c.question)
  c.rests(chosen)
  let due_reason = chosen_why(c.question)
  tx.execute("UPDATE enrollment SET why=?,chosen=? WHERE id=?", [
    Text(due_reason),
    Text(Json::object(asking(c, chosen)).stringify()),
    Text(p.brief.id),
  ])
  Ok({ ..p, due_reason, })
}

///|
/// The choice kept as `chosen` when a wake due for `why` is a
/// reconsideration's.
fn reconsiders(why : String, chosen : String?) -> Map[String, Json]? raise {
  guard chosen_of(why) is Some(_) &&
    chosen is Some(text) &&
    @json.parse(text) is Object(fields) &&
    fields.get("key") == Some(Json::string(reconsider_key)) else {
    return None
  }
  Some(fields)
}

///|
/// Why a reconsideration waits for `source`, for status.
fn unread_why(source : String) -> String {
  "a reconsideration waits until \{source} is read whole, its last read incomplete: it is then asked of every change read by then"
}

///|
/// What the selection chose, with the research `c` asks for and what it
/// could change, when it does (docs/adr/0029).
fn asking(c : Candidate, chosen : Map[String, Json]) -> Map[String, Json] {
  if c.research is Some(r) {
    chosen["research"] = r
  }
  if c.product {
    chosen["product"] = true
  }
  // Why now, for a reconsideration (docs/adr/0044).
  if c.source == "runner" && c.why != "" {
    chosen["why"] = Json::string(c.why)
  }
  chosen
}

///|
/// Why `c` won, of `n`, for status.
fn reason(c : Candidate, n : Int32, slowed~ : Bool) -> String {
  "ranked first of \{n}: " + paced(c, slowed~)
}

///|
/// What `c` was ranked and is paced by, for status.
fn paced(c : Candidate, slowed~ : Bool) -> String {
  let benefit = benefits[c.value.min(2)]
  let cost = costs[c.cost.min(2)]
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
/// last turn, that a measured anomaly waits for, or, proactive and
/// waiting, that a change landed for since it was (docs/adr/0044): as a
/// pass begins, so that a check's evidence goes first. Every other pass
/// reads a few columns and an index.
fn select_all(tx : @db.Tx) -> Unit raise {
  withdraw_shown(tx)
  look_for_harm(tx)
  let due = tx.query(
    "SELECT id FROM enrollment e WHERE explore>0 AND ((due IS NULL AND looked IS NULL) OR EXISTS (SELECT 1 FROM signals s WHERE s.id=e.id AND opened IS NOT NULL AND offered IS NULL) OR (explore>=2 AND due IS NULL AND EXISTS (SELECT 1 FROM landings l WHERE l.id=e.id AND l.at>e.looked)))",
    [],
  )
  if due.is_empty() {
    return
  }
  for r in due {
    offer(tx, r.text(0))
  }
}

///|
/// Select for mandate `id` alone.
fn offer(tx : @db.Tx, id : String) -> Unit raise {
  if plan_for(tx, id) is Some(p) {
    select(tx, p)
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
    (Some(q), _) => {
      // Only consult enrollment's stored lead serial when this turn was
      // delivered for that lead (linked evidence pre-empts without clearing
      // enrollment.wake_kind).
      let serial = tx
        .query(
          "SELECT wake_ref FROM enrollment WHERE id=? AND wake_kind='lead' AND wake_ref IS NOT NULL",
          [Text(id)],
        )
        .get(0)
        .bind(r => Some(@string.parse_int64(r.text(0))) catch { _ => None })
      match serial {
        Some(s) =>
          tx.execute(
            "UPDATE backlog SET state='tried',told=?,turn=? WHERE serial=? AND id=? AND state='open'",
            [Int64(at), Int(number), Int64(s), Text(id)],
          )
        None =>
          tx.execute(
            "UPDATE backlog SET state='tried',told=?,turn=? WHERE id=? AND state='open' AND question=?",
            [Int64(at), Int(number), Text(id), Text(q)],
          )
      }
    }
    (_, Some(q)) => {
      guard chosen_json(tx, id) is Some(Object(c)) else { return }
      let c = Json::object(c)
      tx.execute(
        "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,told,turn,research,product) VALUES(?,'runner',?,'',?,?,?,1,1,'tried',?,?,?,?,?)",
        [
          Text(id),
          Text(q),
          Text(field(c, "key")),
          Text(field(c, "evidence")),
          Text(terms(q).join(" ")),
          Int64(at),
          Int64(at),
          Int(number),
          match c {
            { "research": Object(_) as r, .. } => Text(r.stringify())
            _ => Null
          },
          Int(if c is { "product": true, .. } { 1 } else { 0 }),
        ],
      )
    }
    _ => ()
  }
}

///|
/// Keep of the questions told mandate `id` the newest `TRIED_KEPT`, one not
/// answered going last, and as many of those refused: never an open one.
fn prune_told(tx : @db.Tx, id : String) -> Unit raise {
  tx.execute(
    "DELETE FROM backlog WHERE id=?1 AND state<>'open' AND serial NOT IN (SELECT serial FROM backlog b WHERE id=?1 AND state NOT IN ('open','refused') ORDER BY \{unanswered_row} DESC,serial DESC LIMIT ?2) AND serial NOT IN (SELECT serial FROM backlog WHERE id=?1 AND state='refused' ORDER BY serial DESC LIMIT ?2)",
    [Text(id), Int(TRIED_KEPT)],
  )
}

///|
/// The sentence a chosen exploration of mandate `id` says, in the owner's

///|
/// The parsed `enrollment.chosen` JSON for mandate `id`, if set.
fn chosen_json(tx : @db.Tx, id : String) -> Json? raise {
  tx
  .query("SELECT chosen FROM enrollment WHERE id=? AND chosen IS NOT NULL", [
    Text(id),
  ])
  .get(0)
  .map(r => @json.parse(r.text(0)))
}

///|
/// The sentence a chosen exploration of mandate `id` says, in the owner's
/// language (`zh`).
fn chosen_said(tx : @db.Tx, id : String, zh : Bool) -> String? raise {
  chosen_json(tx, id).bind(j => {
    match j {
      { "said": { "en": String(en), "zh": String(cn), .. }, .. } =>
        Some(if zh { cn } else { en })
      _ => None
    }
  })
}

///|
/// Why the agent named the lead `question`, as its report said, to follow
/// the question in the owner's language (`zh`), or ""; of an architecture
/// lead, also what it rests on and how to check it.
fn lead_rationale(
  tx : @db.Tx,
  id : String,
  question : String,
  zh : Bool,
) -> String raise {
  tx
  .query(
    "SELECT why,evidence,architecture FROM backlog WHERE id=? AND source='agent' AND question=? ORDER BY serial DESC LIMIT 1",
    [Text(id), Text(question)],
  )
  .get(0)
  .map_or("", r => {
    let said = (i : Int32) => sentence(zh, r.text(i))
    let why = if r.text(0) == "" { "" } else { " " + said(0) }
    if r.is_null(2) {
      why
    } else if zh {
      "\{why}依据：\{said(1)}验证办法：\{said(2)}"
    } else {
      "\{why} Seen: \{said(1)} To check it: \{said(2)}"
    }
  })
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
  research : Int32,
  last_turn : Int32,
) -> Json raise {
  let open = open_questions(tx, id)
  let tried = tx.query(
      "SELECT COUNT(*),COALESCE(SUM(found),0) FROM backlog WHERE id=? AND state NOT IN ('open','refused')",
      [Text(id)],
    )[0]
  let out : Map[String, Json] = {
    "policy": Json::string(policy_name(explore)),
    "quiet": ToJson::to_json(quiet),
    "slowed": Json::boolean(pace_of(tx, id, quiet, last_turn).slowed()),
    "told": ToJson::to_json(tried.int(0)),
    "found": ToJson::to_json(tried.int(1)),
    "research": research_of(tx, id, research),
    "change": Json::string(
      "runner explore \{id} --policy proactive|evidence|off: proactive also asks a question its own evidence grounds when nothing is queued, and prefers one about the product after \{TECHNICAL_ROW} technical explorations in a row, evidence only the leads reports name and what the runner measures, off nothing; each keeps the wait, history and backlog",
    ),
  }
  if chosen is Some(c) {
    out["selected"] = @json.parse(c)
  }
  if !open.is_empty() {
    out["queued"] = Json::array(
      open[:open.length().min(5)].map(c => {
        Json::object({
          "number": Json::number(c.serial.to_double()),
          "question": Json::string(c.question),
          "value": Json::string(benefits[c.value.min(2)]),
          "cost": Json::string(costs[c.cost.min(2)]),
          "renewed": Json::boolean(c.renewed),
          "asked": Json::string(
            if c.architecture is Some(_) && c.value < 2 {
              "only with work on its problem"
            } else {
              "in its turn"
            },
          ),
        })
      }),
    )
    out["queued_count"] = ToJson::to_json(open.length())
    out["read"] = Json::string("\{@core.binary} runner questions \{id}")
  }
  show_unanswered(tx, id, out)
  Json::object(out)
}
