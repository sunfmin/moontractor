///|
/// The store's clock held at `ms`, as a simulation holds it.
fn hold(store : @db.Store, ms : Int64) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute(
      "INSERT OR REPLACE INTO store_config VALUES ('job_clock_ms', ?)",
      [Int64(ms)],
    )
  })
  |> ignore
}

///|
async test "a job's sleep under a held clock ends as its holder moves the clock, not by the wall clock" {
  with_jobs(store => {
    let job = { store, id: queue(store, { "command": "tick" }), }
    let mut at = 1000L
    hold(store, at)
    let slept = Ref(false)
    // Ten minutes of the held clock a move: the wall's never pass meanwhile.
    // A move before the sleep reads the clock is not counted, so the
    // holder moves it until the sleep ends, or a minute of the wall's has.
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        job.sleep(600000)
        slept.val = true
      })
      @async.with_timeout_opt(60000, () => {
        while !slept.val {
          at = at + 600000L
          hold(store, at)
          @async.sleep(10)
        }
      })
      |> ignore
    })
    assert_true(slept.val)
  })
}
