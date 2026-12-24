///|
/// How long back the harm done to a mandate is counted, how long a harm told
/// is not asked about again unless it doubles, and how seldom a conversation
/// is asked what got in its way (docs/adr/0088).
const HARM_MS : Int64 = 1209600000L

///|
/// How long after work the next step waits for was seen to stop it is told
/// late.
const LATE_MS : Int64 = 600000L

///|
/// How many answered messages make a criterion with no reading a harm, no
/// longer a start, and a conversation one that can say what got in its way.
const SETTLED_IN : Int32 = 20

///|
/// How many messages that moved nothing make a harm: fewer are the price of
/// following anything.
const IDLE_AT : Int32 = 5

///|
/// How often a waiting mandate that improves Moon Tractor is looked at anew
/// for harm to the others.
const HARM_LOOK_MS : Int64 = 3600000L

///|
/// How many numbers a harm names: the newest.
const HARM_NAMED : Int32 = 5

///|
/// The kinds of harm, the greatest first (docs/adr/0088), each with what is
/// counted, of what, in English and Chinese.
let harm_kinds : Array[(String, String, String)] = [
  (
    "worse", "of its criteria got worse or were met and are not now", "条标准变差，或曾经达到而现在没有",
  ),
  (
    "unmeasured", "of its criteria have no reading of late", "条标准近来没有观测",
  ),
  (
    "stopped_late", "stops of work its next step waited for were told late or not at all",
    "次它在等的工作停了，却很晚才告诉它或没告诉",
  ),
  (
    "lost", "of the questions its reports gave were lost", "个它提出的问题丢了",
  ),
  (
    "starved", "of its open questions waited over 6 hours past their time", "个排队的问题过了时间 6 小时还没问",
  ),
  (
    "hindered", "times its conversation said Moon Tractor got in its way", "次它的对话说 Moon Tractor 妨碍了它",
  ),
  (
    "idle", "of its messages moved nothing", "条发给它的消息没有带来任何进展",
  ),
]

///|
/// Harm done to mandate `id`: its kind, how many, of how many, and the
/// numbers of what is counted (checks, questions or turns) or the ways it was
/// hindered. Counts and ids alone: no word of the mandate's is in it.
priv struct Harm {
  id : String
  kind : String
  count : Int32
  of : Int32
  numbers : Array[Int64]
  ways : Array[String]
}

///|
fn Harm::show(self : Harm) -> Json {
  let out : Map[String, Json] = {
    "mandate": Json::string(self.id),
    "harm": Json::string(self.kind),
    "count": ToJson::to_json(self.count),
    "of": ToJson::to_json(self.of),
  }
  if !self.numbers.is_empty() {
    out["numbers"] = int64_array(self.numbers)
  }
  if !self.ways.is_empty() {
    out["ways"] = ToJson::to_json(self.ways)
  }
  Json::object(out)
}

///|
/// The harm done to each enrolled mandate not ended, the greatest first: by
/// its kind, then how many, then the mandate's name. From the store alone,
/// with no model.
fn harms(tx : @db.Tx) -> Array[Harm] raise {
  let out = []
  for r in tx.query("SELECT id FROM enrollment ORDER BY id", []) {
    if latest(tx, r.text(0), now(tx)) is Some(b) && !b.ended() {
      out.append(harms_of(tx, b))
    }
  }
  let rank = (h : Harm) => harm_kinds.search_by(k => k.0 == h.kind).unwrap()
  // A stable order: one kind's equals stay by name.
  out.sort_by_key(h => (rank(h), -h.count, h.id))
  out
}

///|
/// The harm done to mandate `b` over the last `HARM_MS`.
fn harms_of(tx : @db.Tx, b : @core.Brief) -> Array[Harm] raise {
  let id = b.id
  let at = @jobs.clock(tx)
  let since = at - HARM_MS
  let out = []
  let harm = (
    kind : String,
    numbers : Array[Int64],
    of : Int32,
    ways : Array[String],
  ) => {
    if !numbers.is_empty() {
      out.push({
        id,
        kind,
        count: numbers.length(),
        of,
        // A stop has no number of its own to name.
        numbers: if kind == "stopped_late" {
          []
        } else {
          numbers[(numbers.length() - HARM_NAMED).max(0):].to_owned()
        },
        ways,
      })
    }
  }
  let turned = tx
    .query("SELECT DISTINCT criterion FROM turnings WHERE id=?", [Text(id)])
    .map(r => r.text(0))
  let answered = tx.query(
    "SELECT turn,outcome='unchanged',json_extract(detail,'$.hindered') FROM attempts WHERE id=? AND phase<>'review' AND outcome IN ('verified','progress','unchanged','waiting') AND started>=? ORDER BY turn",
    [Text(id), Int64(since)],
  )
  let (worse, unmeasured) = ([], [])
  for i, criterion in b.criteria {
    let n = (i + 1).to_int64()
    if turned.contains(criterion) {
      worse.push(n)
    } else if answered.length() >= SETTLED_IN && unread(tx, id, criterion) {
      unmeasured.push(n)
    }
  }
  harm("worse", worse, b.criteria.length(), [])
  harm("unmeasured", unmeasured, b.criteria.length(), [])
  let stops = tx.query(
    "SELECT serial,COALESCE(told,?1)-at>?2 FROM stops WHERE id=?3 AND at>=?4 ORDER BY serial",
    [Int64(at), Int64(LATE_MS), Text(id), Int64(since)],
  )
  harm(
    "stopped_late",
    stops.filter(r => r.int(1) == 1).map(r => r.int64(0)),
    stops.length(),
    [],
  )
  // One given again since, and kept, is not lost.
  let given = tx.query(
    "SELECT serial,state='refused' AND NOT EXISTS(SELECT 1 FROM backlog k WHERE k.id=b.id AND k.state<>'refused' AND substr(k.question,1,60)=substr(b.question,1,60)) FROM backlog b WHERE id=? AND source='agent' AND seen>=? ORDER BY serial",
    [Text(id), Int64(since)],
  )
  harm(
    "lost",
    given.filter(r => r.int(1) == 1).map(r => r.int64(0)),
    given.length(),
    [],
  )
  let open = open_questions(tx, id)
  if tx
    .query("SELECT quiet,last_turn FROM enrollment WHERE id=?", [Text(id)])
    .get(0)
    is Some(e) {
    let pace = pace_of(tx, id, e.int(0), e.int(1))
    let starved = open.filter(c => {
      // An ordinary architecture lead goes only with work on its problem.
      (c.architecture is None || c.value >= 2) &&
      pace.due(c) + PATIENCE_MS <= at
    })
    harm("starved", starved.map(c => c.serial), open.length(), [])
  }
  let (hindered, ways) = ([], [])
  for r in answered {
    guard !r.is_null(2) && parse_json(r.text(2)) is Array([_, ..] as said) else {
      continue
    }
    hindered.push(r.int64(0))
    for w in said {
      let way = field(w, "way")
      if !ways.contains(way) {
        ways.push(way)
      }
    }
  }
  harm("hindered", hindered, answered.length(), ways)
  let idle = answered.filter(r => r.int(1) == 1).map(r => r.int64(0))
  if idle.length() >= IDLE_AT {
    harm("idle", idle, answered.length(), [])
  }
  out
}

///|
/// Whether mandate `id`'s `criterion` has no observation that is still told
/// as so now (docs/adr/0087): none at all, or an old one.
fn unread(tx : @db.Tx, id : String, criterion : String) -> Bool raise {
  let last = tx.query(
      "SELECT MAX(at) FROM observations WHERE id=? AND criterion=?",
      [Text(id), Text(criterion)],
    )[0]
  guard opt_int64(last, 0) is Some(at) else { return true }
  let since = tx.query(
      "SELECT (SELECT COUNT(*) FROM observations WHERE id=?1 AND at>?2),(SELECT COUNT(*) FROM history WHERE id=?1 AND brief IS NOT NULL AND at>?2)",
      [Text(id), Int64(at)],
    )[0]
  @core.old(since.int(0), since.int(1))
}

///|
/// Whether mandate `id` improves Moon Tractor itself: its own project is
/// Moon Tractor's checkout.
fn improves_itself(tx : @db.Tx, id : String) -> Bool raise {
  home_checkouts(tx, id).contains(@core.binary)
}

///|
/// The prefix of the keys harm questions are kept under in the backlog.
let harm_key : String = "runner:harm:"

///|
/// The greatest harm to another mandate than `b`, which improves Moon
/// Tractor, that it was not told of in the last `HARM_MS`, or that doubled
/// since, as its next question (docs/adr/0088). None for any other mandate.
fn harm_question(tx : @db.Tx, b : @core.Brief) -> Candidate? raise {
  guard improves_itself(tx, b.id) else { return None }
  for h in harms(tx) {
    let key = "\{harm_key}\{h.id}:\{h.kind}"
    if h.id == b.id ||
      tx
      .query(
        "SELECT evidence FROM backlog WHERE id=? AND problem=? AND told>=?",
        [Text(b.id), Text(key), Int64(@jobs.clock(tx) - HARM_MS)],
      )
      .any(r => {
        let told = @string.parse_int64(r.text(0)) catch { _ => 0L }
        magnitude(told) >= magnitude(h.count.to_int64())
      }) {
      continue
    }
    let (_, en, zh) = harm_kinds.iter().find_first(k => k.0 == h.kind).unwrap()
    let named = [..h.numbers.map(n => n.to_string()), ..h.ways].join(", ")
    let (en_named, zh_named) = if named == "" {
      ("", "")
    } else {
      (" (\{named})", "（\{named}）")
    }
    let read = "`\{@core.binary} runner harms`"
    let c = grounded(
      key,
      h.count.to_string(),
      "Mandate \{h.id}, over the last 14 days: \{h.count} of \{h.of} \{en}\{en_named}. What in Moon Tractor causes it, and which change would end it? This goes before any cost of Moon Tractor's own. Work from counts and numbers: its words stay with it. \{read} lists every mandate's.",
      "任务 \{h.id} 最近 14 天里，\{h.of} 中有 \{h.count} \{zh}\{zh_named}。Moon Tractor 里是什么造成的，改哪里能根治？这排在 Moon Tractor 自身的任何开销之前。只用数字和编号去查，它的内容不带过来。\{read} 列出每个任务的情况。",
      2,
      1,
    )
    return Some({ ..c, product: true, })
  }
  None
}

///|
/// Look anew, once in `HARM_LOOK_MS`, for harm to the others for each waiting
/// mandate that improves Moon Tractor: nothing of its own shows it.
fn look_for_harm(tx : @db.Tx) -> Unit raise {
  let at = @jobs.clock(tx)
  for
    r in tx.query(
      "SELECT id FROM enrollment WHERE explore>=2 AND due IS NULL AND looked<=?",
      [Int64(at - HARM_LOOK_MS)],
    ) {
    let id = r.text(0)
    if improves_itself(tx, id) {
      tx.execute("UPDATE enrollment SET looked=? WHERE id=?", [
        Int64(at),
        Text(id),
      ])
      offer(tx, id)
    }
  }
}

///|
/// `runner harms`: what Moon Tractor works on next, in order: the harm done
/// to each mandate, then what the runner's own calls cost; and how many of
/// the issues filed on it named a harm.
fn harms_read(tx : @db.Tx) -> @core.Answer raise {
  let next = harms(tx).map(h => h.show())
  for
    r in tx.query(
      "SELECT id,kind,key,opened IS NOT NULL,episodes FROM signals WHERE episodes>0 ORDER BY opened IS NULL,episodes DESC,id,kind,key",
      [],
    ) {
    next.push({
      "mandate": Json::string(r.text(0)),
      "cost": Json::string(r.text(1)),
      "operation": Json::string(
        if r.text(1) == repeated {
          // Kept whole, its arguments among its words: the program and its verb.
          r.text(2).split(" ").take(2).to_array().join(" ")
        } else {
          operation_of(r.text(1), r.text(2)).unwrap_or("")
        },
      ),
      "open": Json::boolean(r.int(3) == 1),
      "episodes": ToJson::to_json(r.int(4)),
    })
  }
  let filed = tx.query(
      "SELECT COUNT(*),COALESCE(SUM(lessens<>'none'),0),COALESCE(SUM(lessens='none'),0) FROM actions WHERE kind='open' AND status='done' AND checkout=?",
      [Text(@core.binary)],
    )[0]
  handoff({
    "next": Json::array(next),
    "days": Json::number((HARM_MS / 86400000L).to_double()),
    "filed": {
      "issues": ToJson::to_json(filed.int(0)),
      "lessen_a_harm": ToJson::to_json(filed.int(1)),
      "lessen_none": ToJson::to_json(filed.int(2)),
    },
  })
}

///|
/// The field of an open on Moon Tractor's own checkout that names the harm it
/// lessens.
let lessens_field : String = "tracker_lessens"

///|
/// What a turn of a mandate that improves Moon Tractor is told of the harm to
/// the others, and how an issue says which it lessens.
fn harms_told(tx : @db.Tx) -> Json raise {
  {
    "list": Json::array(harms(tx).map(h => h.show())),
    "report": Json::string(
      "The harm done to the mandates Moon Tractor follows, the greatest first: counts and numbers alone, and never ask for or repeat another mandate's words. Work on it before any cost of Moon Tractor's own. An issue you open on \{@core.binary} through the report gives \{lessens_field}: \"MANDATE HARM\", as listed here, for the harm it lessens, or \"none\"; one that lessens none waits behind those still open that do.",
    ),
  }
}

///|
/// Which harm open `json` on `checkout` of mandate `id` says it lessens: None
/// where nobody asks, "none", or a mandate and a kind of harm. Err when it
/// must say and does not.
fn lessened(
  tx : @db.Tx,
  id : String,
  checkout : String,
  json : Json,
) -> Result[String?, String] raise {
  guard field(json, "tracker") == "open" &&
    checkout == @core.binary &&
    improves_itself(tx, id) else {
    return Ok(None)
  }
  let said = field(json, lessens_field)
  if said == "none" {
    return Ok(Some(said))
  }
  if said.split_once(" ") is Some((mandate, kind)) &&
    harm_kinds.any(k => kind == k.0) &&
    latest(tx, mandate.to_owned(), now(tx)) is Some(_) {
    return Ok(Some(said))
  }
  let kinds = harm_kinds.map(k => k.0).join(", ")
  Err(
    "\{lessens_field} says whose harm the issue lessens: \"MANDATE HARM\", HARM one of \{kinds}, or \"none\"",
  )
}

///|
/// The issues of `checkout` that say they lessen a harm and that its list
/// `rows`, read now, shows not closed: one that lessens none waits for them.
fn harm_issues(
  tx : @db.Tx,
  checkout : String,
  rows : Array[Json],
) -> Array[Int32] raise {
  tx
  .query(
    "SELECT DISTINCT issue FROM actions WHERE kind='open' AND status='done' AND checkout=? AND lessens<>'none' ORDER BY issue",
    [Text(checkout)],
  )
  .map(r => r.int(0))
  .filter(n => {
    rows.iter().any(r => number(r) == n && label(r, "status") != "closed")
  })
}

///|
/// The report field that says what of Moon Tractor got in the way.
let hindered_field : String = "hindered"

///|
/// The ways Moon Tractor may get in the way: all of an answer that leaves its
/// mandate.
let hindrances : Array[String] = [
  "late", "lost", "repeated", "stale", "needless", "unclear", "refused", "other",
]

///|
/// What a report's `hindered`, `given`, says: each entry its way, one of
/// `hindrances`, and its own words, kept with the mandate as evidence.
fn hindered(given : Json) -> Json {
  guard given is Array(entries) else { return Json::array([]) }
  Json::array(
    entries
    .iter()
    .filter(e => e is Object(_))
    .take(hindrances.length())
    .map(e => {
      let way = field(e, "way")
      Json::object({
        "way": Json::string(
          if hindrances.contains(way) {
            way
          } else {
            "other"
          },
        ),
        "what": Json::string(clipped(e, "what", 300)),
      })
    })
    .collect(),
  )
}

///|
/// Ask this turn's conversation, on routine news and once in `HARM_MS`, what
/// of Moon Tractor got in its way: one plain question, answered in the
/// report's own field (docs/adr/0088). Answers what the message says.
fn Turn::ask_hindered(
  self : Turn,
  tx : @db.Tx,
  details : Map[String, Json],
) -> String? raise {
  let b = self.plan.brief
  guard b.priority != "urgent" &&
    !details.contains("pending") &&
    self.routine(tx) &&
    !improves_itself(tx, b.id) else {
    return None
  }
  let past = tx.query(
      "SELECT COUNT(*),COALESCE(SUM(started>=? AND json_extract(context,'$.\{hindered_field}') IS NOT NULL),0) FROM attempts WHERE id=? AND context IS NOT NULL AND outcome IN ('verified','progress','unchanged','waiting','rejected','delivered','answered','uncertain','resolved')",
      [Int64(@jobs.clock(tx) - HARM_MS), Text(b.id)],
    )[0]
  guard past.int(0) >= SETTLED_IN && past.int(1) == 0 else { return None }
  let ways = hindrances.join(", ")
  details[hindered_field] = Json::string(
    "Give \{hindered_field} in this report, a list of {\"way\":\"…\",\"what\":\"…\"}, [] when nothing did: way one of \{ways}; what, in your words, stays with this mandate. It is kept as evidence and changes nothing by itself.",
  )
  Some(
    if chinese(b.words + b.outcome + b.next) {
      "另外问一句，很少问：最近 Moon Tractor 有什么妨碍了你们的工作？照实写进回报的 \{hindered_field}，写法见细节；没有就留空列表。"
    } else {
      "One question, seldom asked: what of Moon Tractor got in the way of your work lately? Say it in the report's \{hindered_field}, as the details show; an empty list when nothing did."
    },
  )
}

///|
/// Keep that an issue mandate `id`'s next step waits for was seen to stop.
fn stopped_now(tx : @db.Tx, id : String) -> Unit raise {
  let at = @jobs.clock(tx)
  tx.execute("DELETE FROM stops WHERE id=? AND at<?", [
    Text(id),
    Int64(at - HARM_MS),
  ])
  tx.execute(
    "INSERT INTO stops(id,at) SELECT id,? FROM enrollment WHERE id=?",
    [Int64(at), Text(id)],
  )
}

///|
/// Turn `number`, due for `why`, was typed: what had stopped as it began is
/// told, but by a question, which says nothing else.
fn told_stops(
  tx : @db.Tx,
  id : String,
  why : String,
  number : Int32,
) -> Unit raise {
  guard !speculative(why) else { return }
  tx.execute(
    "UPDATE stops SET told=? WHERE id=? AND told IS NULL AND at<=(SELECT started FROM attempts WHERE turn=?)",
    [Int64(@jobs.clock(tx)), Text(id), Int(number)],
  )
}
