///|
/// How many of a mandate's applied turns a recount reads at most, the
/// newest first.
const RECOUNTED : Int32 = 100

///|
/// An applied turn, as its row keeps it: what a recount judges it by.
priv struct Applied {
  turn : Int32
  outcome : String
  wake : String
  report : Json
  /// The await whose installation it told, and the version it told.
  told : (String, String)?
  /// The brief it was planned on, None when its row keeps none.
  brief : @core.Brief?
  /// The issues whose requests were open as it was delivered.
  requests : Json
}

///|
/// The await that wake `why` says came and the version it came with: what a
/// turn a build before 0.1.54 delivered keeps of its installation.
fn came_with(why : String) -> (String, String)? {
  guard came_of(why) is Some(named) &&
    why.split_once(" is installed (") is Some((_, seen)) else {
    return None
  }
  Some((named, seen.strip_suffix(")").unwrap_or(seen).to_owned()))
}

///|
/// The newest applied working turn of mandate `id` before turn `before`.
fn applied_before(tx : @db.Tx, id : String, before : Int32) -> Applied? raise {
  tx
  .query(
    "SELECT turn,outcome,COALESCE(wake,''),detail,json_extract(context,'$.installed.await'),json_extract(context,'$.installed.seen'),json_extract(context,'$.brief'),COALESCE(json_extract(context,'$.requests.issues'),'[]') FROM attempts WHERE id=? AND turn<? AND detail IS NOT NULL AND outcome IN ('unchanged','waiting','progress','verified') ORDER BY turn DESC LIMIT 1",
    [Text(id), Int(before)],
  )
  .get(0)
  .map(r => {
    turn: r.int(0),
    outcome: r.text(1),
    wake: r.text(2),
    report: @json.parse(r.text(3)),
    told: match opt_text(r, 4) {
      Some(named) => Some((named, r.text(5)))
      None => came_with(r.text(2))
    },
    brief: opt_text(r, 6).bind(text => Some(brief(text, 0L)) catch { _ => None }),
    requests: @json.parse(r.text(7)),
  })
}

///|
/// Whether this turn, applied after `previous`, moved its mandate's work,
/// as this build judges it (`Turn::apply`): an earlier one called a verified
/// installation unchanged (docs/adr/0067).
fn Applied::moved(
  self : Applied,
  tx : @db.Tx,
  previous : Applied?,
) -> Bool raise {
  if self.outcome != "unchanged" {
    return true
  }
  let json = self.report
  if json is { "unchanged": true, .. } || field(json, "failed") != "" {
    return false
  }
  if handled(json) is Ok(Some(issues)) &&
    self.requests is Array(open) &&
    issues.iter().any(i => open.contains(Json::string(i))) {
    return true
  }
  previous.map_or(true, p => field(p.report, "fact") != field(json, "fact")) &&
  self.brief is Some(b) &&
  verified_build(
    tx,
    b,
    self.turn,
    json,
    self.told,
    awaited_of(json, true).unwrap_or(None),
  )
}

///|
/// The stalls mandate `id`'s applied turns since its last progress show, by
/// `stall_source`, and those of them since it was last told of a stall:
/// none, when no applied turn told it.
fn stalls_since_progress(
  tx : @db.Tx,
  id : String,
) -> (Map[String, Int32], Map[String, Int32]) raise {
  let counts : Map[String, Int32] = Map([])
  let mut after_told : Map[String, Int32]? = None
  let mut at = applied_before(tx, id, 2147483647)
  for _ in 0..<RECOUNTED {
    guard at is Some(turn) else { break }
    let previous = applied_before(tx, id, turn.turn)
    if turn.moved(tx, previous) {
      break
    }
    if after_told is None &&
      measured_of(turn.wake) is Some((kind, _)) &&
      kind == stalled {
      after_told = Some(counts.copy())
    }
    // A turn whose row does not show what woke it counts for no source.
    if stall_source(turn.wake, turn.told.map(t => t.0)) is Some(key) {
      counts[key] = counts.get(key).unwrap_or(0) + 1
    }
    at = previous
  }
  (counts, after_told.unwrap_or(Map([])))
}

///|
/// Count mandate `id`'s stalls anew by what woke each turn, for a store an
/// earlier build counted by another key (docs/adr/0070). A count that
/// agrees is left as it is, and a mandate with none is given none. An
/// episode that no source's own count shows is ended, its untold lead
/// withdrawn; one a source shows is opened under it, as told when the
/// conversation was told of a stall once that source had stalled enough.
fn recount_stalls(tx : @db.Tx, id : String) -> Unit raise {
  let rows = tx.query(
    "SELECT key,samples,opened IS NOT NULL,offered IS NOT NULL,episodes FROM signals WHERE id=? AND kind=?",
    [Text(id), Text(stalled)],
  )
  if rows.is_empty() {
    return
  }
  let at = @jobs.clock(tx)
  let (counts, since_told) = stalls_since_progress(tx, id)
  let alerted = rows.iter().any(r => r.int(2) == 1 && r.int(3) == 1)
  let needed = runs(stalled).0
  let kept : Map[String, (Array[Int64], Bool, Bool, Int32)] = Map([])
  for r in rows {
    kept[r.text(0)] = (
      parse_int64_array(r.text(1)),
      r.int(2) == 1,
      r.int(3) == 1,
      r.int(4),
    )
  }
  for key in counts.keys() {
    if !kept.contains(key) {
      kept[key] = ([], false, false, 0)
    }
  }
  for key, row in kept {
    let (samples, open, offered, episodes) = row
    let n = counts.get(key).unwrap_or(0).min(KEPT)
    let earlier = samples.copy()
    while earlier.last() is Some(1L) {
      earlier.pop() |> ignore
    }
    if samples.length() - earlier.length() == n {
      continue
    }
    let anew = [..earlier, ..Array::make(n, 1L)]
    let anew = anew[(anew.length() - KEPT).max(0):].to_owned()
    if anew.is_empty() && episodes == 0 {
      tx.execute("DELETE FROM signals WHERE id=? AND kind=? AND key=?", [
        Text(id),
        Text(stalled),
        Text(key),
      ])
      continue
    }
    tx.execute(
      (
        #|INSERT INTO signals(id,kind,key,samples,episodes) VALUES(?,?,?,?,0)
        #|ON CONFLICT(id,kind,key) DO UPDATE SET samples=excluded.samples
      ),
      [
        Text(id),
        Text(stalled),
        Text(key),
        Text(
          Json::array(anew.map(v => Json::number(v.to_double()))).stringify(),
        ),
      ],
    )
    if n >= needed && !open {
      let told = alerted && n - since_told.get(key).unwrap_or(0) >= needed
      tx.execute(
        "UPDATE signals SET opened=?,offered=?,episodes=episodes+1,observed=? WHERE id=? AND kind=? AND key=?",
        [
          Int64(at),
          if told {
            Int64(at)
          } else {
            Null
          },
          Text(observation(stalled, key, anew, None, None).stringify()),
          Text(id),
          Text(stalled),
          Text(key),
        ],
      )
    } else if n < needed && open {
      if !offered {
        reset_to_wait(tx, id, Measured(stalled, key, episodes))
      }
      tx.execute(
        "UPDATE signals SET opened=NULL,offered=NULL WHERE id=? AND kind=? AND key=?",
        [Text(id), Text(stalled), Text(key)],
      )
    }
  }
}

///|
/// Before a pass applies or tells anything: count once the stalls of each
/// mandate an earlier build left (docs/adr/0070). Every other pass reads
/// one empty table.
fn recount(store : @db.Store) -> Unit raise {
  if store.read(tx => tx.query("SELECT 1 FROM recounts LIMIT 1", []).is_empty()) {
    return
  }
  store.write(dry_run=false, tx => {
    for r in tx.query("SELECT id FROM recounts", []) {
      recount_stalls(tx, r.text(0))
    }
    tx.execute("DELETE FROM recounts", [])
  })
  |> ignore
}
