///|
/// A local limit of an enrolled mandate or a grant: a count or a time, or
/// none, the owner's explicit choice, never a large number (docs/adr/0008).
priv enum Limit {
  Finite(Int32)
  Unlimited
}

///|
impl ToJson for Limit with fn to_json(self) {
  match self {
    Finite(n) => ToJson::to_json(n)
    Unlimited => Json::string("unlimited")
  }
}

///|
/// The limit as the store keeps it: NULL is none.
fn Limit::value(self : Limit) -> @moondb.Value {
  match self {
    Finite(n) => Int(n)
    Unlimited => Null
  }
}

///|
/// The limit in column `i` of `r`: NULL is none.
fn limit_at(r : @moondb.Row, i : Int32) -> Limit raise {
  if r.is_null(i) {
    Unlimited
  } else {
    Finite(r.int(i))
  }
}

///|
/// The percent of any window at which a finite mandate waits: the rest is
/// the interactive sessions' reserve.
const RESERVE_AT : Int32 = 80

///|
/// The percent at which an unlimited mandate waits: the window's own limit.
const LIMIT_AT : Int32 = 100

///|
/// The capacity policy of a mandate: the percent of any window that defers
/// it, which keys its deferral in `capacity`. A finite mandate
/// keeps the interactive reserve; an unlimited one stops only at the limit.
fn stop_percent(calls : Limit) -> Int32 {
  if calls is Unlimited {
    LIMIT_AT
  } else {
    RESERVE_AT
  }
}

///|
#derive(ToJson)
priv struct Plan {
  brief : @core.Brief
  phase : String
  due_ms : Int64?
  /// Whether `due_ms` is a not-before that new evidence waits for, rather
  /// than a fallback check it pre-empts.
  hold : Bool
  /// Why the next call is due, or what it waits for.
  due_reason : String
  /// What wakes a mandate that waits, and how to wake it by hand.
  wakes_on : String?
  /// What a waiting mandate awaits, as it was named, and what the runner
  /// last saw of it: nothing calls the agent until it comes
  /// (docs/adr/0014).
  awaits : String?
  remaining : Limit
  seconds : Limit
  stop_percent : Int32
  stalls : Int32
  last_turn : Int32
  interventions : Int32
  held : Bool
}

///|
/// Each enrolled mandate's next call: deterministic, so that no model runs
/// to learn that nothing happened. A wait for outside evidence calls no one
/// until new linked evidence, an owner update or the agent's own timer; a
/// timer is a fallback that evidence pre-empts unless the agent named it a
/// not-before (docs/adr/0010).
fn schedule(tx : @db.Tx) -> Array[Plan] raise {
  let at = @jobs.clock(tx)
  tx
  .query(enrolled, [])
  .map(r => {
    let b = brief(r.text(0), at / 1000L)
    let changed = b.revision != r.int(1)
    let held = !r.is_null(10)
    // A held turn's outcome, by its number: one delivered to an origin
    // waits for its report there.
    let delivered = held &&
      tx
      .query(
        "SELECT 1 FROM attempts WHERE turn=? AND outcome IN ('delivered','answered')",
        [Int(r.int(10))],
      )
      .length() ==
      1
    let stored = if r.is_null(2) { None } else { Some(r.int64(2)) }
    let hold = r.int(12) != 0
    let source = if r.is_null(14) { None } else { Some(r.text(14)) }
    let active = b.status is ("ready" | "waiting" | "blocked")
    // New linked evidence ends a wait, and comes before a fallback check;
    // a not-before keeps it, remembered, until then.
    let linked = !r.is_null(11) &&
      active &&
      (changed || stored is None || !hold)
    let review = r.text(3) == "review"
    let phase = if review {
      "review"
    } else if linked {
      "unblock"
    } else if changed {
      if b.status == "ready" {
        "act"
      } else {
        "explore"
      }
    } else {
      r.text(3)
    }
    let calls = limit_at(r, 4)
    let off = if delivered {
      let turn = r.int(10)
      Some(
        "turn \{turn} was delivered to its origin conversation and awaits its report there; runner resolve \{turn} gives it up, runner unbind \{b.id} runs the mandate headless",
      )
    } else if held {
      Some(
        "an attempt is unfinished: runner status shows it, and runner resolve TURN releases an uncertain one",
      )
    } else if calls is Finite(0) {
      Some("its count of calls is spent: enable it again to renew")
    } else if b.order != "validate" {
      Some("notify-only work stays manual")
    } else if !active {
      Some("the mandate is \{b.status}")
    } else if !r.is_null(15) && r.text(15) != "codex" && r.text(3) != "review" {
      Some(
        "its origin is a \{r.text(15)} conversation, to which no supported path delivers (docs/adr/0013): runner unbind \{b.id} runs it headless",
      )
    } else if !r.is_null(16) && r.text(3) != "review" {
      // One turn at a time in one conversation: the next waits for the
      // outstanding one's report.
      Some(
        "its origin conversation awaits the report of another mandate's turn \{r.int(16)}",
      )
    } else {
      None
    }
    let due = if off is Some(_) {
      None
    } else if linked {
      Some(r.int64(11))
    } else if !changed {
      stored
    } else if b.status == "ready" {
      Some(r.int64(9))
    } else if b.mode == "ongoing" {
      Some(r.int64(9) + backoff(r.int(6)))
    } else {
      None
    }
    let waits_for = match source {
      Some(s) => "new evidence from \{s} or an owner update"
      None =>
        "an owner update: no source is followed, so no evidence can wake it"
    }
    let stored_why = if r.is_null(13) { None } else { Some(r.text(13)) }
    let named = if r.is_null(17) { None } else { Some(r.text(17)) }
    let awaits = if off is None && due is None && b.status != "ready" {
      Some(
        match (named, source) {
          (Some(a), _) if a.has_prefix("installed:") =>
            "the installed \{a[10:]}, which the runner checks itself each minute; last seen: " +
            (if r.is_null(18) { "not yet checked" } else { r.text(18) })
          (Some("owner"), _) | (None, None) =>
            "the owner: nothing it follows can end this wait"
          (_, Some(s)) =>
            "a material change of \{s}: a status past work under way, a wait met or added, a person's comment"
          (Some(a), None) => "\{a}, which no followed source can show"
        },
      )
    } else {
      None
    }
    let due_reason = match (off, due) {
      (Some(why), _) => why
      (None, Some(_)) if review =>
        "Repeated stalls require evidence review after backoff or any later requested wake."
      (None, Some(_)) if linked => "new linked evidence from \{source.unwrap()}"
      (None, Some(_)) if changed => "an owner update at revision \{b.revision}"
      (None, Some(_)) if hold =>
        "the agent's not-before; new evidence waits for it"
      (None, Some(_)) => stored_why.unwrap_or("ready work")
      (None, None) =>
        stored_why.map_or("", w => w + "; ") + "waits for " + waits_for
    }
    {
      brief: b,
      phase,
      due_ms: due,
      hold: hold && due is Some(_) && !linked && !changed,
      due_reason,
      awaits,
      wakes_on: if off is None && due is None {
        Some(
          match source {
            Some(_) =>
              "new evidence on the followed source wakes it; or report or steer it"
            None =>
              "follow a source with briefing follow \{b.id} --revision \{b.revision} --source S, or report or steer it"
          },
        )
      } else {
        None
      },
      remaining: calls,
      seconds: limit_at(r, 5),
      stop_percent: stop_percent(calls),
      stalls: r.int(6),
      last_turn: r.int(7),
      interventions: r.int(8),
      held,
    }
  })
}

///|
/// Each enrolled mandate with its latest brief, whether an attempt of it is
/// unfinished (by the `unfinished` index), its linked wake and source.
let enrolled : String =
  #|SELECT h.brief,e.revision,e.due,e.phase,e.budget,e.seconds,e.stalls,e.last_turn,e.interventions,e.changed,
  #| (SELECT MAX(turn) FROM attempts WHERE id=e.id AND ended IS NULL), (SELECT wake FROM following WHERE id=e.id AND retry=0),
  #| e.hold,e.why,(SELECT source FROM following WHERE id=e.id),
  #| o.engine,(SELECT MIN(a.turn) FROM attempts a JOIN origins s ON s.serial=a.origin
  #|  WHERE a.ended IS NULL AND a.id<>e.id AND s.block=o.block AND s.conversation=o.conversation),
  #| e.awaits,e.awaited
  #|FROM enrollment e LEFT JOIN origins o ON o.id=e.id AND o.ended IS NULL JOIN history h ON h.seq=(
  #| SELECT MAX(seq) FROM history WHERE id=e.id AND brief IS NOT NULL)
  #|ORDER BY e.id

///|
fn backoff(stalls : Int32) -> Int64 {
  60000L << stalls.min(6)
}

///|
fn next_due(tx : @db.Tx) -> Int64? raise {
  // Wake on a competing lease even when its held mandate is the sole
  // enrollment. A killed runner cannot announce its own disappearance.
  if tx
    .query(
      "SELECT COALESCE(j.lease_until,0) FROM attempts a JOIN jobs j ON j.id=a.job WHERE a.outcome IN ('checking','external')",
      [],
    )
    .get(0)
    is Some(r) {
    return Some(r.int64(0) + 1L)
  }
  // An origin's answer is applied at once.
  if !tx
    .query("SELECT 1 FROM attempts WHERE outcome='answered' LIMIT 1", [])
    .is_empty() {
    return Some(0L)
  }
  let mut due = None
  for p in schedule(tx) {
    guard p.due_ms is Some(t) else { continue }
    let t = t.max(deferred(tx, p.stop_percent))
    if due is None || due.unwrap() > t {
      due = Some(t)
    }
  }
  due
}

///|
/// Until when the capacity policy of a mandate with `calls` is deferred: 0
/// when it is not. Each policy's deferral holds its own mandates only.
fn deferred(tx : @db.Tx, stop : Int32) -> Int64 raise {
  deferral(tx, stop).map_or(0L, d => d.0)
}

///|
/// The deferral kept for the policy that stops at `stop`: until when, and
/// why.
fn deferral(tx : @db.Tx, stop : Int32) -> (Int64, String)? raise {
  tx
  .query("SELECT retry,reason FROM capacity WHERE slot=?", [Int(stop)])
  .get(0)
  .map(r => (r.int64(0), r.text(1)))
}

///|
fn score(p : Plan, turn : Int32) -> Int32 {
  let priority = match p.brief.priority {
    "urgent" => 3
    "high" => 2
    "low" => 0
    _ => 1
  }
  let task = match p.phase {
    "unblock" | "verify" | "experiment" | "review" | "correct" => 2
    "explore" => 0
    _ => 1
  }
  priority * 3 + task + (turn - p.last_turn) / 2
}

///|
priv struct Turn {
  plan : Plan
  number : Int32
  job : @jobs.Job
}

///|
fn claim(job : @jobs.Job) -> Turn? raise {
  job.store.write(dry_run=false, tx => {
    reconcile(tx)
    let at = @jobs.clock(tx)
    guard @jobs.owns(tx, job.id, @jobs.pid()) &&
      tx
      .query(
        "SELECT 1 FROM attempts WHERE outcome IN ('checking','external')",
        [],
      )
      .is_empty() else {
      return None
    }
    let n = tx.query("SELECT COALESCE(MAX(turn),0)+1 FROM attempts", [])[0].int(
      0,
    )
    let mut chosen : Plan? = None
    let mut best = (-1, 0, false, 0L)
    for p in schedule(tx) {
      let end = p.brief.deadline.map(s => @string.parse_int64(s))
      let rank = (score(p, n), -p.last_turn, end is Some(_), -end.unwrap_or(0L))
      if p.due_ms is Some(due) &&
        due <= at &&
        deferred(tx, p.stop_percent) <= at &&
        rank > best {
        best = rank
        chosen = Some(p)
      }
    }
    guard chosen is Some(p) else { return None }
    tx.execute(
      "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(?,?,?,?,?,?,?,?,'checking')",
      [
        Int(n),
        Text(p.brief.id),
        Int(p.brief.revision),
        Text(job.id),
        Int(@jobs.pid()),
        Text(p.phase),
        Int64(p.due_ms.unwrap()),
        Int64(at),
      ],
    )
    Some({ plan: p, number: n, job, })
  }).0
}

///|
fn Turn::valid(self : Turn, tx : @db.Tx) -> Bool raise {
  let b = self.plan.brief
  @jobs.owns(tx, self.job.id, @jobs.pid()) &&
  tx
  .query(
    "SELECT 1 FROM enrollment e JOIN attempts a ON a.id=e.id WHERE e.id=? AND e.last_turn IN (?,?) AND a.turn=? AND a.outcome IN ('checking','external')",
    [Text(b.id), Int(self.plan.last_turn), Int(self.number), Int(self.number)],
  )
  .length() ==
  1 &&
  latest(tx, b.id, now(tx)) is Some(current) &&
  b.revision == current.revision &&
  current.status != "expired"
}
