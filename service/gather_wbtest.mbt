///|
async test "the runner next looks when what was gathered is due to be told, before a later check" {
  with_store(tx => {
    tx.execute("INSERT INTO store_config VALUES('job_clock_ms','3000000')", [])
    chosen_before(tx, "1000: " + commit_of("app#3"), 9000000L)
    tx.execute("UPDATE enrollment SET why='the agent''s check'", [])
    assert_eq(next_due(tx), Some(9000000L))
    gather(tx, "m", {
      link: "app#4",
      title: "Faster tables",
      state: "closed landed as abc",
    })
    assert_eq(next_due(tx), Some(3000000L + GATHER_MS))
  })
}
