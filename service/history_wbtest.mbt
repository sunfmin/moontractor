///|
/// What each read of retained history touches in `history` and `attempts`,
/// as SQLite plans it on a migrated store: the plan, not a timing, so the
/// test is the same on any host (docs/adr/0005).
async fn touches(sql : String, params : Array[@moondb.Value]) -> Array[String] {
  @scratch.with_dir("plans", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    store.read(tx => {
      tx
      .query("EXPLAIN QUERY PLAN " + sql, params)
      .map(row => row.text(3))
      .filter(step => step.contains(" history") || step.contains(" attempts"))
    })
  })
}

///|
async test "status, pickup and list seek retained history instead of scanning it" {
  // One seek per mandate, never a group over every brief.
  assert_eq(touches(latest_briefs, []), [
    "SEARCH history USING INDEX latest", "SEARCH history USING INDEX latest (id>?)",
    "SEARCH history USING INDEX latest (id=?)",
  ])
  // An unfinished attempt is found among the unfinished alone.
  assert_eq(touches(enrolled, []), [
    "SEARCH history USING INDEX latest (id=?)", "SEARCH attempts USING COVERING INDEX unfinished (ended=? AND id=?)",
  ])
  // The last 20 by turn, a scan that stops at 20, and the unfinished.
  assert_eq(touches(recent, []), [
    "SEARCH attempts USING INDEX unfinished (ended=?)", "SCAN attempts", "SEARCH attempts USING INTEGER PRIMARY KEY (rowid=?)",
  ])
  // Exact totals over every attempt, from the index's entries alone.
  assert_eq(touches(tallies, [Int64(0L), Int64(0L)]), [
    "SCAN attempts USING COVERING INDEX tallied",
  ])
}
