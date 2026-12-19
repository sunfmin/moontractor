///|
/// Run `body` on a fresh store holding exploring mandate `m`, enrolled.
async fn with_explorer(body : (@db.Store) -> Unit raise) -> Unit {
  @scratch.with_dir("signals", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore) VALUES('m',NULL,NULL,1,'explore',0,1)",
        [],
      )
    })
    |> ignore
    body(store)
  })
}

///|
/// One stage of the runner for `m`: `calls` exact calls, each answered
/// `answer`, then its flush.
fn stage(
  store : @db.Store,
  calls : Array[String],
  answer~ : String = "{}",
) -> Unit {
  serve(Some("m"))
  for c in calls {
    note(
      "rex",
      c.split(" ").map(w => w.to_owned()).collect(),
      "",
      true,
      answer,
      10L,
    )
  }
  flush(store)
}

///|
/// Mandate `m`'s rows of `kind`: key, whether open, episodes.
fn kept(store : @db.Store, kind : String) -> Array[(String, Bool, Int32)] raise {
  store.read(tx => {
    tx
    .query(
      "SELECT key,opened IS NOT NULL,episodes FROM signals WHERE id='m' AND kind=? ORDER BY key",
      [Text(kind)],
    )
    .map(r => (r.text(0), r.int(1) == 1, r.int(2)))
  })
}

///|
async test "an exact call repeated with the same answer in three stages in a row opens one episode, three stages without end it" {
  with_explorer(store => {
    let twice = [
      "block call -s s -b b program_status {}", "block call -s s -b b program_status {}",
    ]
    // Distinct work, and the same call answered differently: none.
    stage(store, ["block inspect a --json", "block inspect b --json"])
    serve(Some("m"))
    note("rex", ["whoami"], "", true, "1", 10L)
    note("rex", ["whoami"], "", true, "2", 10L)
    flush(store)
    // A failed call is no sample.
    serve(Some("m"))
    note("rex", ["whoami"], "", false, "", 10L)
    note("rex", ["whoami"], "", false, "", 10L)
    flush(store)
    assert_eq(kept(store, repeated), [])
    // Twice, then a stage without, then three with: one episode.
    stage(store, twice)
    stage(store, twice)
    stage(store, ["block call -s s -b b program_status {}"])
    assert_true(kept(store, repeated).iter().all(r => !r.1))
    stage(store, twice)
    stage(store, twice)
    stage(store, twice)
    assert_eq(kept(store, repeated), [
      ("rex block call -s s -b b program_status {}", true, 1),
    ])
    // More of the same is the same episode; three clean stages end it.
    stage(store, twice)
    for _ in 0..<3 {
      stage(store, ["block call -s s -b b program_status {}"])
    }
    assert_eq(kept(store, repeated), [
      ("rex block call -s s -b b program_status {}", false, 1),
    ])
    // A call made for no mandate, or for one not exploring, is kept for none.
    serve(None)
    note("rex", ["whoami"], "", true, "1", 10L)
    note("rex", ["whoami"], "", true, "1", 10L)
    flush(store)
    serve(Some("other"))
    note("rex", ["whoami"], "", true, "1", 10L)
    note("rex", ["whoami"], "", true, "1", 10L)
    flush(store)
    assert_eq(
      store.read(tx => {
        tx.query("SELECT COUNT(*) FROM signals WHERE id<>'m'", [])[0].int(0)
      }),
      0,
    )
  })
}

///|
async test "with_serving restores the prior mandate even when its body raises" {
  let prior = serving.val
  serving.val = Some("outer")
  let failed = try {
    with_serving(Some("inner"), fn() -> Unit raise {
      assert_eq(serving.val, Some("inner"))
      fail("boom")
    })
    false
  } catch {
    _ => true
  }
  assert_true(failed)
  assert_eq(serving.val, Some("outer"))
  serving.val = prior
}

///|
test "latency opens only on five slow samples in a row against a baseline, and a changed answer size is other work" {
  let base = [10L, 12L, 11L, 9L, 10L]
  let slow = [700L, 700L, 700L, 700L]
  // No baseline: no judgement.
  assert_eq(judged(latency, [900L, 900L, 900L, 900L, 900L], None, false), None)
  // One outlier, four slow: none.
  assert_eq(
    judged(latency, [..base, 700L, 10L, ..slow], Some(10L), false),
    None,
  )
  // Slow but not 500 ms past a fast baseline: none.
  assert_eq(
    judged(latency, [..base, 400L, 400L, 400L, 400L, 400L], Some(10L), false),
    None,
  )
  assert_eq(
    judged(latency, [..base, ..slow, 700L], Some(10L), false),
    Some(true),
  )
  assert_eq(
    judged(latency, [..slow, 20L, 30L, 20L], Some(10L), true),
    Some(false),
  )
  assert_eq(judged(stalled, [1L, 1L], None, false), None)
  assert_eq(judged(stalled, [1L, 1L, 1L], None, false), Some(true))
  assert_eq(judged(stalled, [1L, 1L, 1L, 0L], None, true), Some(false))
  assert_true(size_class("{}") != size_class("x".repeat(5000)))
  assert_eq(
    operation("rex", [
      "-S", "unix:///a", "block", "call", "-s", "s", "-b", "b", "program_status",
      "{}",
    ]),
    "rex block call program_status",
  )
}

///|
async test "which finds executables on PATH and exec handles stdin, stderr and missing binaries" {
  assert_true(which("sh").map_or(false, p => p.has_suffix("/sh")))
  assert_true(which("moontractor-definitely-missing-bin-xyz") is None)
  let echoed = exec("/bin/cat", [], timeout_ms=2000, input="hello world")
  assert_true(
    echoed.map_or(false, r => {
      r.exit_code == 0 && r.stdout_text() == "hello world"
    }),
  )
  let failed = exec(
    "/bin/sh",
    ["-c", "echo err >&2; exit 3"],
    timeout_ms=2000,
    collect_stderr=true,
  )
  assert_true(
    failed.map_or(false, r => {
      r.exit_code == 3 && r.stderr_text().trim() == "err"
    }),
  )
  assert_true(
    exec("/moontractor-definitely-missing-bin-xyz", [], timeout_ms=500) is None,
  )
}
