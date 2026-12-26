///|
/// Run `body` on a fresh store holding exploring mandate `m`, enrolled.
async fn with_explorer(body : (@db.Store) -> Unit raise) -> Unit {
  let store = migrated()
  defer store.close()
  store.write(dry_run=false, tx => {
    tx.execute(
      "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore) VALUES('m',NULL,NULL,1,'explore',0,1)",
      [],
    )
  })
  |> ignore
  body(store)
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
  let store = migrated()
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
}

///|
test "latency opens only on five slow samples in a row against a baseline, and an answer of another size class is other work" {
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
  // A bound no loaded host reaches: what they answer is judged, not how soon.
  let echoed = exec("/bin/cat", [], timeout_ms=60000, input="hello world")
  assert_true(
    echoed.map_or(false, r => {
      r.exit_code == 0 && r.stdout_text() == "hello world"
    }),
  )
  let failed = exec(
    "/bin/sh",
    ["-c", "echo err >&2; exit 3"],
    timeout_ms=60000,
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

///|
/// One stage of the runner for `m`: each call its words, whether it
/// answered and what, in order, then its flush.
fn staged(store : @db.Store, calls : Array[(String, Bool, String)]) -> Unit {
  let meter = Meter::new(target="m")
  for c in calls {
    let (line, ok, answer) = c
    let words : Array[String] = line.split(" ").map(w => w.to_owned()).collect()
    note(words[0], words[1:].to_owned(), "", ok, answer, 10L, meter~)
  }
  flush(store, meter)
}

///|
/// Mandate `m`'s rows of `kind`: key, whether open, whether told, episodes,
/// and what the episode observed.
fn waste(
  store : @db.Store,
  kind : String,
) -> Array[(String, Bool, Bool, Int32, Json)] raise {
  store.read(tx => {
    tx
    .query(
      "SELECT key,opened IS NOT NULL,offered IS NOT NULL,episodes,COALESCE(observed,'null') FROM signals WHERE id='m' AND kind=? AND (episodes>0 OR tally IS NOT NULL OR kind<>'costlier') ORDER BY key",
      [Text(kind)],
    )
    .map(r => {
      (
        r.text(0),
        r.int(1) == 1,
        r.int(2) == 1,
        r.int(3),
        @json.parse(r.text(4)),
      )
    })
  })
}

///|
/// The watch's calls for one origin in a pass: 0.1.36 asked Rex three
/// times; 0.1.37 asks `rex do` first, and on a Rex without it, the same
/// three after (docs/adr/0040).
let watch_calls : Array[(String, Bool, String)] = [
  ("rex whoami --json", true, "{\"host_id\":\"h\"}"),
  ("rex block inspect block:a --json", true, "{\"block\":{}}"),
  ("rex block call -s s -b block:a program_status {}", true, "{\"records\":[]}"),
]

///|
let failed_do : (String, Bool, String) = (
  "rex do -s s --json -e X --args {}", false, "Error: unknown command",
)

///|
async test "a failed rex do followed by the watch's three calls for ten stages, 40 calls against 30, is one fallback episode with its cost; the fix ends it" {
  with_explorer(store => {
    // 0.1.36: 30 calls in 10 stages, nothing wasted.
    for _ in 0..<10 {
      staged(store, watch_calls)
    }
    assert_eq(waste(store, fallback), [])
    assert_eq(waste(store, costlier), [])
    // A transient failure, then 0.1.37 on a Rex without `do`: 9 stages are
    // not yet sustained.
    staged(store, [failed_do, ..watch_calls])
    staged(store, [("rex do -s s --json -e X --args {}", true, "{}")])
    for _ in 0..<9 {
      staged(store, [failed_do, ..watch_calls])
    }
    assert_true(waste(store, fallback).iter().all(r => !r.1))
    staged(store, [failed_do, ..watch_calls])
    guard waste(store, fallback)
      is [("rex do", true, false, 1, { "cost": Object(cost), .. })] else {
      fail(Json::array(waste(store, fallback).map(r => r.4)).stringify())
    }
    assert_eq(count_of(cost, "stages"), 10L)
    assert_eq(count_of(cost, "failed"), 10L)
    assert_eq(count_of(cost, "useful"), 30L)
    // Status shows the open episode's running cost.
    let status = store.read(tx => signals_of(tx, "m"))
    assert_true(
      status
      .iter()
      .any(s => s is { "key": String("rex do"), "cost": Object(_), .. }),
      msg=Json::array(status).stringify(),
    )
    // Its question names the operation, the work, the totals, the useful
    // baseline and what to test; nothing it was given or answered.
    let said = store.read(tx => {
      measured_lead(tx, "m", measured_why(fallback, "rex do", 1), false)
    })
    guard said is Some(text) else { fail("no lead") }
    assert_true(
      text.contains("`rex do` failed 10 time(s)") &&
      text.contains("30 call(s)") &&
      text.contains("10 rounds") &&
      text.contains("Test whether skipping `rex do`") &&
      !text.contains("--args") &&
      !text.contains("unknown command"),
      msg=text,
    )
    // The fix leaves `rex do` out and asks the three: three such stages end it.
    for _ in 0..<3 {
      staged(store, watch_calls)
    }
    assert_eq(waste(store, fallback).map(r => (r.0, r.1, r.3)), [
      ("rex do", false, 1),
    ])
    // A failure with nothing answering after it is an outage, not waste,
    // and so is a retry that answered.
    for _ in 0..<12 {
      staged(store, [failed_do])
      staged(store, [
        ("rex whoami --json", false, ""),
        ("rex whoami --json", true, "{}"),
      ])
    }
    assert_eq(waste(store, fallback).map(r => (r.0, r.1, r.3)), [
      ("rex do", false, 1),
    ])
    // Nor is a failure followed only by another program's answer.
    for _ in 0..<12 {
      staged(store, [failed_do, ("tool --version", true, "tool 1.0.0")])
    }
    assert_eq(waste(store, fallback).map(r => (r.0, r.1, r.3)), [
      ("rex do", false, 1),
    ])
  })
}

///|
async test "a recurrence after recovery rearms once, an episode another open one names is kept as told, and nothing is kept for another mandate" {
  with_explorer(store => {
    let episode = () => {
      for _ in 0..<10 {
        staged(store, [failed_do, ..watch_calls])
      }
    }
    let recover = () => {
      for _ in 0..<3 {
        staged(store, watch_calls)
      }
    }
    episode()
    // Told, then the same episode across a restart (a new meter, the same
    // store): still the one, told once.
    store.write(dry_run=false, tx => {
      told(tx, "m", measured_why(fallback, "rex do", 1), 1)
    })
    |> ignore
    episode()
    assert_eq(waste(store, fallback).map(r => (r.1, r.2, r.3)), [
      (true, true, 1),
    ])
    recover()
    episode()
    assert_eq(waste(store, fallback).map(r => (r.1, r.2, r.3)), [
      (true, false, 2),
    ])
    recover()
    episode()
    assert_eq(waste(store, fallback).map(r => (r.1, r.2, r.3)), [
      (true, true, 3),
    ])
    // The same tool probe made twice a stage with the same answer: the
    // repeat says it; the costlier processes opening on the same operation
    // after it is kept as told.
    for _ in 0..<5 {
      staged(store, [("tool --version", true, "tool 1.0.0")])
    }
    for _ in 0..<5 {
      staged(store, [
        ("tool --version", true, "tool 1.0.0"),
        ("tool --version", true, "tool 1.0.0"),
      ])
    }
    assert_eq(kept(store, repeated), [("tool --version", true, 1)])
    assert_eq(
      waste(store, costlier)
      .filter(r => r.0 == "tool processes")
      .map(r => (r.1, r.2)),
      [(true, true)],
    )
    // Another mandate, not exploring: nothing.
    let other = Meter::new(target="other")
    for _ in 0..<12 {
      note("rex", ["do"], "", false, "", 10L, meter=other)
      note("rex", ["whoami"], "", true, "{}", 10L, meter=other)
    }
    flush(store, other)
    assert_eq(
      store.read(tx => {
        tx.query("SELECT COUNT(*) FROM signals WHERE id<>'m'", [])[0].int(0)
      }),
      0,
    )
  })
}

///|
async test "a factorium read whose answer grows for the same work is a costlier episode; more works of the same size are not" {
  with_explorer(store => {
    let issue = (n : Int32, bytes : Int32) => {
      ("factorium issue show app \{n}", true, "x".repeat(bytes))
    }
    // Proportionate throughput: from one issue to four of the same size,
    // read every stage.
    for _ in 0..<5 {
      staged(store, [issue(1, 300)])
    }
    for _ in 0..<10 {
      staged(store, [issue(1, 300), issue(2, 300), issue(3, 290), issue(4, 310)])
    }
    assert_eq(waste(store, costlier), [])
    // The same issue's answer grows by 400 bytes a stage, nothing material:
    // quiet below 2x and 1 KiB more, then 5 in a row past it open one.
    let mut grown = 300
    let mut opened_at = 0
    for k in 1..<=12 {
      grown += 400
      staged(store, [issue(1, grown)])
      if opened_at == 0 && waste(store, costlier).iter().any(r => r.1) {
        opened_at = k
      }
    }
    // 300 + 1024 is passed at 1500 bytes (stage 3); open at stage 7.
    assert_eq(opened_at, 7)
    guard waste(store, costlier)
      is [
        (
          "factorium issue show app bytes",
          true,
          false,
          1,
          { "baseline": Number(base, ..), "cost": Object(cost), .. },
        ),
      ] else {
      fail(Json::array(waste(store, costlier).map(r => r.4)).stringify())
    }
    assert_eq(base, 300.0)
    assert_eq(count_of(cost, "stages"), 5L)
    assert_eq(count_of(cost, "excess"), 10000L)
    let said = store.read(tx => {
      measured_lead(
        tx,
        "m",
        measured_why(costlier, "factorium issue show app bytes", 1),
        false,
      )
    })
    assert_true(
      said.map_or(false, t => {
        t.contains("`factorium issue show app` answered about") &&
        t.contains("against 300 at first") &&
        t.contains("Test whether reading only what changed")
      }),
      msg=said.unwrap_or("none"),
    )
  })
}

///|
/// One `rex do` for `m` in a stage of its own at clock `at` ms: `bytes`
/// answered after `ms`.
fn answered(
  store : @db.Store,
  at : Int64,
  bytes : Int32,
  ms : Int64,
) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute("INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',?)", [
      Int64(at),
    ])
  })
  |> ignore
  let meter = Meter::new(target="m")
  note("rex", ["do"], "", true, "s".repeat(bytes), ms, meter~)
  flush(store, meter)
}

///|
/// The slowdown lead of `m` on `key`, in English and in Chinese.
fn slowdown(store : @db.Store, key : String) -> (String, String) raise {
  store.read(tx => {
    let why = measured_why(latency, key, 1)
    (
      measured_lead(tx, "m", why, false).unwrap_or(""),
      measured_lead(tx, "m", why, true).unwrap_or(""),
    )
  })
}

///|
async test "a slowdown says the size class its calls shared, never equal sizes, and its evidence outlives recovery, a restart and a later episode not told; another class starts its own baseline" {
  for sizes in [(234, 234), (128, 255), (128, 256)] {
    @scratch.with_dir("slowdown", async fn(root) {
      let path = "\{root}/m.db"
      let open = () => @db.open(path, migrations=@core.migrations, tables~)
      let store = open()
      store.write(dry_run=false, tx => {
        tx.execute(
          "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore) VALUES('m',NULL,NULL,1,'explore',0,1)",
          [],
        )
      })
      |> ignore
      for ms in [54L, 50L, 60L, 54L, 58L] {
        answered(store, 1000L, sizes.0, ms)
      }
      for ms in [699L, 690L, 710L, 699L, 705L] {
        answered(store, 2000L, sizes.1, ms)
      }
      if sizes.1 == 256 {
        assert_eq(kept(store, latency), [
          ("rex do ~2^8B", false, 0),
          ("rex do ~2^9B", false, 0),
        ])
        store.close()
        return
      }
      let key = "rex do ~2^8B"
      assert_eq(kept(store, latency), [(key, true, 1)])
      let (en, zh) = slowdown(store, key)
      assert_true(
        en.contains("about 699 ms 5 times in a row, against 54 ms") &&
        en.contains("first 5") &&
        en.contains("128 to 255 bytes") &&
        !en.contains("same size:"),
        msg=en,
      )
      assert_true(
        zh.contains("连续 5 次耗时约 699 毫秒") &&
        zh.contains("最初 5 次") &&
        zh.contains("128 到 255 字节") &&
        !zh.contains("大小没变"),
        msg=zh,
      )
      store.write(dry_run=false, tx => {
        told(tx, "m", measured_why(latency, key, 1), 1)
      })
      |> ignore
      // Recovered, the window rolled past every slow call, and restarted.
      for _ in 0..<12 {
        answered(store, 3000L, sizes.1, 55L)
      }
      store.close()
      let store = open()
      defer store.close()
      guard store.read(tx => signals_of(tx, "m"))
        is [
          {
            "open": false,
            "answer_bytes": {
              "from": Number(128.0, ..),
              "to": Number(255.0, ..),
              ..
            },
            "observed": Object(seen),
            ..
          },
        ] else {
        fail(Json::array(store.read(tx => signals_of(tx, "m"))).stringify())
      }
      let evidence : Json = {
        "kind": "latency",
        "key": "rex do ~2^8B",
        "in_a_row": 5,
        "median_ms": 699,
        "baseline_ms": 54,
        "observed_ms": 2000,
        "samples_ms": [699, 690, 710, 699, 705],
        "told_ms": 2000,
      }
      assert_eq(Json::object(seen), evidence)
      // Two more episodes that recover untold keep the told one's evidence,
      // and it alone.
      for _ in 0..<2 {
        for _ in 0..<5 {
          answered(store, 4000L, sizes.1, 900L)
        }
        for _ in 0..<3 {
          answered(store, 5000L, sizes.1, 55L)
        }
      }
      guard store.read(tx => signals_of(tx, "m"))
        is [{ "episodes": Number(3.0, ..), "observed": Object(later), .. }] else {
        fail("no later episode")
      }
      assert_true(later.get("told_ms") is None)
      assert_eq(later.get("last_told"), Some(evidence))
    })
  }
}

///|
async test "a slowdown an earlier version recorded says only what it kept" {
  with_explorer(store => {
    let row = (key : String) => {
      store.write(dry_run=false, tx => {
        tx.execute(
          "INSERT INTO signals(id,kind,key,samples,base,opened,episodes,observed) VALUES('m','latency',?,'[900]',10,5,1,'{\"in_a_row\":5,\"median_ms\":900,\"baseline_ms\":10}')",
          [Text(key)],
        )
      })
      |> ignore
      slowdown(store, key)
    }
    let (en, zh) = row("rex do ~2^4B")
    assert_true(en.contains("8 to 15 bytes"), msg=en)
    assert_true(zh.contains("8 到 15 字节"), msg=zh)
    let (en, zh) = row("rex do")
    assert_true(en.contains("sizes were not kept"), msg=en)
    assert_true(zh.contains("没有记录答复大小"), msg=zh)
    // Neither a time nor durations are made up for it.
    assert_true(
      store
      .read(tx => signals_of(tx, "m"))
      .iter()
      .all(s => {
        s is { "observed": Object(o), .. } &&
        !o.contains("observed_ms") &&
        !o.contains("samples_ms")
      }),
    )
  })
}

///|
/// The slow-operation questions mandate `m`'s own evidence grounds.
fn slow_asked(store : @db.Store) -> Array[String] raise {
  store.read(tx => {
    grounded_questions(tx, waiting_brief("m"))
    .filter(c => c.problem.has_prefix("runner:slow:"))
    .map(c => c.question)
  })
}

///|
/// What a run of `rex do` calls gives mandate `m`: a stage a call, each
/// `1` of `calls` 717 ms and each `0` 80 ms, answered `answer`; the calls
/// at which an episode was told (typed as it opened, when `typed`), and
/// those after which a slow-operation question was grounded.
fn run_of(
  store : @db.Store,
  calls : String,
  typed~ : Bool = true,
  answer~ : String = "{}",
) -> (Array[Int32], Array[Int32]) raise {
  let alerts = []
  let asked = []
  for i, c in calls {
    let meter = Meter::new(target="m")
    let ms = if c == '1' { 717L } else { 80L }
    note("rex", ["do"], "", true, answer, ms, meter~)
    flush(store, meter)
    if typed {
      store.write(dry_run=false, tx => {
        for
          r in tx.query(
            "SELECT key,episodes FROM signals WHERE kind='latency' AND opened IS NOT NULL AND offered IS NULL",
            [],
          ) {
          alerts.push(i + 1)
          told(tx, "m", measured_why(latency, r.text(0), r.int(1)), 1)
        }
      })
      |> ignore
    }
    if !slow_asked(store).is_empty() {
      asked.push(i + 1)
    }
  }
  (alerts, asked)
}

///|
async test "a slowdown told once grounds no slow-operation question from the calls it was told of, once recovered; its samples stay, and a relapse is told as it opens" {
  for
    case in [
      ("0000000000000000", []),
      ("00000000011111000000000000", [14]),
      ("00000000011111100000000000", [14]),
      ("00000000011111111111111000000000000", [14]),
      ("0000000001111111111111111", [14]),
      ("0000000001111110000011111", [14, 25]),
    ] {
    let (calls, alerts) = case
    with_explorer(store => {
      assert_eq(run_of(store, calls), (alerts, []), msg=calls)
    })
  }
  // Told by a build that kept no `told_ms`, before an upgrade: the same.
  with_explorer(store => {
    run_of(store, "000000000111111") |> ignore
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE signals SET offered=opened+1,observed=json_remove(observed,'$.told_ms') WHERE kind='latency'",
        [],
      )
    })
    |> ignore
    assert_eq(run_of(store, "0000"), ([], []))
  })
  // Status keeps every sample, those told among them.
  with_explorer(store => {
    run_of(store, "000000000111111000") |> ignore
    guard store
      .read(tx => signals_of(tx, "m"))
      .iter()
      .find_first(s => s is { "kind": String("latency"), .. })
      is Some({ "samples": Array(samples), "open": False, "told": False, .. }) else {
      fail("no latency kept")
    }
    assert_eq(samples.length(), 10)
    assert_eq(samples.filter(s => s == Json::number(717.0)).length(), 6)
  })
}

///|
async test "calls no told slowdown covers still ground a slow-operation question: scattered ones, one recovered untold, later ones, another operation's or size's" {
  // No five in a row: none told, one question from the fourth slow of ten.
  with_explorer(store => {
    let (alerts, asked) = run_of(store, "0000000001110111")
    assert_eq((alerts, asked.is_empty()), ([], false))
  })
  // Recovered before anyone was told: its calls are evidence yet.
  with_explorer(store => {
    let (_, asked) = run_of(store, "000000000111111000", typed=false)
    assert_eq(asked, [18])
  })
  // Told and recovered, then slow again never five in a row: the calls
  // since the slowdown are asked about, as many as they are.
  with_explorer(store => {
    let (alerts, asked) = run_of(store, "0000000001111110001110111")
    assert_eq((alerts, asked), ([14], [24, 25]))
    assert_true(
      slow_asked(store)[0].contains("over its last 10 calls"),
      msg=slow_asked(store).join("\n"),
    )
  })
  // Another size of answer, kept as told while the first is open though
  // nobody was told of it: still asked about.
  with_explorer(store => {
    let large = "x".repeat(5000)
    run_of(store, "00000") |> ignore
    run_of(store, "00000", answer=large) |> ignore
    run_of(store, "11111") |> ignore
    let (alerts, asked) = run_of(store, "111111000", answer=large)
    assert_eq((alerts, asked), ([], [9]))
  })
}

///|
/// The slow-operation question grounded now is chosen for `m`, as a pass
/// selects it.
fn choose_slow(store : @db.Store) -> String raise {
  store.write(dry_run=false, tx => {
    guard grounded_questions(tx, waiting_brief("m")).filter(c => {
        c.problem.has_prefix("runner:slow:")
      })
      is [c, ..] else {
      fail("no slow-operation question")
    }
    let chosen : Map[String, Json] = Map([])
    c.rests(chosen)
    tx.execute("UPDATE enrollment SET chosen=? WHERE id='m'", [
      Text(Json::object(chosen).stringify()),
    ])
    chosen_why(c.question)
  }).0
}

///|
/// A slowdown told and recovered, then `before`, the question chosen,
/// `between`, the question typed (or, not `arrived`, maybe typed), and
/// `after`, answered `answer`: the calls of `after` an episode was told at.
fn asked_run(
  store : @db.Store,
  before : String,
  after : String,
  between~ : String = "",
  arrived~ : Bool = true,
  answer~ : String = "{}",
) -> Array[Int32] raise {
  assert_eq(run_of(store, "0000011111000" + before).0, [10])
  let why = choose_slow(store)
  assert_eq(run_of(store, between).0, [])
  store.write(dry_run=false, tx => told(tx, "m", why, 2, arrived~)) |> ignore
  run_of(store, after, answer~).0
}

///|
async test "a slowdown the delivery of the question about its calls completes is told by that question, its five calls and baseline kept, and one after recovery is told anew" {
  for
    case in [
      // The delivery's own check is the fifth slow call, then more.
      ("1111", "", "1", []),
      ("1111", "", "11", []),
      ("1111", "", "111111", []),
      // Asked of one of them, still pending through three more.
      ("111101", "111", "1", []),
      // The delivery's check fast, then one more slow.
      ("1111", "", "0", []),
      ("1111", "", "01", []),
      // Recovered, then five slow again: a recurrence.
      ("1111", "", "100011111", [9]),
      ("1111", "", "00011111", [8]),
    ] {
    let (before, between, after, alerts) = case
    with_explorer(store => {
      assert_eq(
        asked_run(store, before, after, between~),
        alerts,
        msg="\{before} \{between} \{after}",
      )
    })
  }
  with_explorer(store => {
    asked_run(store, "1111", "1000") |> ignore
    // Asked of already, though its evidence would now be another size.
    store.write(dry_run=false, tx => tx.execute("DELETE FROM backlog", []))
    |> ignore
    assert_eq(slow_asked(store), [])
    guard store
      .read(tx => signals_of(tx, "m"))
      .iter()
      .find_first(s => s is { "kind": String("latency"), .. })
      is Some(
        {
          "episodes": Number(2.0, ..),
          "baseline_ms": Number(80.0, ..),
          "observed": {
            "samples_ms": Array(seen),
            "baseline_ms": Number(80.0, ..),
            "told_ms": Number(_, ..),
            "last_told": Object(_),
            ..
          },
          ..
        },
      ) else {
      fail("the evidence is not kept")
    }
    assert_eq(seen, Array::make(5, Json::number(717.0)))
  })
}

///|
async test "a slow-operation question silences no slowdown it did not reach the origin about: one maybe never typed, one of later calls alone, one its delivery left unfinished, or another size of answer" {
  with_explorer(store => {
    assert_eq(asked_run(store, "1111", "1", arrived=false), [1])
  })
  // All four slow calls before the delivery came after it was chosen.
  with_explorer(store => {
    assert_eq(asked_run(store, "111101110", "1", between="1111"), [1])
  })
  with_explorer(store => assert_eq(asked_run(store, "11110111", "11"), [2]))
  with_explorer(store => {
    let large = "x".repeat(5000)
    run_of(store, "00000", answer=large) |> ignore
    assert_eq(asked_run(store, "1111", "11111000", answer=large), [5])
  })
}

///|
/// The slow-operation questions `m` is asked as four slow calls of `op`,
/// scattered and `ms` long, follow five healthy ones, each answered by
/// `bytes` bytes, and each question is typed as it is chosen.
fn slow_burst(
  store : @db.Store,
  bytes : Int32,
  ms~ : Int64 = 700L,
  op~ : String = "do",
) -> Array[String] raise {
  let asked = []
  for slow in "000001110111" {
    let meter = Meter::new(target="m")
    let took = if slow == '1' { ms } else { 40L }
    note("rex", [op], "", true, "x".repeat(bytes), took, meter~)
    flush(store, meter)
    store.write(dry_run=false, tx => {
      for c in untold(tx, waiting_brief("m"), slow_grounded(tx)) {
        asked.push(c.question)
        let chosen : Map[String, Json] = Map([])
        c.rests(chosen)
        tx.execute("UPDATE enrollment SET chosen=? WHERE id='m'", [
          Text(Json::object(chosen).stringify()),
        ])
        told(tx, "m", chosen_why(c.question), 2)
      }
    })
    |> ignore
  }
  asked
}

///|
/// The slow-operation questions `m`'s evidence grounds, told or not.
fn slow_grounded(tx : @db.Tx) -> Array[Candidate] raise {
  grounded_questions(tx, waiting_brief("m")).filter(c => {
    c.problem.has_prefix("runner:slow:")
  })
}

///|
async test "a slow operation is asked about once for each size class of its answers and each band of its median, saying the class in both languages" {
  for sizes in [(234, "128 to 255"), (383, "256 to 511")] {
    let (first, first_said) = sizes
    let (second, second_said) = if first == 234 {
      (383, "256 to 511")
    } else {
      (234, "128 to 255")
    }
    with_explorer(store => {
      let one = slow_burst(store, first)
      assert_eq(one.length(), 1)
      assert_true(one[0].contains("\{first_said} bytes"), msg=one[0])
      // The same class again, and another length within it: asked already.
      assert_eq(slow_burst(store, first), [])
      assert_eq(slow_burst(store, first - 54), [])
      let two = slow_burst(store, second)
      assert_eq(two.length(), 1)
      assert_true(two[0].contains("\{second_said} bytes"), msg=two[0])
      assert_eq(slow_burst(store, first), [])
      assert_eq(slow_burst(store, second), [])
    })
  }
}

///|
async test "a slow operation told of at one size is asked about again at another band of its median, and another operation for itself; in Chinese too the size class is said" {
  with_explorer(store => {
    assert_eq(slow_burst(store, 234).length(), 1)
    assert_eq(slow_burst(store, 234, ms=3000L).length(), 1)
    assert_eq(slow_burst(store, 234, op="ls").length(), 1)
    let said = store.read(tx => slow_grounded(tx).map(c => c.said))
    assert_true(
      said.length() == 2 &&
      said
      .iter()
      .all(s => {
        s is Some({ "zh": String(zh), .. }) && zh.contains("128 到 255 字节")
      }),
      msg=Json::array(said.map(s => s.unwrap_or(Json::null()))).stringify(),
    )
  })
}

///|
async test "a question, a lead or a measured one, whose delivery a killed runner left unsure is told, as one Rex never confirmed is" {
  let slow = "rex do\{SIZED}10B"
  for why in [lead_why("is status read twice"), measured_why(latency, slow, 1)] {
    for ended in ["killed", "unsure"] {
      with_explorer(store => {
        let left = store.write(dry_run=false, tx => {
            tx.execute(
              "INSERT INTO backlog(id,source,question,why,evidence,terms,value,cost,state,seen) VALUES('m','agent','is status read twice','','','',1,1,'open',0)",
              [],
            )
            tx.execute(
              "INSERT INTO signals(id,kind,key,samples,base,opened,episodes,observed) VALUES('m',?,?,'[]',1,1,1,'{}')",
              [Text(latency), Text(slow)],
            )
            tx.execute(
              "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome,wake) VALUES(1,'m',1,'999',999,'explore',0,0,'external',?)",
              [Text(why)],
            )
            if ended == "killed" {
              reconcile(tx)
            } else {
              told(tx, "m", why, 1, arrived=false)
            }
            let open = tx.query("SELECT 1 FROM backlog WHERE state='open'", [])
            let offered = tx.query(
              "SELECT 1 FROM signals WHERE offered IS NOT NULL",
              [],
            )
            (open.length(), offered.length())
          }).0
        let told = if lead_of(why) is Some(_) { (0, 0) } else { (1, 1) }
        assert_eq(left, told, msg="\{ended}: \{why}")
      })
    }
  }
}

///|
async test "a slowdown's question whose delivery a killed runner left unsure does not count the slowdown it completes as told" {
  let slow = "rex do\{SIZED}10B"
  with_explorer(store => {
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE enrollment SET chosen=json_object('said',json_object('asked_of',json_object('key',?,'since',1)))",
        [Text(slow)],
      )
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome,wake) VALUES(1,'m',1,'999',999,'explore',0,0,'external',?)",
        [Text(chosen_why("why is it slow"))],
      )
      reconcile(tx)
      // The delivery's own call is slow too.
      tx.execute(
        "UPDATE enrollment SET chosen=json_set(chosen,'$.said.asked_of.since',2)",
        [],
      )
      assert_false(asked_already(tx, "m", slow))
    })
    |> ignore
  })
}
