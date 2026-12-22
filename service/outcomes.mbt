///|
/// Where a direction, a problem a mandate's turns, leads or research name,
/// stands on the evidence kept (docs/adr/0059).
#derive(Eq)
priv enum Standing {
  Installed
  Verified
  Pending
  Declined
  Repeated
  Unknown
}

///|
/// Each standing, by the name the readout gives it.
let standings : Array[(Standing, String)] = [
  (Installed, "installed_and_verified"),
  (Verified, "verified_not_seen_installed"),
  (Pending, "pending"),
  (Declined, "declined"),
  (Repeated, "repeated"),
  (Unknown, "unknown"),
]

///|
/// A mandate's directions, by the terms of their names, each its standing
/// and the turn that set it; and the evidence that verified one: its turn,
/// reference and the terms of its fact.
priv struct Directions {
  by_name : Map[String, (Standing, Int32)]
  used : Array[(Int32, String, Array[String])]
}

///|
/// The key of the direction `name`: its terms, so that its case, order or
/// filler makes no second one.
fn direction_key(name : String) -> String {
  let key = terms(name).join(" ")
  if key == "" {
    name.to_lower()
  } else {
    key
  }
}

///|
/// Turn `turn` verified direction `name` resolved by `reference` and `fact`,
/// woken by an awaited installation the runner saw when `installed`.
/// Evidence an earlier turn verified anything by verifies nothing again,
/// however it is worded: the same reference, or the fact reworded.
fn Directions::verify(
  self : Directions,
  name : String,
  turn : Int32,
  reference : String,
  fact : String,
  installed~ : Bool,
) -> Unit {
  let key = direction_key(name)
  let words = terms(fact)
  let old = self.used
    .iter()
    .any(u => {
      u.0 < turn && ((reference != "" && u.1 == reference) || alike(u.2, words))
    })
  let now = self.by_name.get(key).map(d => d.0)
  if old {
    if !(now is Some(Installed | Verified)) {
      self.by_name[key] = (Repeated, turn)
    }
    return
  }
  self.used.push((turn, reference, words))
  if installed {
    self.by_name[key] = (Installed, turn)
  } else if now != Some(Installed) {
    self.by_name[key] = (Verified, turn)
  }
}

///|
/// What the applied report `json` of turn `turn` says of its directions.
fn Directions::report(
  self : Directions,
  json : Json,
  turn : Int32,
  installed~ : Bool,
) -> Unit {
  let reference = field(json, "reference")
  let own = clipped(json, "problem", 80)
  if own != "" {
    if field(json, "failed") == "" && json is { "resolved": true, .. } {
      self.verify(own, turn, reference, field(json, "fact"), installed~)
    } else {
      self.by_name[direction_key(own)] = (Pending, turn)
    }
  }
  if json is Object(obj) && obj.get(resolved_problems) is Some(Array(entries)) {
    for e in entries {
      self.verify(
        clipped(e, "problem", 80),
        turn,
        reference,
        field(e, "fact"),
        installed~,
      )
    }
  }
}

///|
/// Research of turn `turn` decided `decision` on `thread`: it verifies
/// nothing, and changes nothing verified.
fn Directions::research(
  self : Directions,
  thread : String,
  decision : String,
  turn : Int32,
) -> Unit {
  let key = direction_key(thread)
  if self.by_name.get(key) is Some((Installed | Verified, _)) {
    return
  }
  self.by_name[key] = (
    match decision {
      "rejected" => Declined
      "inconclusive" => Unknown
      _ => Pending
    },
    turn,
  )
}

///|
/// How many turns a share lists, the newest: its count is of all.
const TURNS_SHOWN : Int32 = 20

///|
/// `count` of `of` things, each a `per`, and more fields: with none to count
/// among, the count is unknown, never 0.
fn part(
  count : Int32,
  of : Int32,
  per : String,
  more~ : Map[String, Json] = Map([]),
) -> Json {
  let out : Map[String, Json] = {
    "count": if of == 0 {
      Json::null()
    } else {
      ToJson::to_json(count)
    },
    "of": ToJson::to_json(of),
    "per": Json::string(per),
  }
  for k, v in more {
    out[k] = v
  }
  Json::object(out)
}

///|
/// The newest `TURNS_SHOWN` of `items`.
fn[T] newest(items : Array[T]) -> ArrayView[T] {
  items[(items.length() - TURNS_SHOWN).max(0):]
}

///|
/// The part `turns` are of `of`, naming them.
fn share(turns : Array[Int32], of : Int32, per : String) -> Json {
  part(turns.length(), of, per, more={
    "turns": ToJson::to_json(newest(turns).to_owned()),
  })
}

///|
/// What woke a turn, in a word, from its reason `why`: no text of it.
fn woken_by(why : String) -> String {
  if why.has_prefix(await_came) {
    "installation"
  } else if why.has_prefix(linked_evidence_prefix) {
    "linked evidence"
  } else if why.has_prefix(owner_update_prefix) {
    "owner update"
  } else if why == correction_why {
    "correction"
  } else if is_exploration(why) {
    "exploration"
  } else {
    "work"
  }
}

///|
/// How long after it was due a handoff counts as delayed, ms: the interval
/// at which the runner checks what it follows.
const DELAYED_MS : Int64 = 60000L

///|
/// The longest a refused or unverified delivery waits for its next try, ms,
/// with a second to end in: a try due later is another wake's.
const RETRIED_MS : Int64 = 121000L

///|
/// The pairs of a mandate's timing series since its last steer: how many,
/// how many of equal work and quality on one reference, how many given as
/// measured work, the ranges before and after, and their verdict.
priv struct Series {
  pairs : Int32
  equal : Int32
  work : Int32
  before : (Double, Double)
  after : (Double, Double)
  verdict : String
}

///|
/// What the series lets one claim: its verdict only for five pairs or more,
/// each of equal quality on one reference and given as measured work.
fn Series::show(self : Series, resources : Array[Int32]) -> Json {
  let n = self.pairs
  let unknown = if n == 0 {
    Some("no before and after was reported since the last steer")
  } else if self.equal < n {
    Some(
      "\{n - self.equal} of \{n} pairs failed, or state no equal quality or not the same reference",
    )
  } else if self.work < n {
    Some("\{n - self.work} of \{n} pairs are not given as timing work")
  } else if n < 5 {
    Some("\{n} comparable pairs, of the 5 a claim needs")
  } else {
    None
  }
  let range = (r : (Double, Double)) => {
    if unknown is None {
      Json::array([Json::number(r.0), Json::number(r.1)])
    } else {
      Json::null()
    }
  }
  {
    "claim": Json::string(
      if unknown is None {
        self.verdict
      } else {
        "unknown"
      },
    ),
    "why_unknown": unknown.map_or(Json::null(), Json::string),
    "comparable": part(self.equal.min(self.work), n, "timing pairs"),
    "before_seconds": range(self.before),
    "after_seconds": range(self.after),
    "cpu_seconds": null,
    "memory_bytes": null,
    "model_tokens": null,
    "resources_stated_at": ToJson::to_json(newest(resources).to_owned()),
  }
}

///|
/// The turns of mandate `id` that went to its conversation, or were tried:
/// no review, whose reader is another. Read with the mandate's own index.
let handoffs : String =
  #|SELECT turn,outcome,COALESCE(wake,''),due,started,COALESCE(ended,started),revision,
  #| CASE WHEN outcome IN ('verified','progress','unchanged','waiting') THEN detail END,
  #| (SELECT json_group_array(json_extract(q.value,'$.question')) FROM json_each(a.context,'$.together.questions') q)
  #|FROM attempts a WHERE id=? AND phase<>'review' AND (origin IS NOT NULL OR outcome='deferred') ORDER BY turn

///|
/// What mandate `id`'s own evidence shows of its benefit and its cost, in
/// the order they are judged (docs/adr/0059): reliability, human time,
/// outcomes verified, comparable performance (`series`), then exploration;
/// issues are activity alone. Reads only this mandate's rows, quotes none of
/// their text and names each turn it rests on.
fn outcomes(tx : @db.Tx, id : String, series : Series) -> Json raise {
  let concluded : Map[Int32, Array[(String, String)]] = Map([])
  for
    r in tx.query(
      "SELECT turn,thread,decision FROM research WHERE id=? ORDER BY serial",
      [Text(id)],
    ) {
    concluded.get_or_init(r.int(0), () => []).push((r.text(1), r.text(2)))
  }
  let directions : Directions = { by_name: Map([]), used: [], }
  let (typed, answered, pending) = ([], [], [])
  let (missed, unknown, withdrawn) = ([], [], [])
  let (refused, undelivered, duplicate) = ([], [], [])
  let (delayed, moved_nothing, explored) = ([], [], [])
  let woken : Array[Json] = []
  let asked : Map[String, Unit] = Map([])
  let mut askings = 0
  let mut asked_again = 0
  let mut timed = 0
  let mut worst = 0L
  // The first due time of the tries now being repeated, and when the last
  // of them ended.
  let mut trying : (Int64, Int64)? = None
  // The wake a correction corrects the report of; and the last turn typed.
  let mut corrects = ""
  let mut last = ("", -1)
  for r in tx.query(handoffs, [Text(id)]) {
    let (turn, outcome, wake) = (r.int(0), r.text(1), r.text(2))
    let since = match trying {
      Some((due, ended)) if r.int64(3) - ended <= RETRIED_MS => due
      _ => r.int64(3)
    }
    if outcome is ("deferred" | "undelivered") {
      if outcome == "undelivered" {
        undelivered.push(turn)
      }
      trying = Some((since, r.int64(5)))
      continue
    }
    trying = None
    typed.push(turn)
    let exploring = is_exploration(wake)
    if exploring {
      explored.push(turn)
    } else {
      // A question waits for a free block by design: no handoff is late.
      timed = timed + 1
      let late = r.int64(4) - since
      worst = worst.max(late)
      if late > DELAYED_MS {
        delayed.push(turn)
      }
    }
    if last == (wake, r.int(6)) {
      duplicate.push(turn)
    }
    last = (wake, r.int(6))
    if wake != correction_why {
      corrects = wake
    }
    let questions = []
    if lead_of(wake) is Some(q) {
      questions.push(q)
    }
    if chosen_of(wake) is Some(q) {
      questions.push(q)
    }
    if @json.parse(r.text(8)) is Array(together) {
      for q in together {
        if q is String(q) && !questions.contains(q) {
          questions.push(q)
        }
      }
    }
    for q in questions {
      let key = direction_key(q)
      askings = askings + 1
      if asked.contains(key) {
        asked_again = asked_again + 1
      }
      asked[key] = ()
    }
    match outcome {
      "resolved" => {
        missed.push(turn)
        woken.push({
          "turn": ToJson::to_json(turn),
          "woken_by": Json::string(woken_by(wake)),
        })
      }
      "uncertain" => unknown.push(turn)
      "superseded" => withdrawn.push(turn)
      "rejected" => {
        answered.push(turn)
        refused.push(turn)
      }
      "verified" | "progress" | "unchanged" | "waiting" => {
        answered.push(turn)
        if outcome == "unchanged" {
          moved_nothing.push(turn)
        }
        if !r.is_null(7) {
          directions.report(
            @json.parse(r.text(7)),
            turn,
            installed=came_of(corrects) is Some(_),
          )
        }
        for c in concluded.get(turn).unwrap_or([]) {
          directions.research(c.0, c.1, turn)
        }
      }
      _ => pending.push(turn)
    }
  }
  // A lead's problem no report named: waiting its turn, or told with
  // nothing on record of what became of it.
  for
    r in tx.query(
      "SELECT problem,state,COALESCE(turn,0) FROM backlog WHERE id=? AND source='agent' AND problem IS NOT NULL ORDER BY state='open',serial",
      [Text(id)],
    ) {
    let key = direction_key(r.text(0))
    if !directions.by_name.contains(key) {
      directions.by_name[key] = (
        if r.text(1) == "open" {
          Pending
        } else {
          Unknown
        },
        r.int(2),
      )
    }
  }
  let (corrected, attesting) = withdrawn_checks(
    tx.query(
      "SELECT \{check_columns} FROM history WHERE id=? AND brief IS NOT NULL ORDER BY seq",
      [Text(id)],
    ),
  )
  let n = typed.length()
  let to_all = "handoffs to its conversation"
  let extra = [..missed, ..corrected.filter(t => !missed.contains(t))]
  extra.sort()
  let verified : Map[String, Json] = Map([])
  for s in standings {
    let turns = directions.by_name
      .values()
      .filter(d => d.0 == s.0)
      .map(d => d.1)
      .collect()
    turns.sort()
    verified[s.1] = share(
      turns,
      directions.by_name.length(),
      "directions named",
    )
  }
  if latest(tx, id, now(tx)) is Some(b) {
    verified["criteria_attested"] = part(
      b.evidence.length(),
      b.criteria.length(),
      "criteria now",
    )
  }
  let told = tx.query(
      "SELECT COUNT(*),COALESCE(SUM(found),0),COALESCE(SUM(state='answered' OR (state='tried' AND EXISTS(SELECT 1 FROM attempts a WHERE a.turn=b.turn AND a.outcome IN ('verified','progress','unchanged','waiting')))),0) FROM backlog b WHERE id=? AND state<>'open'",
      [Text(id)],
    )[0]
  let wrote = (kind : String) => {
    tx.query(
      "SELECT COUNT(*) FROM actions WHERE id=? AND kind=? AND status='done'",
      [Text(id), Text(kind)],
    )[0].int(0)
  }
  {
    "reliability": {
      "missed": part(missed.length(), n, to_all, more={
        "turns": Json::array(newest(woken).to_owned()),
      }),
      "wrong": share(corrected, attesting.length(), "turns attesting a check"),
      "duplicate": share(duplicate, n, to_all),
      "delayed": part(delayed.length(), timed, "handoffs not exploring", more={
        "turns": ToJson::to_json(newest(delayed).to_owned()),
        "worst_ms": if timed == 0 {
          Json::null()
        } else {
          Json::number(worst.to_double())
        },
      }),
      "undelivered": share(
        undelivered,
        n + undelivered.length(),
        "deliveries tried",
      ),
      "report_refused": share(refused, answered.length(), "reports answered"),
      "answered": share(answered, n, to_all),
      "pending": share(pending, n, to_all),
      "withdrawn": share(withdrawn, n, to_all),
      "unknown": share(unknown, n, to_all),
    },
    "human_time": {
      "extra_actions": share(extra, n, to_all),
      "repeat_questions": part(asked_again, askings, "questions asked"),
      "interruptions": ToJson::to_json(n),
      "moved_nothing": share(
        moved_nothing,
        answered.length(),
        "reports answered",
      ),
      "asked_by_the_owner": null,
    },
    "verified": Json::object(verified),
    "performance": series.show(
      tx
      .query(
        "SELECT seq FROM history WHERE id=? AND brief IS NOT NULL AND COALESCE(json_extract(request,'$.resources'),'')<>'' ORDER BY seq",
        [Text(id)],
      )
      .map(r => r.int(0)),
    ),
    "exploration": {
      "turns": share(explored, n, to_all),
      "questions_answered": part(
        told.int(2),
        told.int(0),
        "questions told, kept",
      ),
      "questions_that_found": part(
        told.int(1),
        told.int(0),
        "questions told, kept",
      ),
    },
    "activity": {
      "issues_opened": ToJson::to_json(wrote("open")),
      "comments": ToJson::to_json(wrote("comment")),
    },
  }
}
