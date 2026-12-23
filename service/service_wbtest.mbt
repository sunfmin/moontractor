///|
/// A migrated store of the test's own, in memory: its writes wait on no
/// disk, which would hold up every other test of the process. Only a store
/// opened by its path, or opened again, needs a file.
async fn migrated() -> @db.Store {
  @db.open(":memory:", migrations=@core.migrations, tables~)
}

///|
/// Runs `check` as a job of `store`, which ends an error it raises as a
/// failed job: raises that, so an assertion in `check` fails the test.
async fn in_job(store : @db.Store, check : async (@jobs.Job) -> Unit) -> Unit {
  let id = @jobs.queue(store, Json::object({}))
  @jobs.run(store, Some(id), pid=@jobs.pid(), (job, _) => {
    check(job)
    Json::null()
  })
  |> ignore
  let ended = @jobs.state(store, id)
  assert_eq(ended.status, "done", msg=ToJson::to_json(ended).stringify())
}

///|
/// The file of a store closed at version `known`, as the build of that
/// version left it, holding what `write` writes on the store in `from`
/// (a new one when empty): a test of upgrades makes it once and copies it,
/// so each of its stores runs only the steps it is about.
async fn image(
  known : Int32,
  from : Bytes,
  write : (@db.Tx) -> Unit raise,
) -> Bytes {
  @scratch.with_dir("image", async fn(root) {
    let db = "\{root}/moontractor.db"
    if from != b"" {
      @fs.write_binary(db, from)
    }
    let store = @db.open(db, migrations=@core.migrations[:known].to_owned())
    store.write(dry_run=false, write) |> ignore
    // Closed, its last connection leaves it whole in the one file.
    store.close()
    @fs.read_binary(db)
  })
}

///|
async test "service refused, ended and closed map every error and job state" {
  assert_true(
    refused(@jobs.NoJob("7"), "db") is Refused(faults=[{ code: NoJob, .. }], ..),
  )
  assert_true(
    refused(@jobs.NotLost(id="7", status="running"), "db")
    is Refused(faults=[{ code: NotLost, .. }], ..),
  )
  assert_true(
    refused(@db.Newer(version=9, known=1), "db")
    is Refused(faults=[{ code: StoreNewer, .. }], ..),
  )
  assert_true(
    refused(@db.Expired(since="1"), "db")
    is Refused(faults=[{ code: CursorExpired, .. }], ..),
  )
  assert_true(
    refused(@db.NotACursor("bad"), "db")
    is Refused(faults=[{ code: Usage, .. }], ..),
  )
  assert_true(
    refused(@db.Failed("io"), "db")
    is Refused(faults=[{ code: BadStore, .. }], ..),
  )
  assert_true(closed() is Refused(faults=[{ code: Closed, .. }], ..))
  let store = migrated()
  defer store.close()
  let id = @jobs.queue(store, Json::object({}))
  let done_ans = ToJson::to_json(@core.Answer::usage("u")).stringify()
  let set = (status : String, answer : String?, why : String?) => {
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE jobs SET status=?, answer=?, why=? WHERE id=?", [
        Text(status),
        answer.map_or(Null, a => Text(a)),
        why.map_or(Null, w => Text(w)),
        Text(id),
      ])
    })
    |> ignore
    @jobs.state(store, id)
  }
  assert_true(
    ended(set("done", Some(done_ans), None))
    is Some(Refused(faults=[{ code: Usage, .. }], ..)),
  )
  assert_true(
    ended(set("canceled", None, None))
    is Some(Refused(faults=[{ code: Canceled, .. }], ..)),
  )
  assert_true(
    ended(set("failed", None, Some("boom")))
    is Some(Refused(faults=[{ code: JobFailed, .. }], ..)),
  )
  assert_true(ended(set("lost", None, None)) is Some(JobState(..)))
  assert_true(ended(set("running", None, None)) is None)
}
