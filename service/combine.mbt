///|
/// Questions of one mandate's backlog about one problem, told in one turn
/// (docs/adr/0057).
priv struct Together {
  /// The problem they are about, by its stable name.
  problem : String
  /// Each question, best first, with what it rested on before.
  questions : Array[Candidate]
  /// Whether the turn that carries them works on something else, and they
  /// only go along (docs/adr/0085).
  aside : Bool
}

///|
/// The report field naming the questions told together that this work
/// settled, each by its number with evidence of its own (docs/adr/0057).
let answered_field : String = "answered"

///|
/// The rows of the backlog `b` told and not answered: carried with others,
/// or beside a turn's own work, and named by no report since; or a lead
/// asked alone whose turn ended with no report applied.
let unanswered_row : String = "(b.state='shown' OR (b.state='tried' AND b.source='agent' AND b.research IS NULL AND EXISTS(SELECT 1 FROM attempts a WHERE a.turn=b.turn AND a.outcome IN ('uncertain','resolved','superseded'))))"

///|
/// Whether `c` may share a turn: a lead a report named, on a problem it
/// names. One that asks for research goes alone, under its own controls
/// (docs/adr/0029); one that names no problem is related to none.
fn Candidate::shares(self : Candidate) -> Bool {
  self.source == "agent" && self.problem != "" && self.research is None
}

///|
/// Those of `open`, best first, that go with `c` when it is asked.
fn beside(open : Array[Candidate], c : Candidate) -> Array[Candidate] {
  open.filter(o => {
    c.shares() && o.shares() && o.problem == c.problem && o.serial != c.serial
  })
}

///|
/// Whether `text` names `problem`, two words or more, in its own words side
/// by side: one common word would tie unrelated work.
fn names_problem(text : String, problem : String) -> Bool {
  terms(problem).length() >= 2 &&
  names_word(text.to_lower(), problem.to_lower())
}

///|
/// The open questions this turn carries together, read as it is prepared:
/// with a lead that is due, the others about its problem; with any other
/// turn of an exploring mandate, those about the problem its step works on
/// (`works_on`), best problem first, else one that goes along (`aside`).
/// None for a lead alone; for another exploration, a correction or a review's experiment (`pending`), whose
/// answer is spoken for; nor for an urgent mandate's work.
fn Turn::together(self : Turn, tx : @db.Tx, pending~ : Bool) -> Together? raise {
  let b = self.plan.brief
  let why = self.plan.due_reason
  guard self.plan.explore else { return None }
  let lead = lead_of(why)
  if lead is None && (is_exploration(why) || pending || b.priority == "urgent") {
    return None
  }
  let last = last_report(tx, b.id).0
  let open = open_questions(tx, b.id)
  let related = open
    .iter()
    .find_first(c => {
      match lead {
        Some(q) => c.question == q
        None => c.shares() && works_on(b.next, last, c.problem)
      }
    })
  let along = if related is None && lead is None {
    self.aside(tx, open)
  } else {
    None
  }
  let picked = if related is None { along } else { related }
  guard picked is Some(c) else { return None }
  let questions = [c, ..beside(open, c)]
  if lead is Some(_) && questions.length() < 2 {
    return None
  }
  Some({ problem: c.problem, questions, aside: along is Some(_), })
}

///|
/// Whether step `next` works on `problem`: it names it, or it
/// is the ready step of the `last` report, which worked on it and left it
/// unresolved. A step that waits for another check is not about the problem
/// its report happened to name.
fn works_on(next : String, last : Json?, problem : String) -> Bool {
  names_problem(next, problem) ||
  (
    last is Some(r) &&
    field(r, "problem") == problem &&
    field(r, "status") == "ready" &&
    field(r, "next") == next &&
    !(r is { "resolved": true, .. })
  )
}

///|
/// How a report says which of a turn's questions it settled.
let answering : String =
  #|This turn carries these questions together, once. Give answered beside fact, next and status, a list: [{"number":the question's number,"fact":"the evidence that settles it"}], one entry for each question this work settled, each on evidence of its own; a question shown not to matter is settled too. Leave out the others: each stays kept with its evidence, is listed as unanswered in status and in later turns' details, may be answered by any later report, and is asked again only on new evidence. The answer to one never settles another.

///|
/// `t` as the turn's details show it: each question's number and all the
/// evidence it rests on.
fn Together::show(self : Together, tx : @db.Tx) -> Json raise {
  {
    "problem": Json::string(self.problem),
    "questions": Json::array(
      kept_questions(tx, self.questions.map(c => c.serial)),
    ),
    "report": Json::string(answering),
  }
}

///|
/// The backlog's rows `serials`, in that order, each with its number, why
/// it matters and what it rests on, the earlier evidence it took in too.
fn kept_questions(tx : @db.Tx, serials : Array[Int64]) -> Array[Json] raise {
  serials.map(s => {
    let r = tx.query(
        "SELECT question,why,COALESCE(problem,''),evidence,earlier,architecture FROM backlog WHERE serial=?",
        [Int64(s)],
      )[0]
    let out : Map[String, Json] = {
      "number": Json::number(s.to_double()),
      "question": Json::string(r.text(0)),
      "why": Json::string(r.text(1)),
      "problem": Json::string(r.text(2)),
      "evidence": Json::string(r.text(3)),
    }
    if opt_text(r, 5) is Some(verify) {
      out["verify"] = Json::string(verify)
    }
    if r.text(4) != "" {
      out["earlier_evidence"] = ToJson::to_json(
        r.text(4).split("\n").map(e => e.to_owned()).collect(),
      )
    }
    Json::object(out)
  })
}

///|
/// Give `out` mandate `id`'s questions told and not answered, when it has
/// any: the last told first, at most as many as it keeps open.
fn show_unanswered(
  tx : @db.Tx,
  id : String,
  out : Map[String, Json],
) -> Unit raise {
  let left = kept_questions(
    tx,
    tx
    .query(
      "SELECT serial FROM backlog b WHERE id=? AND \{unanswered_row} ORDER BY turn DESC,serial LIMIT \{OPEN_KEPT}",
      [Text(id)],
    )
    .map(r => r.int64(0)),
  )
  if !left.is_empty() {
    out["unanswered"] = Json::array(left)
  }
}

///|
/// Keep that the questions turn `number` of mandate `id` carried together
/// were typed (or maybe typed) to its conversation: each is told, and none
/// is answered yet. Read from the turn's own details, so a runner that ends
/// before it can say so loses nothing. A lead's wake among them is spent:
/// the turn given up asks none of them again.
fn told_together(tx : @db.Tx, id : String, number : Int32) -> Unit raise {
  for
    r in tx.query(
      "SELECT json_extract(q.value,'$.number') FROM attempts a,json_each(a.context,'$.together.questions') q WHERE a.turn=? AND a.id=?",
      [Int(number), Text(id)],
    ) {
    let serial = r.int64(0)
    tx.execute(
      "UPDATE backlog SET state='shown',told=?,turn=? WHERE serial=? AND id=? AND state='open'",
      [Int64(@jobs.clock(tx)), Int(number), Int64(serial), Text(id)],
    )
    reset_to_wait(tx, id, Lead(serial))
  }
}

///|
/// The questions of mandate `id` report `json` says it settled, number to
/// fact: none without the list. Err says why it could settle something
/// falsely: a list that is empty or not one, an entry with no number of
/// this mandate's backlog or no evidence, a number twice, or one fact for
/// two.
fn answers(
  tx : @db.Tx,
  id : String,
  json : Json,
) -> Result[Map[Int64, String], String] raise {
  guard json is Object(obj) && obj.get(answered_field) is Some(given) else {
    return Ok(Map([]))
  }
  let refuse = (why : String) => {
    Err(
      "answered is a list of {\"number\",\"fact\"}, one for each question this work settled, by the number the turn's details give, each with evidence of its own: \{why}",
    )
  }
  guard given is Array(entries) && !entries.is_empty() else {
    return refuse("it is not a nonempty list")
  }
  let out : Map[Int64, String] = Map([])
  for e in entries {
    let fact = field(e, "fact")
    guard e is { "number": Number(n, ..), .. } && fact != "" else {
      return refuse("an entry has no number or no fact")
    }
    let number = n.to_int64()
    if out.contains(number) {
      return refuse("question \{number} is listed twice")
    }
    if out.values().any(f => f == fact) {
      return refuse("two questions share one fact")
    }
    if number.to_double() != n ||
      tx
      .query("SELECT 1 FROM backlog WHERE id=? AND serial=?", [
        Text(id),
        Int64(number),
      ])
      .is_empty() {
      return refuse("this mandate has no question \{n}")
    }
    out[number] = fact
  }
  Ok(out)
}

///|
/// Settle questions `numbers`: each is told no more on the evidence it
/// rests on.
fn settle_answered(tx : @db.Tx, numbers : Map[Int64, String]) -> Unit raise {
  for number, fact in numbers {
    tx.execute("UPDATE backlog SET state='answered',fate=? WHERE serial=?", [
      Text(fact),
      Int64(number),
    ])
  }
}

///|
/// What a message says after a question of what `moved` on since it was
/// given, if anything (docs/adr/0085).
fn moved_said(zh : Bool, moved : String) -> String {
  if moved == "" {
    ""
  } else if zh {
    "（之后已有变化：\{moved}；已被回答就按编号了结）"
  } else {
    " (since then \{moved}: settle it by its number if that answers it)"
  }
}

///|
/// How many of a turn's questions its message names; the rest are in its
/// details.
const QUESTIONS_SAID : Int32 = 3

///|
/// The questions `t` as the message names them, with the evidence of each
/// when `evidence`, and how many more the details hold.
fn Together::said(self : Together, zh : Bool, evidence~ : Bool) -> String {
  let n = self.questions.length()
  let listed = self.questions
    .iter()
    .take(QUESTIONS_SAID)
    .map(c => {
      let shows = if evidence && c.evidence != "" {
        let e = clause(line(c.evidence, 120))
        if zh {
          "（依据：\{e}）"
        } else {
          " (\{e})"
        }
      } else {
        ""
      }
      let question = line(c.question, 160).trim_end(chars=".?。？")
      let moved = moved_said(zh, c.moved)
      if zh {
        "问题 \{c.serial}：\{question}\{shows}\{moved}"
      } else {
        "question \{c.serial}, \{question}\{shows}\{moved}"
      }
    })
    .collect()
    .join(if zh { "；" } else { "; " })
  let more = n - QUESTIONS_SAID
  if more <= 0 {
    listed
  } else if zh {
    listed + "；另有 \{more} 个见细节"
  } else {
    listed + "; and \{more} more in the details"
  }
}

///|
/// What a turn of its own says of the questions it carries: what they have
/// in common, what each rests on, why now and what becomes of the rest.
fn Together::asked_alone(self : Together, zh : Bool) -> String {
  let n = self.questions.length()
  let p = quote(zh, self.problem)
  if zh {
    "眼下没有别的现成工作，你提到的 \{n} 条线索都指向同一个问题，合在这一次问：\{p}是怎么来的，怎样才算查清？\{self.said(zh, evidence=true)}。一起查；这次没查清的会带着依据留下，没有新证据不再来问。"
  } else {
    "Nothing else is ready, and \{n} leads you named come to one problem, so they come once, together: what explains \{p}, and what would settle it? \{self.said(zh, evidence=true)}. Look into them as one; any you cannot settle now stays kept with its evidence and is not asked again without something new."
  }
}

///|
/// What a turn with work of its own says of the questions it carries.
fn Together::on_the_way(self : Together, zh : Bool) -> String {
  let p = quote(zh, self.problem)
  if self.aside {
    return if zh {
      "另外，你留下的问题也到时候了，顺带看一眼：\{self.said(zh, evidence=false)}。能答就按编号在回报里了结；这次没答上的会留下，不单独来问。"
    } else {
      "Beside this, what you left to ask is due: \{self.said(zh, evidence=false)}. If you can settle it, answer it by its number in your report; left open it stays kept, with no message of its own."
    }
  }
  if zh {
    "这一步正涉及\{p}，你留下的相关问题顺带一起看：\{self.said(zh, evidence=false)}。依据见细节；这次没查清的会留下，不单独来问。"
  } else {
    "This step works on \{p}, so what you left open about it comes along: \{self.said(zh, evidence=false)}. The details hold the evidence; what this work does not settle stays kept, with no message of its own."
  }
}
