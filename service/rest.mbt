///|
/// How long a runner goes on with nothing left to follow before it ends by
/// itself, in milliseconds (docs/adr/0084).
const REST_AFTER_MS : Int64 = 10000L

///|
/// How long after a mandate ended its morning digest is still owed: until
/// the next noon there is, a day and three hours later at most.
const LAST_DIGEST_S : Int64 = 97200L

///|
/// The name, in the store's config, of the mark a runner leaves as it ends
/// by itself: the next work starts another. `runner stop` leaves none.
let rested : String = "runner_rested"

///|
/// The outcomes of a turn or review a runner has yet to settle itself.
let settling : String = "'checking','external','answered','held','reviewing'"

///|
/// Whether a runner has something to do or to wait for in this store, due
/// or not: an enrolled mandate not ended whose origin is bound, a turn or
/// review not settled, a notice not received, or a morning digest asked
/// for. A parked mandate is none, nor a source followed for no enrolled
/// mandate, nor a turn or write only its owner can settle.
fn work_left(tx : @db.Tx) -> Bool raise {
  if !tx
    .query(
      (
        $|SELECT 1 FROM attempts WHERE ended IS NULL AND outcome IN (\{settling})
        $|UNION ALL SELECT 1 FROM submissions WHERE status IN ('prepared','queued') LIMIT 1
      ),
      [],
    )
    .is_empty() {
    return true
  }
  let at = now(tx)
  tx
  .query(
    "SELECT e.id FROM enrollment e JOIN origins o ON o.id=e.id AND o.ended IS NULL",
    [],
  )
  .iter()
  .any(r => latest(tx, r.text(0), at) is Some(b) && !b.ended()) ||
  tx
  .query(
    "SELECT id,(SELECT MAX(at) FROM history WHERE id=following.id) FROM following WHERE digest=1",
    [],
  )
  .iter()
  .any(r => {
    latest(tx, r.text(0), at) is Some(b) &&
    (!b.ended() || at - r.int64(1) < LAST_DIGEST_S)
  })
}

///|
/// Whether some tracker write is kept unsent, or its reply unread, by a
/// runner that is gone.
fn writes_open(tx : @db.Tx) -> Bool raise {
  !tx
  .query(
    "SELECT 1 FROM actions WHERE status IN ('prepared','sending') LIMIT 1",
    [],
  )
  .is_empty()
}

///|
/// A watching runner's rest: since when it has found nothing left to do.
priv struct Rest {
  mut since : Int64?
}

///|
/// Looks once whether any work is left. With none for `REST_AFTER_MS`,
/// settles what tracker writes a dead runner left, then ends `job` in the
/// one write that finds no work again: work kept before it holds this
/// runner, and work kept after it finds the job ended and starts another
/// (`wake_watcher`). Answers the job's answer once ended.
async fn Rest::look(self : Rest, job : @jobs.Job) -> @core.Answer? {
  let (at, left) = job.store.read(tx => (@jobs.clock(tx), work_left(tx)))
  if left {
    self.since = None
    return None
  }
  guard self.since is Some(since) else {
    self.since = Some(at)
    return None
  }
  guard at - since >= REST_AFTER_MS else { return None }
  if job.store.read(writes_open) {
    settle(job)
  }
  let answer = handoff({
    "runner": "ended",
    "why": "nothing is left to follow: the next enable or bind starts a runner again",
  })
  let ended = job.retire(@jobs.pid(), ToJson::to_json(answer), tx => {
    guard !work_left(tx) && !writes_open(tx) else { return false }
    tx.execute("INSERT OR REPLACE INTO store_config VALUES(?,1)", [Text(rested)])
    true
  })
  if ended {
    Some(answer)
  } else {
    None
  }
}

///|
/// Forgets that a runner ended by itself: one runs again, or its owner
/// stopped them.
fn unrest(tx : @db.Tx) -> Unit raise {
  tx.execute("DELETE FROM store_config WHERE key=?", [Text(rested)])
}

///|
/// Whether the last runner ended by itself and there is work again.
fn missed(tx : @db.Tx) -> Bool raise {
  !tx.query("SELECT 1 FROM store_config WHERE key=?", [Text(rested)]).is_empty() &&
  work_left(tx)
}

///|
/// Starts a watcher when `wanted` says one is and none runs: the job is
/// queued in the write that finds none, so of several commands at once one
/// queues it. A queued one, its process perhaps lost, gets another.
async fn ensure_watcher(
  store : @db.Store,
  db : String,
  wanted : (@db.Tx) -> Bool raise,
) -> Unit {
  guard store.read(wanted) else { return }
  let job = store.write(dry_run=false, tx => {
      guard wanted(tx) else { return None }
      unrest(tx)
      match watcher(tx) {
        Some(job) if job.status == "running" => None
        Some(job) => Some(job.id)
        None =>
          Some(@jobs.enqueue(tx, ToJson::to_json(@core.Request::Runner(Start))))
      }
    }).0
  if job is Some(job) {
    spawn(job, db)
  }
}

///|
/// After a command that may have made work: a runner that ended by itself
/// is started again, as if it had never ended (docs/adr/0084).
async fn wake_watcher(store : @db.Store, db : String) -> Unit {
  ensure_watcher(store, db, missed)
}
