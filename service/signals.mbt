///|
/// A call the runner made at its own boundary (a `rex`, a `ringmaster`, a
/// version probe) for the mandate it served then: the operation it
/// compares by, the exact work it asked, what it answered and how long it
/// took (docs/adr/0026). A call that failed is no latency or repeat sample,
/// and keeps no answer: only its operation and time, a cost apart
/// (docs/adr/0040).
priv struct Call {
  id : String
  op : String
  work : String
  answer : String
  ms : Int64
  failed : Bool
}

///|
/// Per-stage metering handle carrying the mandate currently attributed and
/// the calls collected during that stage (ADR 0026). Passed explicitly so
/// concurrent stages or raised errors never leak ambient global state.
priv struct Meter {
  target : String?
  calls : Array[Call]
}

///|
fn Meter::new(target? : String) -> Meter {
  { target, calls: [], }
}

///|
fn Meter::for_mandate(self : Meter, id : String?) -> Meter {
  { target: id, calls: self.calls, }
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
/// Keep a call made for `meter`'s mandate: `ok` when it answered as it
/// should, `answer` what it printed, `ms` how long it took. A failed call
/// keeps its operation and time, never what it printed.
fn note(
  program : String,
  args : Array[String],
  input : String,
  ok : Bool,
  answer : String,
  ms : Int64,
  meter? : Meter,
) -> Unit {
  guard meter is Some({ target: Some(id), calls, }) else { return }
  let work = line(
    [program, ..args].join(" ") +
    (if input == "" { "" } else { " < \{input.length()} bytes" }),
    200,
  )
  calls.push({
    id,
    op: operation(program, args),
    work,
    answer: if ok {
      answer
    } else {
      ""
    },
    ms,
    failed: !ok,
  })
}

///|
/// The size class of an answer, by its bytes' power of two: work whose
/// answer is of another class is other work, compared apart. Sizes within
/// one class may differ, and are not kept.
fn size_class(answer : String) -> Int32 {
  magnitude(@utf8.encode(answer).length().to_int64())
}

///|
/// What separates a latency key's operation from its size class, `OP ~2^NB`.
const SIZED : String = " ~2^"

///|
/// The least and most bytes of the size class (`size_class`) a latency key
/// names: None for a key that names none.
fn class_bytes(key : String) -> (Int64, Int64)? {
  guard key.split(SIZED).collect() is [_, class] &&
    class.strip_suffix("B") is Some(digits) else {
    return None
  }
  let n = @string.parse_int(digits) catch { _ => return None }
  guard n >= 0 && n < 63 else { return None }
  Some(if n == 0 { (0L, 0L) } else { (1L << (n - 1), (1L << n) - 1L) })
}

///|
/// The size class of the answers a latency key's calls gave, said in English
/// and Chinese.
fn sizes_said(key : String) -> (String, String) {
  match class_bytes(key) {
    Some((least, most)) =>
      (
        "all answers in one size class, \{least} to \{most} bytes, within which sizes may differ",
        "前后的答复都在 \{least} 到 \{most} 字节这一档，档内大小可能不同",
      )
    None => ("answer sizes were not kept", "没有记录答复大小")
  }
}

///|
/// How many samples of one condition a store keeps: the newest.
const KEPT : Int32 = 10

///|
/// Latency: the samples a baseline is the median of; a slow one is at least
/// `SLOWER` times the baseline and `SLOWER_BY` ms past it.
const BASELINE : Int32 = 5

///|
const SLOWER : Int64 = 2L

///|
const SLOWER_BY : Int64 = 500L

///|
/// The kinds of condition, as `signals` keeps them.
let latency : String = "latency"

///|
let repeated : String = "repeated"

///|
let stalled : String = "stalled"

///|
/// Waste (docs/adr/0040): an operation that failed in a stage, made no
/// answer of its own there, and was followed by other calls of the same
/// program that did: a fallback, its failed attempt the excess.
let fallback : String = "fallback"

///|
/// Waste: the cost of one exact call of an operation in a stage, its
/// processes (keyed `OP processes`, in hundredths a work) or its answer's
/// bytes (`OP bytes`), against the median of its first 5 stages.
let costlier : String = "costlier"

///|
/// A costlier sample counts against it once at least twice its baseline and
/// past it by this much: one whole process more a work, or 1 KiB more a
/// work (docs/adr/0040).
const MORE_PROCESSES : Int64 = 100L

///|
const MORE_BYTES : Int64 = 1024L

///|
/// How many episodes of one waste condition are told: the first, and one
/// recurrence after a recovery. Later ones are kept, not told.
const TOLD_EPISODES : Int32 = 2

///|
/// How many samples in a row against it open an episode of `kind`, and how
/// many in a row not against it end one: 5 slow calls and 3 others; 3
/// stages repeating one exact call and 3 that do not; 3 turns woken by
/// evidence that moved nothing and 1 that moved it; 10 stages falling back
/// and 3 that do not; 5 stages costlier and 3 that are not.
fn runs(kind : String) -> (Int32, Int32) {
  if kind == latency || kind == costlier {
    (5, 3)
  } else if kind == repeated {
    (3, 3)
  } else if kind == fallback {
    (10, 3)
  } else {
    (3, 1)
  }
}

///|
/// The value from which a sample of condition `kind` `key`, judged against
/// baseline `base`, counts against it.
fn against_from(kind : String, key : String, base : Int64) -> Int64 {
  let by = if kind == latency {
    SLOWER_BY
  } else if key.has_suffix(" bytes") {
    MORE_BYTES
  } else {
    MORE_PROCESSES
  }
  (base * SLOWER).max(base + by)
}

///|
/// The operation condition `kind` `key` is about, when one: two conditions
/// open on one operation are one notice.
fn operation_of(kind : String, key : String) -> String? {
  if kind == latency {
    key.split(SIZED).next().map(s => s.to_owned())
  } else if kind == repeated {
    let words : Array[String] = key.split(" ").map(w => w.to_owned()).collect()
    guard words is [program, ..] else { return None }
    Some(operation(program, words[1:].to_owned()))
  } else if kind == fallback {
    Some(key)
  } else if kind == costlier {
    match key.strip_suffix(" processes") {
      Some(op) => Some(op.to_owned())
      None => key.strip_suffix(" bytes").map(op => op.to_owned())
    }
  } else {
    None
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
/// A latency sample counts against it once slow against a baseline; any
/// other, once above 0.
fn judged(
  kind : String,
  samples : Array[Int64],
  base : Int64?,
  open : Bool,
  key~ : String = "",
) -> Bool? {
  guard counts_against(kind, key, base) is Some(against) else { return None }
  let (opens, ends) = runs(kind)
  let n = if open { ends } else { opens }
  guard samples.length() >= n else { return None }
  if samples[samples.length() - n:].iter().all(v => against(v) != open) {
    Some(!open)
  } else {
    None
  }
}

///|
/// Whether a sample of condition `kind` `key` counts against it, given its
/// baseline: None while one judged by a baseline has none.
fn counts_against(
  kind : String,
  key : String,
  base : Int64?,
) -> ((Int64) -> Bool)? {
  if kind == latency || kind == costlier {
    guard base is Some(b) else { return None }
    let from = against_from(kind, key, b)
    Some(v => v >= from)
  } else {
    Some(v => v > 0L)
  }
}

///|
/// What an episode of a condition showed when it opened, at `at`, for the
/// lead and for status: a slowdown's own slow calls, which the samples kept
/// soon roll past (docs/adr/0075); with `tally`, what its run cost
/// (docs/adr/0040).
fn observation(
  kind : String,
  key : String,
  samples : Array[Int64],
  base : Int64?,
  tally : Map[String, Json]?,
  at : Int64,
) -> Map[String, Json] {
  let run = runs(kind).0
  let seen = samples[samples.length() - run:]
  let out : Map[String, Json] = {
    "kind": Json::string(kind),
    "key": Json::string(key),
    "in_a_row": ToJson::to_json(run),
    "observed_ms": Json::number(at.to_double()),
  }
  if kind == latency {
    out["median_ms"] = Json::number(median(seen).to_double())
    out["baseline_ms"] = Json::number(base.unwrap_or(0L).to_double())
    out["samples_ms"] = int64_array(seen)
  } else if kind == repeated {
    out["repeats"] = Json::number(median(seen).to_double())
  } else if kind == costlier {
    out["median"] = Json::number(median(seen).to_double())
    out["baseline"] = Json::number(base.unwrap_or(0L).to_double())
  }
  if tally is Some(t) {
    out["cost"] = Json::object(t)
  }
  out
}

///|
/// The newest observation told, of `earlier`, the condition's last: itself
/// once told, else the one it kept. Never one within another.
fn last_told(earlier : String?) -> Json? raise {
  guard earlier is Some(text) && @json.parse(text) is Object(fields) else {
    return None
  }
  guard fields.contains("told_ms") else { return fields.get("last_told") }
  fields.remove("last_told")
  fields.remove("since_told")
  Some(Json::object(fields))
}

///|
/// `values` as a JSON array.
fn int64_array(values : ArrayView[Int64]) -> Json {
  Json::array(values.map(v => Json::number(v.to_double())))
}

///|
/// The number `name` of a JSON object, 0 when absent.
fn count_of(fields : Map[String, Json], name : String) -> Int64 {
  match fields.get(name) {
    Some(Number(n, ..)) => n.to_int64()
    _ => 0L
  }
}

///|
/// Parse a JSON array of numbers (stored in `signals.samples`) into `Int64`.
fn parse_int64_array(text : String) -> Array[Int64] raise {
  match @json.parse(text) {
    Array(values) =>
      values.map(v => {
        match v {
          Number(n, ..) => n.to_int64()
          _ => 0L
        }
      })
    _ => []
  }
}

///|
/// `said`, a slow-operation question's sentence, with the latency condition
/// `key` whose calls it is about and how many came `since` it was chosen,
/// kept with the choice (docs/adr/0079).
fn asks_of(said : Json, key : String) -> Json {
  guard said is Object(fields) else { return said }
  fields["asked_of"] = { "key": Json::string(key), "since": 0 }
  said
}

///|
/// The slow-operation question of mandate `id` due for `why` was typed: the
/// next call is its own delivery's (`asked_already`).
fn asked_slow(tx : @db.Tx, id : String, why : String) -> Unit raise {
  guard chosen_of(why) is Some(_) else { return }
  tx.execute(
    "UPDATE enrollment SET chosen=json_set(chosen,'$.said.asked_of.told',json_extract(chosen,'$.said.asked_of.since')) WHERE id=? AND json_extract(chosen,'$.said.asked_of.key') IS NOT NULL",
    [Text(id)],
  )
}

///|
/// Whether the call just counted, the last of a slowdown of `key`, is that
/// of the delivery of a question typed about one or more of its others.
fn asked_already(tx : @db.Tx, id : String, key : String) -> Bool raise {
  !tx
  .query(
    "SELECT 1 FROM enrollment WHERE id=? AND json_extract(chosen,'$.said.asked_of.key')=? AND json_extract(chosen,'$.said.asked_of.since')=json_extract(chosen,'$.said.asked_of.told')+1 AND json_extract(chosen,'$.said.asked_of.since')<?",
    [Text(id), Text(key), Int(runs(latency).0)],
  )
  .is_empty()
}

///|
/// Add `value` to mandate `id`'s condition `kind` `key`, and open or end
/// its episode as the samples now show. A new row is made only for a
/// sample that counts against it (`value` > 0, or any latency or cost).
/// Given `cost`, what this stage spent on it (counts by name, among them
/// `works`), a sample against it adds that to its run's tally, kept from
/// the first such sample until one that is not, or while open until it
/// ends (docs/adr/0040). An episode that opens on an operation another
/// open one of the mandate names already, or past its told episodes, is
/// kept as told; one the delivery of a question about its calls completes
/// was told by it (docs/adr/0079).
fn sample(
  tx : @db.Tx,
  id : String,
  kind : String,
  key : String,
  value : Int64,
  cost? : Map[String, Int64],
) -> Unit raise {
  let row = tx
    .query(
      "SELECT samples,base,opened,offered,episodes,tally,observed FROM signals WHERE id=? AND kind=? AND key=?",
      [Text(id), Text(kind), Text(key)],
    )
    .get(0)
  if row is None && value == 0L && kind != latency && kind != costlier {
    return
  }
  let samples = row.map_or([], r => parse_int64_array(r.text(0)))
  samples.push(value)
  if samples.length() > KEPT {
    samples.remove(0) |> ignore
  }
  let open = row is Some(r) && !r.is_null(2)
  let mut base = row.bind(r => opt_int64(r, 1))
  // A baseline from the first healthy samples, kept after.
  if (kind == latency || kind == costlier) &&
    base is None &&
    samples.length() >= BASELINE {
    base = Some(median(samples[:BASELINE]))
  }
  let at = @jobs.clock(tx)
  let against = counts_against(kind, key, base) is Some(f) && f(value)
  let earlier : Map[String, Json]? = match row.bind(r => opt_text(r, 5)) {
    Some(text) =>
      match @json.parse(text) {
        Object(fields) => Some(fields)
        _ => None
      }
    None => None
  }
  let tally : Map[String, Json]? = match cost {
    None => None
    Some(_) if !against => if open { earlier } else { None }
    Some(spent) => {
      let t = earlier.unwrap_or({ "since_ms": Json::number(at.to_double()) })
      let add = (name : String, n : Int64) => {
        t[name] = Json::number((count_of(t, name) + n).to_double())
      }
      add("stages", 1L)
      for name, n in spent {
        add(name, n)
      }
      if kind == costlier && base is Some(b) {
        let scale = if key.has_suffix(" processes") { 100L } else { 1L }
        add("excess", (value - b) * spent.get("works").unwrap_or(1L) / scale)
      }
      Some(t)
    }
  }
  let stored = int64_array(samples).stringify()
  tx.execute(
    (
      #|INSERT INTO signals(id,kind,key,samples,base,episodes,tally) VALUES(?,?,?,?,?,0,?)
      #|ON CONFLICT(id,kind,key) DO UPDATE SET samples=excluded.samples,base=excluded.base,tally=excluded.tally,
      #| observed=CASE WHEN json_extract(observed,'$.since_told')+1<json_array_length(excluded.samples)
      #|  THEN json_set(observed,'$.since_told',json_extract(observed,'$.since_told')+1)
      #|  ELSE json_remove(observed,'$.since_told') END
    ),
    [
      Text(id),
      Text(kind),
      Text(key),
      Text(stored),
      base.map_or(Null, b => Int64(b)),
      tally.map_or(Null, t => Text(Json::object(t).stringify())),
    ],
  )
  if kind == latency {
    tx.execute(
      "UPDATE enrollment SET chosen=json_set(chosen,'$.said.asked_of.since',json_extract(chosen,'$.said.asked_of.since')+1) WHERE id=? AND json_extract(chosen,'$.said.asked_of.key')=?",
      [Text(id), Text(key)],
    )
  }
  match judged(kind, samples, base, open, key~) {
    Some(true) => {
      let asked = kind == latency && asked_already(tx, id, key)
      let episode = row.map_or(1, r => r.int(4) + 1)
      // Already said by another open episode on the same operation, or a
      // recurrence past the one told after a recovery: kept, not told.
      let folded = asked ||
        (cost is Some(_) && episode > TOLD_EPISODES) ||
        (
          operation_of(kind, key) is Some(op) &&
          tx
          .query(
            "SELECT kind,key FROM signals WHERE id=? AND opened IS NOT NULL AND NOT (kind=? AND key=?)",
            [Text(id), Text(kind), Text(key)],
          )
          .iter()
          .any(o => operation_of(o.text(0), o.text(1)) == Some(op))
        )
      let seen = observation(kind, key, samples, base, tally, at)
      if last_told(row.bind(r => opt_text(r, 6))) is Some(told) {
        seen["last_told"] = told
      }
      if asked {
        seen["told_ms"] = Json::number(at.to_double())
      }
      tx.execute(
        "UPDATE signals SET opened=?,offered=?,episodes=episodes+1,observed=? WHERE id=? AND kind=? AND key=?",
        [
          Int64(at),
          if folded {
            Int64(at)
          } else {
            Null
          },
          Text(Json::object(seen).stringify()),
          Text(id),
          Text(kind),
          Text(key),
        ],
      )
    }
    Some(false) => {
      // Recovered before it was told: its lead is withdrawn, not typed.
      if row is Some(r) && r.is_null(3) {
        reset_to_wait(tx, id, Measured(kind, key, r.int(4)))
      }
      // Told of, its slow calls are asked about no more: only the samples
      // that ended it, and those after, are evidence yet (docs/adr/0077).
      // One an earlier build told has no `told_ms`, but was offered after it
      // opened; one kept as told for another was offered as it opened.
      tx.execute(
        "UPDATE signals SET opened=NULL,offered=NULL,tally=NULL,observed=CASE WHEN kind='\{latency}' AND (json_extract(observed,'$.told_ms') IS NOT NULL OR offered>opened) THEN json_set(observed,'$.since_told',?) ELSE observed END WHERE id=? AND kind=? AND key=?",
        [Int(runs(kind).1), Text(id), Text(kind), Text(key)],
      )
    }
    None => ()
  }
}

///|
/// The one home of what turn `number`, due for `why`, told: its message has
/// been typed, or may have been, as when its runner was killed while typing.
/// All it carried is told; a measured episode is never told again, and a
/// question of the backlog is kept as told. What a told episode observed is
/// marked so, and outlives later ones not told (`last_told`). Only one that
/// `arrived`, not one that may have, tells a slowdown its delivery completes.
fn told(
  tx : @db.Tx,
  id : String,
  why : String,
  number : Int32,
  arrived~ : Bool = true,
) -> Unit raise {
  told_together(tx, id, number)
  told_moved(tx, id, number)
  told_requests(tx, id, number)
  told_turnings(tx, id, number)
  told_question(tx, id, why, number)
  told_stops(tx, id, why, number)
  if arrived {
    asked_slow(tx, id, why)
    told_gathered(tx, id, number)
  }
  prune_told(tx, id)
  guard measured_of(why) is Some((kind, key)) else { return }
  let at = @jobs.clock(tx)
  tx.execute(
    "UPDATE signals SET offered=?,observed=json_set(observed,'$.told_ms',?) WHERE id=? AND kind=? AND key=? AND opened IS NOT NULL",
    [Int64(at), Int64(at), Text(id), Text(kind), Text(key)],
  )
}

///|
/// The evidence that woke a turn due for `why`, as its stalls are counted:
/// `linked`, or the program whose installation, awaited as `told`, it said,
/// whatever its version. None when no evidence woke it.
fn stall_source(why : String, told : String?) -> String? {
  if why.has_prefix(linked_evidence_prefix) {
    Some("linked")
  } else if why.has_prefix(owner_update_prefix) || is_exploration(why) {
    None
  } else {
    told.bind(installed).map(i => installed_prefix + i.0)
  }
}

///|
/// A turn of exploring mandate `id` ended: one woken by new evidence,
/// `source` (`stall_source`), that moved nothing counts against that
/// evidence; one that moved the work, whatever woke it, ends every count.
/// The turn's own selection follows it.
fn turn_sampled(
  tx : @db.Tx,
  id : String,
  source : String?,
  moved : Bool,
) -> Unit raise {
  if moved {
    for
      r in tx.query("SELECT key FROM signals WHERE id=? AND kind=?", [
        Text(id),
        Text(stalled),
      ]) {
      sample(tx, id, stalled, r.text(0), 0L)
    }
  } else if source is Some(key) {
    sample(tx, id, stalled, key, 1L)
  }
}

///|
/// Keep the calls made since the last stage as samples of the exploring
/// mandates they served, then offer a lead an episode opened: each call's
/// time by its operation and answer size, and each exact call repeated
/// with the same answer in this stage (docs/adr/0026), and what this
/// stage's work cost (docs/adr/0040). Nothing is kept for any other
/// mandate, nor for a stage that made no call for one.
fn flush(store : @db.Store, meter : Meter) -> Unit {
  let calls = meter.calls.copy()
  meter.calls.clear()
  if calls.is_empty() {
    return
  }
  // A store that cannot be written now loses these samples, nothing else.
  (store.write(dry_run=false, tx => {
    let by_mandate : Map[String, Array[Call]] = Map([])
    for c in calls {
      match by_mandate.get(c.id) {
        Some(mine) => mine.push(c)
        None => by_mandate[c.id] = [c]
      }
    }
    for id, mine in by_mandate {
      if tx
        .query("SELECT 1 FROM enrollment WHERE id=? AND explore>0", [Text(id)])
        .is_empty() {
        continue
      }
      let by_work : Map[String, (String, Int64, Bool)] = Map([])
      for c in mine {
        if c.failed {
          continue
        }
        sample(tx, id, latency, "\{c.op}\{SIZED}\{size_class(c.answer)}B", c.ms)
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
      wasted(tx, id, mine)
      offer(tx, id)
    }
  })
  |> ignore) catch {
    _ => ()
  }
}

///|
/// The program a call's operation runs.
fn program_of(op : String) -> String {
  op.split(" ").next().map_or(op, s => s.to_owned())
}

///|
/// Keep what one stage's calls for mandate `id`, in order, cost, as samples
/// of waste (docs/adr/0040). Each operation that failed and answered
/// nothing in the stage, before other calls of its program that did, fell
/// back: its failed calls and time, and the calls that answered in its
/// place, its useful baseline. Each operation that answered, by its exact
/// works: its processes, failed ones among them, and its answer bytes, a
/// work. Neither keeps an argument or an answer.
fn wasted(tx : @db.Tx, id : String, mine : Array[Call]) -> Unit raise {
  // By operation that answered: its distinct works, processes and bytes.
  let answered : Map[String, (Map[String, Unit], Int64, Int64)] = Map([])
  for c in mine {
    if !c.failed {
      let (works, _, _) = answered.get(c.op).unwrap_or((Map([]), 0L, 0L))
      works[c.work] = ()
      answered[c.op] = (works, 0L, 0L)
    }
  }
  for c in mine {
    if answered.get(c.op) is Some((works, processes, bytes)) {
      answered[c.op] = (
        works,
        processes + 1L,
        bytes + @utf8.encode(c.answer).length().to_int64(),
      )
    }
  }
  let fell : Map[String, Map[String, Int64]] = Map([])
  let ops : Array[String] = []
  for i, c in mine {
    if !ops.contains(c.op) {
      ops.push(c.op)
    }
    guard c.failed && !answered.contains(c.op) else { continue }
    let program = program_of(c.op)
    let after = mine[i + 1:].filter(x => {
      !x.failed && x.op != c.op && program_of(x.op) == program
    })
    guard !after.is_empty() else { continue }
    let spent = fell.get(c.op).unwrap_or({})
    spent["failed"] = spent.get("failed").unwrap_or(0L) + 1L
    spent["failed_ms"] = spent.get("failed_ms").unwrap_or(0L) + c.ms
    spent["useful"] = spent.get("useful").unwrap_or(0L) +
      after.length().to_int64()
    spent["useful_ms"] = spent.get("useful_ms").unwrap_or(0L) +
      after.iter().fold(init=0L, (n, x) => n + x.ms)
    fell[c.op] = spent
  }
  // A fallback whose operation this stage left out, while its program
  // answered: the work done without the failed attempt.
  for
    r in tx.query(
      "SELECT key FROM signals WHERE id=? AND kind='\{fallback}' AND samples<>'[]'",
      [Text(id)],
    ) {
    let op = r.text(0)
    if !ops.contains(op) &&
      answered.keys().any(a => program_of(a) == program_of(op)) {
      ops.push(op)
    }
  }
  for op in ops {
    let spent = fell.get(op)
    sample(
      tx,
      id,
      fallback,
      op,
      spent.map_or(0L, s => s.get("failed").unwrap_or(0L)),
      cost=spent.unwrap_or({}),
    )
    guard answered.get(op) is Some((works, processes, bytes)) else { continue }
    let n = works.length().to_int64()
    sample(tx, id, costlier, "\{op} processes", processes * 100L / n, cost={
      "works": n,
      "processes": processes,
    })
    sample(tx, id, costlier, "\{op} bytes", bytes / n, cost={
      "works": n,
      "bytes": bytes,
    })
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
      Object(fields) => count_of(fields, name)
      _ => 0L
    }
  }
  let n = number("in_a_row")
  let op = operation_of(kind, key).unwrap_or(key)
  let spent = (name : String) => {
    match seen {
      { "cost": Object(fields), .. } => count_of(fields, name)
      _ => 0L
    }
  }
  let stages = spent("stages")
  let secs = (@jobs.clock(tx) - spent("since_ms")) / 1000L
  Some(
    if kind == fallback {
      let program = program_of(op)
      if zh {
        "\{stages} 轮里（\{secs} 秒）运行器的 `\{op}` 失败了 \{spent("failed")} 次，共 \{spent("failed_ms")} 毫秒，每次都改由别的 `\{program}` 调用答复：\{spent("useful")} 次、\{spent("useful_ms")} 毫秒，这是有用的基线。试一下：它失败一次后就不再试，只用那些调用，答复是否不变。"
      } else {
        "Over \{stages} rounds in \{secs} s the runner's `\{op}` failed \{spent("failed")} time(s), \{spent("failed_ms")} ms in all, and each time other `\{program}` calls answered in its place: \{spent("useful")} call(s), \{spent("useful_ms")} ms, the useful baseline. Test whether skipping `\{op}` once it has failed gives the same answers with those calls alone."
      }
    } else if kind == costlier && key.has_suffix(" bytes") {
      if zh {
        "\{stages} 轮里（\{secs} 秒）运行器的 `\{op}` 每件同样的工作答复约 \{number("median")} 字节，最初约 \{number("baseline")} 字节；共 \{spent("works")} 件、\{spent("bytes")} 字节，多出 \{spent("excess")} 字节。试一下：只读变化的部分，答复是否不变。"
      } else {
        "Over \{stages} rounds in \{secs} s the runner's `\{op}` answered about \{number("median")} bytes a work, against \{number("baseline")} at first for the same work: \{spent("bytes")} bytes for \{spent("works")} work(s), \{spent("excess")} more. Test whether reading only what changed gives the same answers."
      }
    } else if kind == costlier {
      let a_work = hundredths(number("median"))
      let at_first = hundredths(number("baseline"))
      if zh {
        "\{stages} 轮里（\{secs} 秒）运行器的 `\{op}` 每件同样的工作起 \{a_work} 个进程，最初 \{at_first} 个；共 \{spent("works")} 件、\{spent("processes")} 个进程，多出 \{spent("excess")} 个。试一下：每件只起 \{at_first} 个，答复是否不变。"
      } else {
        "Over \{stages} rounds in \{secs} s the runner's `\{op}` took \{a_work} processes a work, against \{at_first} at first for the same work: \{spent("processes")} processes for \{spent("works")} work(s), \{spent("excess")} more. Test whether \{at_first} a work gives the same answers."
      }
    } else if kind == latency {
      let (ms, before) = (number("median_ms"), number("baseline_ms"))
      let (en_sizes, zh_sizes) = sizes_said(key)
      if zh {
        "运行器为这个任务调用 `\{op}`，连续 \{n} 次耗时约 \{ms} 毫秒，最初 \{BASELINE} 次的中位数是 \{before} 毫秒（\{zh_sizes}）：查一下是什么让它变慢，包括工作本身有没有变。"
      } else {
        "The runner's `\{op}` calls for this mandate took about \{ms} ms \{n} times in a row, against \{before} ms, the median of the first \{BASELINE} (\{en_sizes}): find what made them slower, a change in the work itself included."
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
/// `n` hundredths, as a number with two decimals.
fn hundredths(n : Int64) -> String {
  let cents = (n % 100L).to_string()
  "\{n / 100L}.\{if cents.length() < 2 { "0" + cents } else { cents }}"
}

///|
/// Mandate `id`'s conditions, as status shows them: each one's samples,
/// baseline, open episode and whether it was told, and what its run cost;
/// a cost with nothing against it is left out. A latency's size class is
/// given in bytes, read from its key. The first 10.
fn signals_of(tx : @db.Tx, id : String) -> Array[Json] raise {
  tx
  .query(
    "SELECT kind,key,samples,base,opened,offered,episodes,observed,tally FROM signals WHERE id=? AND NOT (kind='\{costlier}' AND episodes=0 AND tally IS NULL) ORDER BY opened IS NULL,episodes DESC,kind,key LIMIT 10",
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
      let name = if r.text(0) == costlier { "baseline" } else { "baseline_ms" }
      json[name] = Json::number(r.int64(3).to_double())
    }
    if r.text(0) == latency && class_bytes(r.text(1)) is Some((least, most)) {
      json["answer_bytes"] = {
        "from": Json::number(least.to_double()),
        "to": Json::number(most.to_double()),
      }
    }
    if !r.is_null(7) {
      json["observed"] = @json.parse(r.text(7))
    }
    if !r.is_null(8) {
      json["cost"] = @json.parse(r.text(8))
    }
    Json::object(json)
  })
}
