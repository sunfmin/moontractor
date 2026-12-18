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
