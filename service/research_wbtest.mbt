///|
test "a public query carries nothing private: no path, key, address, private host, reference, long identifier, distinctive id or four words of the mandate's own" {
  let own = ["Validate the release across the three clients", "Cold start"]
  for
    canary in [
      ("grouping in /Users/felix/app/notify.rs", "a local path"),
      ("config ~/Library/app", "a local path"),
      (
        "token ghp_abcdefghijklmnopqrstuvwxyz0123 alerts", "something like a key or token",
      ),
      ("alerts for felix@example.com", "an address"),
      ("dashboard at localhost:8080", "a private host"),
      ("why fixes#12 regressed", "an issue or terminal reference"),
      ("rex block:4f2a output", "an issue or terminal reference"),
      ("run 9f86d081884c7d659a2feaa0 failed", "a long identifier"),
      ("history of release-2026 alerts", "the mandate's id"),
      ("how to validate the release across clients", "the mandate's own words"),
    ] {
    assert_eq(private_in(canary.0, "release-2026", own), Some(canary.1))
  }
  // Public concepts pass, the mandate's short words among them.
  for
    query in [
      "alert grouping burst", "notification batching latency", "cold start cache",
      "validate a release",
    ] {
    assert_eq(private_in(query, "release-2026", own), None)
  }
  // A plain id is a word like any other: only a distinctive one is its own.
  assert_eq(private_in("database index compaction", "index", []), None)
}

///|
async test "a mandate keeps at most 60 conclusions, superseded ones going first, a retried turn's once, and another mandate's apart" {
  @scratch.with_dir("research", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    let asked = (thread : String) => {
      question: "how others solved \{thread}",
      problem: thread,
      thread,
      decides: "",
      decides_zh: "",
      evidence: "",
      experiment: None,
    }
    let record : Json = { "decision": "rejected", "reason": "does not fit" }
    store.write(dry_run=false, tx => {
      // Thread "a" concluded 10 times, 9 of them superseded; 55 others.
      for turn in 1..<=10 {
        keep_conclusion(tx, "m", turn, asked("a"), record) |> ignore
      }
      // A retried answer of the same turn is kept once.
      keep_conclusion(tx, "m", 10, asked("a"), record) |> ignore
      for turn in 11..<=65 {
        keep_conclusion(tx, "m", turn, asked("t\{turn}"), record) |> ignore
      }
      keep_conclusion(tx, "other", 1, asked("a"), record) |> ignore
      let count = (sql : String) => tx.query(sql, [])[0].int(0)
      assert_eq(count("SELECT COUNT(*) FROM research WHERE id='m'"), 60)
      // Every thread's current conclusion is kept: 5 superseded went.
      assert_eq(
        count(
          "SELECT COUNT(*) FROM research WHERE id='m' AND superseded IS NULL",
        ),
        56,
      )
      assert_eq(count("SELECT COUNT(*) FROM research WHERE id='other'"), 1)
    })
    |> ignore
  })
}

///|
test "a source link may point at a public section, and carries nothing private, in its fragment or anywhere else" {
  let page = "https://v1-36.docs.kubernetes.io/docs/reference/using-api/api-concepts/"
  // The page and a section of it: the citation kept to the exact anchor.
  for url in [page, page + "#streaming-lists", page + "#Section_2.1"] {
    assert_eq(source_link(url, "release-2026"), None)
  }
  for
    canary in [
      ("ftp://example.org/alerts", "it is not an http(s) link"),
      ("https://example.org/alert grouping", "it is not an http(s) link"),
      ("https://example.org/" + "a".repeat(300), "it is not an http(s) link"),
      ("https://localhost:8080/alerts#grouping", "a private host"),
      ("https://felix@example.org/alerts", "an address"),
      (
        "https://example.org/search?q=ghp_abcdefghijklmnopqrstuvwxyz0123", "something like a key or token",
      ),
      (page + "#12", "an issue or terminal reference"),
      (page + "#thread-a", "an issue or terminal reference"),
      (page + "#block:4f2a", "a section anchor that is not one"),
      (page + "#lists#12", "a section anchor that is not one"),
      (page + "#", "a section anchor that is not one"),
      (page + "#/Users/felix/app", "a section anchor that is not one"),
      (page + "#9f86d081884c7d659a2feaa0", "a long identifier"),
      (page + "#release-2026", "the mandate's id"),
    ] {
    assert_eq(
      source_link(canary.0, "release-2026"),
      Some(canary.1),
      msg=canary.0,
    )
  }
}
