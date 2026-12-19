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
  @scratch.with_dir("service-wbtest", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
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
  })
}
