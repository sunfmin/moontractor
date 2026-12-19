///|
/// A call the runner made at its own boundary (a `rex`, a `factorium`, a
/// version probe) for the mandate it served then, as it ended well: the
/// operation it compares by, the exact work it asked, what it answered and
/// how long it took (docs/adr/0026). A call that failed is no sample.
priv struct Call {
  id : String
  op : String
  work : String
  answer : String
  ms : Int64
}

///|
/// The mandate the runner serves now: the calls it makes are that
/// mandate's own. None while it does shared work (the tracker's change
/// stream, a whoami asked for several origins at once), which no mandate is
/// told of.
let serving : Ref[String?] = { val: None, }

///|
/// The calls made since the last stage ended, kept in memory only.
let made : Array[Call] = []

///|
/// Serve `id` (or nothing) from now on.
fn serve(id : String?) -> Unit {
  serving.val = id
}

///|
/// The operation a call is compared by: the program and the words of its
/// arguments that name what it does, never a target or a value.
fn operation(program : String, args : Array[String]) -> String {
  let words = []
  let mut value = false
  for a in args {
    // A flag's value names a target, never the operation.
    if value {
      value = false
    } else if a.has_prefix("-") {
      value = !a.contains("=")
    } else if a != "" && a.iter().all(c => (c >= 'a' && c <= 'z') || c == '_') {
      words.push(a)
    }
  }
  let name = program.split("/").last().map_or(program, s => s.to_owned())
  [name, ..words[:words.length().min(3)]].join(" ")
}

///|
/// Keep a call made for the mandate served now: `ok` when it answered as it
/// should, `answer` what it printed, `ms` how long it took.
fn note(
  program : String,
  args : Array[String],
  input : String,
  ok : Bool,
  answer : String,
  ms : Int64,
) -> Unit {
  guard ok && serving.val is Some(id) else { return }
  let work = line(
    [program, ..args].join(" ") +
    (if input == "" { "" } else { " < \{input.length()} bytes" }),
    200,
  )
  made.push({ id, op: operation(program, args), work, answer, ms, })
}

///|
/// The size class of an answer, by its bytes' power of two: work whose
/// answer changed size is other work, compared apart.
fn size_class(answer : String) -> Int32 {
  let mut n = @utf8.encode(answer).length()
  let mut bits = 0
  while n > 0 {
    n = n >> 1
    bits += 1
  }
  bits
}

///|
/// How many samples of one condition a store keeps: the newest.
const KEPT : Int32 = 10

///|
/// Latency: the samples a baseline is the median of, the slow ones in a row
/// that make a regression, each at least `SLOWER` times the baseline and
/// `SLOWER_BY` ms past it, and the ones in a row under that that end one.
const BASELINE : Int32 = 5

///|
const SLOW_RUN : Int32 = 5

///|
const SLOWER : Int64 = 2L

///|
const SLOWER_BY : Int64 = 500L

///|
const RECOVERED_RUN : Int32 = 3

///|
/// Redundant calls: the stages in a row that each repeat one exact call
/// with the same answer, and the stages in a row that make it once, that
/// open and end one.
const REPEAT_RUN : Int32 = 3

///|
/// Stalled work: the turns in a row woken by new evidence that end with no
/// progress open one; one with progress ends it.
const STALL_RUN : Int32 = 3

///|
/// The kinds of condition, as `signals` keeps them.
let latency : String = "latency"

///|
let repeated : String = "repeated"

///|
let stalled : String = "stalled"

///|
/// The last `n` of `samples`, or None when there are fewer.
fn last_n(samples : Array[Int64], n : Int32) -> ArrayView[Int64]? {
  if samples.length() < n {
    None
  } else {
    Some(samples[samples.length() - n:])
  }
}

///|
/// The median of `values`, the lower of the middle two.
fn median(values : ArrayView[Int64]) -> Int64 {
  let sorted = values.to_owned()
  sorted.sort()
  sorted[(sorted.length() - 1) / 2]
}

///|
/// What one condition's samples show, with its baseline: Some(true) when an
/// episode opens, Some(false) when the open one ends, None when neither.
fn judged(
  kind : String,
  samples : Array[Int64],
  base : Int64?,
  open : Bool,
) -> Bool? {
  if kind == latency {
    guard base is Some(b) else { return None }
    let slow = (b * SLOWER).max(b + SLOWER_BY)
    if !open &&
      last_n(samples, SLOW_RUN) is Some(run) &&
      run.iter().all(v => v >= slow) {
      Some(true)
    } else if open &&
      last_n(samples, RECOVERED_RUN) is Some(run) &&
      run.iter().all(v => v < slow) {
      Some(false)
    } else {
      None
    }
  } else if kind == repeated {
    if !open &&
      last_n(samples, REPEAT_RUN) is Some(run) &&
      run.iter().all(v => v > 0L) {
      Some(true)
    } else if open &&
      last_n(samples, REPEAT_RUN) is Some(run) &&
      run.iter().all(v => v == 0L) {
      Some(false)
    } else {
      None
    }
  } else if !open &&
    last_n(samples, STALL_RUN) is Some(run) &&
    run.iter().all(v => v > 0L) {
    Some(true)
  } else if open && samples.last() is Some(0L) {
    Some(false)
  } else {
    None
  }
}

///|
/// What an episode of a condition showed when it opened, for the lead and
/// for status.
fn observation(
  kind : String,
  key : String,
  samples : Array[Int64],
  base : Int64?,
) -> Json {
  let run = if kind == latency {
    SLOW_RUN
  } else if kind == repeated {
    REPEAT_RUN
  } else {
    STALL_RUN
  }
  let seen = last_n(samples, run).unwrap()
  let out : Map[String, Json] = {
    "kind": Json::string(kind),
    "key": Json::string(key),
    "in_a_row": ToJson::to_json(run),
  }
  if kind == latency {
    out["median_ms"] = Json::number(median(seen).to_double())
    out["baseline_ms"] = Json::number(base.unwrap_or(0L).to_double())
  } else if kind == repeated {
    out["repeats"] = Json::number(median(seen).to_double())
  }
  Json::object(out)
}

///|
/// Add `value` to mandate `id`'s condition `kind` `key`, and open or end
/// its episode as the samples now show. A new row is made only for a
/// sample that counts against it (`value` > 0, or any latency).
fn sample(
  tx : @db.Tx,
  id : String,
  kind : String,
  key : String,
  value : Int64,
) -> Unit raise {
  let row = tx
    .query(
      "SELECT samples,base,opened FROM signals WHERE id=? AND kind=? AND key=?",
      [Text(id), Text(kind), Text(key)],
    )
    .get(0)
  if row is None && value == 0L && kind != latency {
    return
  }
  let samples : Array[Int64] = match row {
    Some(r) =>
      match @json.parse(r.text(0)) {
        Array(values) =>
          values.map(v => {
            match v {
              Number(n, ..) => n.to_int64()
              _ => 0L
            }
          })
        _ => []
      }
    None => []
  }
  samples.push(value)
  if samples.length() > KEPT {
    samples.remove(0) |> ignore
  }
  let open = row is Some(r) && !r.is_null(2)
  let mut base = match row {
    Some(r) if !r.is_null(1) => Some(r.int64(1))
    _ => None
  }
  // A baseline from the first healthy samples, kept after.
  if kind == latency && base is None && samples.length() >= BASELINE {
    base = Some(median(samples[:BASELINE]))
  }
  let stored = Json::array(samples.map(v => Json::number(v.to_double()))).stringify()
  let at = @jobs.clock(tx)
  tx.execute(
    (
      #|INSERT INTO signals(id,kind,key,samples,base,episodes) VALUES(?,?,?,?,?,0)
      #|ON CONFLICT(id,kind,key) DO UPDATE SET samples=excluded.samples,base=excluded.base
    ),
    [
      Text(id),
      Text(kind),
      Text(key),
      Text(stored),
      base.map_or(Null, b => Int64(b)),
    ],
  )
  match judged(kind, samples, base, open) {
    Some(true) =>
      tx.execute(
        "UPDATE signals SET opened=?,offered=NULL,episodes=episodes+1,observed=? WHERE id=? AND kind=? AND key=?",
        [
          Int64(at),
          Text(observation(kind, key, samples, base).stringify()),
          Text(id),
          Text(kind),
          Text(key),
        ],
      )
    Some(false) => {
      // Recovered before it was told: its lead is withdrawn, not typed.
      let why = tx
        .query(
          "SELECT episodes FROM signals WHERE id=? AND kind=? AND key=? AND offered IS NULL",
          [Text(id), Text(kind), Text(key)],
        )
        .get(0)
        .map(r => measured_why(kind, key, r.int(0)))
      if why is Some(w) {
        tx.execute(
          "UPDATE enrollment SET due=NULL,hold=0,why=CASE WHEN awaits IS NOT NULL THEN 'the agent awaits '||awaits ELSE 'the agent waits for outside evidence' END WHERE id=? AND why=?",
          [Text(id), Text(w)],
        )
      }
      tx.execute(
        "UPDATE signals SET opened=NULL,offered=NULL WHERE id=? AND kind=? AND key=?",
        [Text(id), Text(kind), Text(key)],
      )
    }
    None => ()
  }
}

///|
/// Why an exploration of a measured lead is due: the condition and its
/// episode, so that one episode is offered once, whatever its wording.
fn measured_why(kind : String, key : String, episode : Int32) -> String {
  "\{exploration_why}, a lead the runner measured: \{kind} #\{episode} of \{key}"
}

///|
/// The condition a measured lead's wake `why` names: kind and key.
fn measured_of(why : String) -> (String, String)? {
  guard why.strip_prefix("\{exploration_why}, a lead the runner measured: ")
    is Some(rest) &&
    rest.split_once(" #") is Some((kind, rest)) &&
    rest.split_once(" of ") is Some((_, key)) else {
    return None
  }
  Some((kind.to_owned(), key.to_owned()))
}

///|
/// Whether a wake `why` is a lead, the agent's or a measured one: either is
/// speculative, and waits while its block is busy.
fn speculative(why : String) -> Bool {
  lead_of(why) is Some(_) || measured_of(why) is Some(_)
}

///|
/// Offer mandate `id` the oldest episode not yet told, as an exploration
/// at its cadence, when nothing else is due or out: an exploring mandate
/// that waits, untimed, unparked, with no turn, review or lead pending
/// (docs/adr/0026). Its await and source stay armed and come first.
fn offer(tx : @db.Tx, id : String) -> Unit raise {
  guard tx
    .query(
      "SELECT kind,key,episodes FROM signals WHERE id=? AND opened IS NOT NULL AND offered IS NULL ORDER BY opened LIMIT 1",
      [Text(id)],
    )
    .get(0)
    is Some(r) else {
    return
  }
  let why = measured_why(r.text(0), r.text(1), r.int(2))
  guard tx
    .query(
      "SELECT quiet FROM enrollment WHERE id=? AND explore=1 AND due IS NULL AND phase<>'review' AND pending IS NULL",
      [Text(id)],
    )
    .get(0)
    is Some(e) &&
    schedule(tx)
    .iter()
    .any(p => {
      p.brief.id == id &&
      p.explore &&
      p.due_ms is None &&
      p.awaits is Some(_) &&
      !p.held
    }) else {
    return
  }
  let at = @jobs.clock(tx)
  let after = tx
    .query("SELECT ended FROM attempts WHERE id=? ORDER BY turn DESC LIMIT 1", [
      Text(id),
    ])
    .get(0)
    .bind(r => if r.is_null(0) { None } else { Some(r.int64(0)) })
    .unwrap_or(at)
  tx.execute(
    "UPDATE enrollment SET due=?,hold=0,phase='explore',why=? WHERE id=? AND due IS NULL",
    [Int64(at.max(after + cadence(e.int(0)))), Text(why), Text(id)],
  )
}

///|
/// Offer each exploring mandate with an episode not yet told its lead, if
/// it is free for one: as a pass begins, so that a lead a check's evidence
/// went before comes after it.
fn offer_all(tx : @db.Tx) -> Unit raise {
  for
    r in tx.query(
      "SELECT DISTINCT id FROM signals WHERE opened IS NOT NULL AND offered IS NULL",
      [],
    ) {
    offer(tx, r.text(0))
  }
}

///|
/// The measured lead turn `why` names has been typed (or may have been):
/// its episode is told, never again.
fn told(tx : @db.Tx, id : String, why : String) -> Unit raise {
  guard measured_of(why) is Some((kind, key)) else { return }
  tx.execute(
    "UPDATE signals SET offered=? WHERE id=? AND kind=? AND key=? AND opened IS NOT NULL",
    [Int64(@jobs.clock(tx)), Text(id), Text(kind), Text(key)],
  )
}

///|
/// A turn of exploring mandate `id` ended: one woken by new evidence (a
/// followed source, an awaited installation) that moved nothing counts
/// against the work it waits for, one that moved it ends the count.
fn turn_sampled(
  tx : @db.Tx,
  id : String,
  key : String,
  woken : String,
  moved : Bool,
) -> Unit raise {
  let evidence = woken.has_prefix("new linked evidence") ||
    woken.has_prefix(await_came)
  if moved {
    sample(tx, id, stalled, key, 0L)
  } else if evidence {
    sample(tx, id, stalled, key, 1L)
  } else {
    return
  }
  offer(tx, id)
}

///|
/// Keep the calls made since the last stage as samples of the exploring
/// mandates they served, then offer a lead an episode opened: each call's
/// time by its operation and answer size, and each exact call repeated
/// with the same answer in this stage (docs/adr/0026). Nothing is kept for
/// any other mandate, nor for a stage that made no call for one.
fn flush(store : @db.Store) -> Unit {
  let calls = made.copy()
  made.clear()
  serve(None)
  if calls.is_empty() {
    return
  }
  // A store that cannot be written now loses these samples, nothing else.
  (store.write(dry_run=false, tx => {
    let ids : Array[String] = []
    for c in calls {
      if !ids.contains(c.id) {
        ids.push(c.id)
      }
    }
    for id in ids {
      if tx
        .query("SELECT 1 FROM enrollment WHERE id=? AND explore=1", [Text(id)])
        .is_empty() {
        continue
      }
      let mine = calls.filter(c => c.id == id)
      let by_work : Map[String, (String, Int64, Bool)] = Map([])
      for c in mine {
        sample(tx, id, latency, "\{c.op} ~2^\{size_class(c.answer)}B", c.ms)
        by_work[c.work] = match by_work.get(c.work) {
          None => (c.answer, 0L, true)
          Some((answer, n, same)) =>
            (answer, n + 1L, same && answer == c.answer)
        }
      }
      for work, seen in by_work {
        let (_, repeats, same) = seen
        sample(tx, id, repeated, work, if same { repeats } else { 0L })
      }
      offer(tx, id)
    }
  })
  |> ignore) catch {
    _ => ()
  }
}

///|
/// The lead an episode of mandate `id` that wake `why` names gives, in one
/// sentence of the owner's language (`zh`): what was measured, what to
/// look into and why.
fn measured_lead(
  tx : @db.Tx,
  id : String,
  why : String,
  zh : Bool,
) -> String? raise {
  guard measured_of(why) is Some((kind, key)) &&
    tx
    .query(
      "SELECT observed FROM signals WHERE id=? AND kind=? AND key=? AND observed IS NOT NULL",
      [Text(id), Text(kind), Text(key)],
    )
    .get(0)
    is Some(r) else {
    return None
  }
  let seen = @json.parse(r.text(0))
  let number = (name : String) => {
    match seen {
      Object(fields) if fields.get(name) is Some(Number(n, ..)) => n.to_int64()
      _ => 0L
    }
  }
  let n = number("in_a_row")
  let op = key.split(" ~2^").next().map_or(key, s => s.to_owned())
  Some(
    if kind == latency {
      if zh {
        "运行器为这个任务调用 `\{op}`，连续 \{n} 次耗时约 \{number("median_ms")} 毫秒，之前约 \{number("baseline_ms")} 毫秒，答复大小没变：查一下是什么让它变慢。"
      } else {
        "The runner's `\{op}` calls for this mandate took about \{number("median_ms")} ms \{n} times in a row, against \{number("baseline_ms")} ms before for answers of the same size: find what made them slower."
      }
    } else if kind == repeated {
      if zh {
        "运行器连续 \{n} 轮都把同一个调用 `\{op}` 多做了 \{number("repeats")} 次，答复相同、没有新输入：查一下为什么重复做同一件事。"
      } else {
        "In each of its last \{n} rounds the runner made the same call `\{op}` \{number("repeats")} more time(s) with the same answer and no new input: find why it repeats the work."
      }
    } else if zh {
      "连续 \{n} 轮都是被新证据（\{key}）叫醒却没有进展：查一下为什么这些证据推不动工作。"
    } else {
      "\{n} turns in a row woken by new evidence (\{key}) moved nothing: find why that evidence does not move the work."
    },
  )
}

///|
/// Mandate `id`'s conditions, as status shows them: each one's samples,
/// baseline, open episode and whether it was told, the last 10 changed.
fn signals_of(tx : @db.Tx, id : String) -> Array[Json] raise {
  tx
  .query(
    "SELECT kind,key,samples,base,opened,offered,episodes,observed FROM signals WHERE id=? ORDER BY opened IS NULL,episodes DESC,kind,key LIMIT 10",
    [Text(id)],
  )
  .map(r => {
    let json : Map[String, Json] = {
      "kind": Json::string(r.text(0)),
      "key": Json::string(r.text(1)),
      "samples": @json.parse(r.text(2)),
      "episodes": ToJson::to_json(r.int(6)),
      "open": Json::boolean(!r.is_null(4)),
      "told": Json::boolean(!r.is_null(5)),
    }
    if !r.is_null(3) {
      json["baseline_ms"] = Json::number(r.int64(3).to_double())
    }
    if !r.is_null(7) {
      json["observed"] = @json.parse(r.text(7))
    }
    Json::object(json)
  })
}
