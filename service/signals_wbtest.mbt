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
  let meter = Meter::new(target="m")
  for c in calls {
    note(
      "rex",
      c.split(" ").map(w => w.to_owned()).collect(),
      "",
      true,
      answer,
      10L,
      meter~,
    )
  }
  flush(store, meter)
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
    let m1 = Meter::new(target="m")
    note("rex", ["whoami"], "", true, "1", 10L, meter=m1)
    note("rex", ["whoami"], "", true, "2", 10L, meter=m1)
    flush(store, m1)
    // A failed call is no sample.
    let m2 = Meter::new(target="m")
    note("rex", ["whoami"], "", false, "", 10L, meter=m2)
    note("rex", ["whoami"], "", false, "", 10L, meter=m2)
    flush(store, m2)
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
    let m3 = Meter::new()
    note("rex", ["whoami"], "", true, "1", 10L, meter=m3)
    note("rex", ["whoami"], "", true, "1", 10L, meter=m3)
    flush(store, m3)
    let m4 = Meter::new(target="other")
    note("rex", ["whoami"], "", true, "1", 10L, meter=m4)
    note("rex", ["whoami"], "", true, "1", 10L, meter=m4)
    flush(store, m4)
    assert_eq(
      store.read(tx => {
        tx.query("SELECT COUNT(*) FROM signals WHERE id<>'m'", [])[0].int(0)
      }),
      0,
    )
  })
}

///|
async test "Meter::for_mandate isolates attribution and with_stage flushes even when body raises" {
  @scratch.with_dir("signals-meter", async fn(root) {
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
    let failed = try {
      with_stage(store, fn(meter) raise {
        let scoped = meter.for_mandate(Some("m"))
        let unattributed = scoped.for_mandate(None)
        note("rex", ["whoami"], "", true, "1", 10L, meter=unattributed)
        note("rex", ["whoami"], "", true, "1", 10L, meter=scoped)
        assert_eq(meter.calls.length(), 1)
        assert_eq(meter.calls[0].id, "m")
        fail("boom")
      })
      false
    } catch {
      _ => true
    }
    assert_true(failed)
    assert_eq(kept(store, latency).length(), 1)
  })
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
