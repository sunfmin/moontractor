///|
#derive(ToJson)
priv struct Plan {
  brief : @core.Brief
  phase : String
  due_ms : Int64?
  due_reason : String?
  remaining : Int32
  seconds : Int32
  stalls : Int32
  last_turn : Int32
  interventions : Int32
  held : Bool
}

///|
fn schedule(tx : @db.Tx) -> Array[Plan] raise {
  let at = @jobs.clock(tx)
  tx
  .query(enrolled, [])
  .map(r => {
    let b = brief(r.text(0), at / 1000L)
    let changed = b.revision != r.int(1)
    let held = r.int(10) != 0
    // A fresh signal can end an untimed wait. An explicit timer or
    // review backoff still controls when the agent sees the new evidence.
    let linked = !r.is_null(11) &&
      b.status is ("waiting" | "blocked") &&
      (changed || r.is_null(2) || r.text(3) == "explore")
    let phase = if r.text(3) == "review" {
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
    let due = if held ||
      r.int(4) <= 0 ||
      b.order != "validate" ||
      !(b.status is ("ready" | "waiting" | "blocked")) {
      None
    } else if linked {
      Some(r.int64(11))
    } else if !changed {
      if r.is_null(2) {
        None
      } else {
        Some(r.int64(2))
      }
    } else if b.status == "ready" {
      Some(r.int64(9))
    } else if b.mode == "ongoing" {
      Some(r.int64(9) + backoff(r.int(6)))
    } else {
      None
    }
    {
      brief: b,
      phase,
      due_ms: due,
      due_reason: if due is Some(_) && !changed && phase == "review" {
        Some(
          "Repeated stalls require evidence review after backoff or any later requested wake.",
        )
      } else {
        None
      },
      remaining: r.int(4),
      seconds: r.int(5),
      stalls: r.int(6),
      last_turn: r.int(7),
      interventions: r.int(8),
      held,
    }
  })
}

///|
/// Each enrolled mandate with its latest brief, whether an attempt of it is
/// unfinished (by the `unfinished` index), and its linked wake.
let enrolled : String =
  #|SELECT h.brief,e.revision,e.due,e.phase,e.budget,e.seconds,e.stalls,e.last_turn,e.interventions,e.changed,
  #| EXISTS(SELECT 1 FROM attempts WHERE id=e.id AND ended IS NULL), (SELECT wake FROM following WHERE id=e.id AND retry=0)
  #|FROM enrollment e JOIN history h ON h.seq=(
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
  let mut due = None
  for p in schedule(tx) {
    if p.due_ms is Some(t) && (due is None || due.unwrap() > t) {
      due = Some(t)
    }
  }
  if due is Some(t) &&
    tx.query("SELECT retry FROM capacity", []).get(0) is Some(r) {
    return Some(t.max(r.int64(0)))
  }
  due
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
    "unblock" | "verify" | "experiment" | "review" => 2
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
        "SELECT 1 FROM attempts WHERE outcome IN ('checking','external') UNION ALL SELECT 1 FROM capacity WHERE retry>?",
        [Int64(at)],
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
      if p.due_ms is Some(due) && due <= at && rank > best {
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
