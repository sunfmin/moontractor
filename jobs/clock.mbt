///|
/// How often a wait under a held clock reads it again, in milliseconds.
const HELD_POLL : Int32 = 10

///|
/// The clock the store's config holds, `job_clock_ms`, when it holds one.
fn held(store : @db.Store) -> Int64? raise {
  store.read(held_in)
}

///|
fn held_in(tx : @db.Tx) -> Int64? raise {
  tx
  .query("SELECT value FROM store_config WHERE key = 'job_clock_ms'", [])
  .get(0)
  .map(row => row.int64(0))
}

///|
/// Waits `ms` milliseconds of the job's clock, the one its lease runs on:
/// the wall clock's, slept; or, while the store's config holds
/// `job_clock_ms`, until its holder has moved it `ms` past where it stood
/// when the wait began. A simulation that holds the clock so paces the
/// job's waits as it paces its lease: no wait ends before it moves the
/// clock, and none waits on the wall clock.
pub async fn Job::sleep(self : Job, ms : Int32) -> Unit {
  guard held(self.store) is Some(start) else {
    @async.sleep(ms)
    return
  }
  let due = start + ms.to_int64()
  while held(self.store) is Some(at) && at < due {
    @async.sleep(HELD_POLL)
  }
}

///|
/// Whether a simulation holds the store's clock: it then drives the store's
/// passes itself, and a runner started beside it would never see time pass.
pub fn simulated(tx : @db.Tx) -> Bool raise {
  held_in(tx) is Some(_)
}
