///|
/// The build `stamp` leaves for the job `id` in `store`, if any.
fn stamped(store : @db.Store, id : String) -> String? raise {
  store.read(tx => {
    tx
    .query("SELECT build FROM runner_builds WHERE job=?", [Text(id)])
    .map(row => row.text(0))
    .get(0)
  })
}

///|
async test "a runner stamps its build only on a job it owns: one another process took over keeps that one's stamp" {
  @scratch.with_dir("stamp", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    let id = @jobs.queue(store, ToJson::to_json(@core.Request::Runner(Once)))
    let held_by = (pid : Int32) => {
      store.write(dry_run=false, tx => {
        tx.execute(
          "UPDATE jobs SET status='running', runner=?, lease_until=? WHERE id=?",
          [Int(pid), Int64(9223372036854775807L), Text(id)],
        )
      })
      |> ignore
    }
    // Taken over by another runner, which stamped its own build.
    held_by(@jobs.pid() + 1)
    store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO runner_builds(job,build) VALUES(?,?)", [
        Text(id),
        Text("9.9.9"),
      ])
    })
    |> ignore
    stamp(store, id, "1.0.0")
    assert_eq(stamped(store, id), Some("9.9.9"))
    // Held by this process: its build is the one driving the job.
    held_by(@jobs.pid())
    stamp(store, id, "1.0.0")
    assert_eq(stamped(store, id), Some("1.0.0"))
  })
}

///|
/// Drives a resident runner on a job this process holds, whose lease then
/// expires as over a host's sleep; then `end` stops it, as `job cancel` or
/// another runner's takeover does. Answers whether the runner still ran,
/// its job running, after the lease had expired, and what it answered once
/// ended.
async fn sleep_then(
  name : String,
  end : (@db.Store, String) -> Unit raise,
) -> (Bool, Json?) {
  let mut ran_on = false
  let mut answer = None
  @scratch.with_dir(name, async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    let id = @jobs.queue(store, ToJson::to_json(@core.Request::Runner(Start)))
    // A heartbeat far apart: none beats the lease over the sleep below.
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE store_config SET value=1000000000 WHERE key='job_lease_ms'",
        [],
      )
    })
    |> ignore
    @async.with_task_group(group => {
      group.spawn_bg(() => {
        @jobs.run(store, Some(id), pid=@jobs.pid(), (job, _) => {
          let ended = ToJson::to_json(
            drive(job, true, "\{root}/moontractor.db", "1.0.0"),
          )
          answer = Some(ended)
          ended
        })
        |> ignore
      })
      @async.sleep(500)
      // The host slept past the lease, this runner still its only holder.
      store.write(dry_run=false, tx => {
        tx.execute("UPDATE jobs SET lease_until=0 WHERE id=?", [Text(id)])
      })
      |> ignore
      @async.sleep(3000)
      ran_on = answer is None && @jobs.state(store, id).status == "running"
      end(store, id)
      for i = 0; i < 50 && answer is None; i = i + 1 {
        @async.sleep(100)
      }
      group.return_immediately()
    })
  })
  (ran_on, answer)
}

///|
async test "a resident runner whose lease expired as the host slept renews it and runs on, until canceled" {
  let (ran_on, answer) = sleep_then("sleep-cancel", (store, id) => {
    @jobs.cancel(store, id) |> ignore
  })
  assert_true(ran_on)
  assert_eq(answer, Some({ "runner": "stopped" }))
}

///|
async test "a resident runner whose lease expired as the host slept stops once another runner took its job over" {
  let (ran_on, answer) = sleep_then("sleep-takeover", (store, id) => {
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE jobs SET runner=?, lease_until=? WHERE id=?", [
        Int(@jobs.pid() + 1),
        Int64(9223372036854775807L),
        Text(id),
      ])
    })
    |> ignore
  })
  assert_true(ran_on)
  assert_eq(answer, Some({ "runner": "stopped" }))
}
