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
  let store = migrated()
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

///|
/// Sets the runner jobs `rows` yields, each its command's verb, status,
/// lease and recorded build, null for none, in the order of its ids.
fn set_runner_jobs(tx : @db.Tx, rows : String) -> Unit raise {
  tx.execute("CREATE TEMP TABLE made AS \{rows}", [])
  tx.execute(
    "INSERT INTO jobs(id,command,status,runner,lease_until) SELECT rowid,json_object('command','runner','verb',verb),status,1,lease FROM made",
    [],
  )
  tx.execute(
    "INSERT INTO runner_builds(job,build) SELECT rowid,build FROM made WHERE build IS NOT NULL",
    [],
  )
  tx.execute("DROP TABLE made", [])
}

///|
async test "the upgrade names exactly the jobs listed as running another build, and two of one deadline are listed alike, though leases expire as status reads" {
  let store = migrated()
  defer store.close()
  // A lease of each verb expires every 1 ms for 2.5 s, the watching
  // runner's the older job of every other two: whenever status reads, some
  // expire between its first read of a job and its last.
  store.write(dry_run=false, tx => {
    set_runner_jobs(
      tx,
      "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<5000) SELECT CASE WHEN i%4 IN (0,1) THEN 'start' ELSE 'once' END AS verb,'running' AS status,\{@jobs.clock(tx)}+(i+1)/2 AS lease,'0.9.0' AS build FROM n",
    )
  })
  |> ignore
  let (jobs, upgrade) = store.read(tx => {
    builds_json(tx, "1.0.0", @jobs.clock(tx))
  })
  guard jobs is Array(jobs) else { fail("no jobs listed") }
  assert_eq(jobs.length(), 5000)
  let states : Map[Int32, String] = Map([])
  for job in jobs {
    guard job is { "job": String(id), "status": String(status), .. } else {
      fail(job.stringify())
    }
    let deadline = (@string.parse_int(id) + 1) / 2
    assert_eq(states.get(deadline).unwrap_or(status), status)
    states[deadline] = status
  }
  let running = jobs.filter_map(job => {
    guard job is { "job": String(id), "status": "running", .. } else { None }
    Some("runner job \{id} runs moontractor 0.9.0")
  })
  let named = match upgrade {
    { "why": String(why), .. } =>
      why.split(", not this binary's").to_array()[0].to_owned()
    _ => ""
  }
  // Compared whole, but told by their counts: each is thousands long.
  assert_true(
    named == running.join("; "),
    msg="\{running.length()} listed running, \{named.split("; ").count()} named",
  )
}

///|
async test "one time decides every runner job's lease, though the clock moves between the reads of start and once" {
  // The deadlines of start and once, the clock at 1000 as the read begins.
  let cases : Array[(String, String, Array[String])] = [
    ("1000", "1000", ["running", "running"]),
    ("999", "999", ["lost", "lost"]),
    ("NULL", "NULL", ["running", "running"]),
    ("999", "1000", ["lost", "running"]),
    ("1000", "999", ["running", "lost"]),
  ]
  for reversed in [false, true] {
    for deadlines in cases {
      let (start, once, expected) = deadlines
      let store = migrated()
      defer store.close()
      let (listed, _) = store.write(dry_run=false, tx => {
        let at = (ms : Int32) => {
          tx.execute(
            "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',\{ms})",
            [],
          )
        }
        let of_start = "SELECT 'start' AS verb,'running' AS status,\{start} AS lease,NULL AS build"
        let of_once = "SELECT 'once' AS verb,'running' AS status,\{once} AS lease,NULL AS build"
        set_runner_jobs(
          tx,
          if reversed {
            "\{of_once} UNION ALL \{of_start}"
          } else {
            "\{of_start} UNION ALL \{of_once}"
          },
        )
        at(1000)
        runner_jobs(tx, @jobs.clock(tx), (tx, command, now) => {
          let jobs = @jobs.active(tx, command, now)
          at(1001)
          jobs
        })
      })
      assert_eq(listed.map(job => job.status), expected)
    }
  }
}

///|
async test "status lists each runner job's build and names the running ones of another, start first, then the held answers, and changes nothing" {
  @scratch.with_dir("status-builds", async fn(root) {
    let open = () => {
      @db.open("\{root}/moontractor.db", migrations=@core.migrations, tables~)
    }
    let store = open()
    store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO store_config VALUES('job_clock_ms',1000)", [])
      set_runner_jobs(
        tx,
        (
          #|SELECT 'once' AS verb,'running' AS status,1000 AS lease,'0.9.0' AS build
          #|UNION ALL SELECT 'start','running',2000,NULL
          #|UNION ALL SELECT 'once','running',999,'0.9.0'
          #|UNION ALL SELECT 'start','running',NULL,'2.0.0'
          #|UNION ALL SELECT 'once','running',2000,'1.0.0'
          #|UNION ALL SELECT 'start','queued',NULL,'0.9.0'
          #|UNION ALL SELECT 'once','queued',NULL,NULL
          #|UNION ALL SELECT 'start','done',NULL,'0.9.0'
        ),
      )
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(1,'b',1,'1',1,'act',0,0,'held'),(2,'c',1,'1',1,'act',0,0,'answered'),(3,'a',1,'1',1,'act',0,0,'held')",
        [],
      )
    })
    |> ignore
    let before = store.dump()
    let (jobs, upgrade) = store.read(tx => {
      builds_json(tx, "1.0.0", @jobs.clock(tx))
    })
    guard jobs is Array(jobs) else { fail("no jobs listed") }
    assert_eq(
      jobs.map(job => {
        guard job
          is { "job": String(id), "status": String(status), "build": build, .. } else {
          fail(job.stringify())
        }
        "\{id} \{status} \{build.stringify()}"
      }),
      [
        "2 running null", "4 running \"2.0.0\"", "6 queued \"0.9.0\"", "1 running \"0.9.0\"",
        "3 lost \"0.9.0\"", "5 running \"1.0.0\"", "7 queued null",
      ],
    )
    guard upgrade is { "why": String(why), "fix": String(_), .. } else {
      fail("no upgrade named")
    }
    assert_eq(
      why, "runner job 2 runs a build from before runners recorded theirs; runner job 4 runs moontractor 2.0.0; runner job 1 runs moontractor 0.9.0, not this binary's 1.0.0: its deliveries and await checks are that build's until it restarts; the answer to turn 1 of `b` waits for it; the answer to turn 3 of `a` waits for it",
    )
    store.close()
    let reopened = open()
    defer reopened.close()
    assert_eq(reopened.dump(), before)
  })
}

///|
async test "status reads the builds of its runner jobs in one statement of each list, however many wait, and no ended job's" {
  let store = migrated()
  defer store.close()
  let (listed, _) = store.write(dry_run=false, tx => {
    set_runner_jobs(
      tx, "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<400) SELECT CASE WHEN i%2=0 THEN 'start' ELSE 'once' END AS verb,CASE WHEN i<=200 THEN 'done' ELSE 'queued' END AS status,NULL AS lease,'0.9.0' AS build FROM n",
    )
    // Each statement draws one build of its own for every job it reads, and
    // fails at an ended job's.
    tx.execute(
      "CREATE TEMP VIEW runner_builds AS SELECT job,CASE WHEN job<=200 THEN json('read '||job) ELSE (SELECT hex(randomblob(16))) END AS build FROM main.runner_builds",
      [],
    )
    builds_json(tx, "1.0.0", @jobs.clock(tx)).0
  })
  guard listed is Array(jobs) else { fail("no jobs listed") }
  let drawn : Map[String, Unit] = Map([])
  for job in jobs {
    guard job is { "build": String(build), .. } else { fail(job.stringify()) }
    drawn[build] = ()
  }
  assert_eq((jobs.length(), drawn.length()), (200, 2))
}

///|
/// The jobs and the attempts `runner status` answers of `store`: each job's
/// id and status, each attempt's turn and outcome.
fn status_of(
  store : @db.Store,
) -> (Map[String, String], Map[Int32, String]) raise {
  let answer = store.read(tx => status(tx, "1.0.0"))
  guard ToJson::to_json(answer)
    is { "jobs": Array(jobs), "attempts": Array(attempts), .. } else {
    fail("no status")
  }
  let (states, outcomes) = (Map([]), Map([]))
  for job in jobs {
    guard job is { "job": String(id), "status": String(status), .. } else {
      fail(job.stringify())
    }
    states[id] = status
  }
  for attempt in attempts {
    guard attempt
      is { "turn": Number(turn, ..), "outcome": String(outcome), .. } else {
      fail(attempt.stringify())
    }
    outcomes[turn.to_int()] = outcome
  }
  (states, outcomes)
}

///|
async test "status tells an external attempt by the lease its job is listed by, though the clock crosses the deadline between any two of its reads" {
  let store = migrated()
  defer store.close()
  store.write(dry_run=false, tx => {
    set_runner_jobs(
      tx, "SELECT 'start' AS verb,'running' AS status,1000 AS lease,'0.9.0' AS build UNION ALL SELECT 'once','running',1000,'0.9.0'",
    )
    // 40 unfinished external attempts of each job, by its runner.
    tx.execute(
      "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<80) INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) SELECT i,'m',1,1+i%2,1,'act',0,0,'external' FROM n",
      [],
    )
    // Each statement that reads the clock finds it at the deadline or 1 ms
    // past it, drawn anew.
    tx.execute(
      "CREATE TEMP VIEW store_config AS SELECT key,value FROM main.store_config UNION ALL SELECT 'job_clock_ms',1000+(random()&1)",
      [],
    )
  })
  |> ignore
  for _ in 0..<8 {
    let (states, outcomes) = status_of(store)
    assert_eq((states.length(), outcomes.length()), (2, 80))
    for turn, outcome in outcomes {
      let expected = match states.get((1 + turn % 2).to_string()) {
        Some("running") => "external"
        _ => "uncertain"
      }
      assert_eq(outcome, expected, msg="turn \{turn}")
    }
  }
}

///|
async test "status tells an unfinished external attempt external only while its own runner's lease holds, for start and once, and writes nothing" {
  // The attempt's job and runner, the outcome stored; then the job's state
  // and the outcome told. The clock is at 1000, job 1 due then, 2 past.
  let cases = [
    ("1", 1, "external", "running", "external"),
    ("2", 1, "external", "lost", "uncertain"),
    ("1", 2, "external", "running", "uncertain"),
    ("99", 1, "external", "", "uncertain"),
    ("1", 1, "uncertain", "running", "uncertain"),
  ]
  for verb in ["start", "once"] {
    let store = migrated()
    defer store.close()
    store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO store_config VALUES('job_clock_ms',1000)", [])
      set_runner_jobs(
        tx,
        "SELECT '\{verb}' AS verb,'running' AS status,1000 AS lease,NULL AS build UNION ALL SELECT '\{verb}','running',999,NULL",
      )
      for i, c in cases {
        tx.execute(
          "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(?,'m',1,?,?,'act',0,0,?)",
          [Int(i + 1), Text(c.0), Int(c.1), Text(c.2)],
        )
      }
    })
    |> ignore
    let before = store.dump()
    let (states, outcomes) = status_of(store)
    assert_eq(store.dump(), before)
    for i, c in cases {
      assert_eq(
        (states.get(c.0).unwrap_or(""), outcomes.get(i + 1)),
        (c.3, Some(c.4)),
        msg="\{verb}, turn \{i + 1}",
      )
    }
  }
}

///|
async test "runner status, builds_json, reviews_json, sessions_json and reconcile handle stale jobs and held answers" {
  let store = migrated()
  defer store.close()
  let id = @jobs.queue(store, ToJson::to_json(@core.Request::Runner(Start)))
  let raw =
    #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c"],"order":"validate","priority":"normal","mode":"ongoing","status":"ready","next":"n","evidence":[],"rounds":0}
  store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE jobs SET status='running', runner=?, lease_until=? WHERE id=?",
      [Int(@jobs.pid()), Int64(9223372036854775807L), Text(id)],
    )
    tx.execute("INSERT INTO runner_builds(job,build) VALUES(?,?)", [
      Text(id),
      Text("0.1.0"),
    ])
    tx.execute(
      "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{}',?)",
      [Text(raw)],
    )
    tx.execute(
      "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore) VALUES('m',NULL,NULL,1,'act',0,2)",
      [],
    )
    tx.execute(
      "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,rules,shown) VALUES('m','unix:///s','h','s1','b1','codex','c1',0,'live',1,'shown')",
      [],
    )
    tx.execute(
      "INSERT INTO sessions(id,engine,account,session,dir,first_turn,ended,why,turns) VALUES('m','codex','acct','s-1','/d',1,10,'retired',2)",
      [],
    )
    tx.execute(
      "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome,origin,review_label,review_block,review_file,review_until) VALUES(1,'m',1,?,?,'review',0,0,'reviewing',1,'lbl','b-rev','/r',999)",
      [Text(id), Int(@jobs.pid())],
    )
    tx.execute(
      "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(2,'m',1,?,?,'act',0,0,'held')",
      [Text(id), Int(@jobs.pid())],
    )
    tx.execute(
      "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(3,'m',1,'999',999,'act',0,0,'external')",
      [],
    )
    tx.execute(
      "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(4,'m',1,'999',999,'act',0,0,'checking')",
      [],
    )
    // Matching build yields no upgrade warning; newer build names held turn.
    assert_true(builds_json(tx, "0.1.0", @jobs.clock(tx)).1 is Null)
    let (_, upgrade) = builds_json(tx, "0.2.0", @jobs.clock(tx))
    assert_true(
      upgrade is { "why": String(why), "fix": String(fix), .. } &&
      why.contains("turn 2 of `m`") &&
      fix.contains("on its own, within seconds"),
      msg=upgrade.stringify(),
    )
    assert_true(
      reviews_json(tx)
      is [{ "turn": 1, "block": "b-rev", "find": String(_), .. }],
    )
    assert_true(
      sessions_json(tx) is [{ "id": "m", "live": false, "turns": 2, .. }],
    )
    assert_true(status(tx, "0.2.0") is Handoff(..))
    // Reconcile marks dead external attempts uncertain and dead checking interrupted.
    reconcile(tx)
    assert_eq(
      tx.query("SELECT outcome FROM attempts WHERE turn=3", [])[0].text(0),
      "uncertain",
    )
    assert_eq(
      tx.query("SELECT outcome FROM attempts WHERE turn=4", [])[0].text(0),
      "interrupted",
    )
  })
  |> ignore
}

///|
/// A lease no test outlives.
let unending : Int64 = 9223372036854775807L

///|
/// A job of `verb` stored `running` for another process till `until`, or
/// queued when it is `None`, `build` recorded as driving it: its id.
fn runner_job(
  store : @db.Store,
  verb : @core.RunnerVerb,
  until : Int64?,
  build : String?,
) -> String raise {
  let id = @jobs.queue(store, ToJson::to_json(@core.Request::Runner(verb)))
  store.write(dry_run=false, tx => {
    if until is Some(until) {
      tx.execute(
        "UPDATE jobs SET status='running', runner=?, lease_until=? WHERE id=?",
        [Int(@jobs.pid() + 1), Int64(until), Text(id)],
      )
    }
    if build is Some(build) {
      tx.execute("INSERT INTO runner_builds(job,build) VALUES(?,?)", [
        Text(id),
        Text(build),
      ])
    }
  })
  |> ignore
  id
}

///|
/// A job of `runner once` this process runs, for `stamp` to stamp.
fn own_job(store : @db.Store) -> String raise {
  let id = runner_job(store, Once, Some(unending), None)
  store.write(dry_run=false, tx => {
    tx.execute("UPDATE jobs SET runner=? WHERE id=?", [
      Int(@jobs.pid()),
      Text(id),
    ])
  })
  |> ignore
  id
}

///|
/// Turn 1 of the mandate `m`, its answer held.
fn hold(store : @db.Store) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute(
      "INSERT OR REPLACE INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES(1,'m',1,'1',1,'act',0,0,'held')",
      [],
    )
  })
  |> ignore
}

///|
/// The outcome of turn 1.
fn held_outcome(store : @db.Store) -> String raise {
  store.read(tx => {
    tx.query("SELECT outcome FROM attempts WHERE turn=1", [])[0].text(0)
  })
}

///|
async test "a stamp with no answer held reads no other job" {
  let store = migrated()
  defer store.close()
  let own = own_job(store)
  runner_job(store, Start, Some(unending), Some("0.9.0")) |> ignore
  runner_job(store, Once, None, None) |> ignore
  // On this connection, reading the status of any job but its own fails.
  let set = (sql : String) => {
    store.write(dry_run=false, tx => tx.execute(sql, [])) |> ignore
  }
  set(
    "CREATE TEMP VIEW jobs AS SELECT id, command, CASE WHEN id <> \{own} THEN json('read ' || id) ELSE status END AS status, runner, lease_until, answer, why FROM main.jobs",
  )
  stamp(store, own, "1.0.0")
  assert_eq(stamped(store, own), Some("1.0.0"))
  // Held, it must read them, which here fails: nothing of it is kept.
  hold(store)
  let read = try {
    stamp(store, own, "2.0.0")
    false
  } catch {
    _ => true
  }
  assert_true(read)
  assert_eq(stamped(store, own), Some("1.0.0"))
  assert_eq(held_outcome(store), "held")
}

///|
async test "which builds are behind is told with no build of a queued or lost job read" {
  let store = migrated()
  defer store.close()
  let once = runner_job(store, Once, Some(unending), Some("0.9.0"))
  let same = runner_job(store, Once, Some(unending), Some("1.0.0"))
  let start = runner_job(store, Start, Some(unending), None)
  runner_job(store, Start, None, Some("0.8.0")) |> ignore
  runner_job(store, Once, None, Some("0.8.0")) |> ignore
  runner_job(store, Once, Some(0L), Some("0.8.0")) |> ignore
  store.write(dry_run=false, tx => {
    tx.execute(
      "CREATE TEMP VIEW runner_builds AS SELECT job, CASE WHEN job IN (\{once},\{same},\{start}) THEN build ELSE json('read ' || job) END AS build FROM main.runner_builds",
      [],
    )
    // The watching runner first, then the single passes.
    assert_eq(behind(tx, "1.0.0"), [
      "runner job \{start} runs a build from before runners recorded theirs",
      "runner job \{once} runs \{@core.binary} 0.9.0",
    ])
  })
  |> ignore
}

///|
async test "a stamp releases a held answer unless a running runner job is another build's or an unknown one's" {
  // The other job: its lease, `None` when queued, and its build.
  let others : Array[(String, Int64?, String?, String)] = [
    ("queued", None, None, "answered"),
    ("queued, handed over by an older build", None, Some("0.9.0"), "answered"),
    ("lost", Some(0L), Some("0.9.0"), "answered"),
    ("lost, unknown", Some(0L), None, "answered"),
    ("same build", Some(unending), Some("1.0.0"), "answered"),
    ("older", Some(unending), Some("0.9.0"), "held"),
    ("unknown", Some(unending), None, "held"),
  ]
  for verb in ([Start, Once] : Array[@core.RunnerVerb]) {
    for other in others {
      let (what, until, build, expected) = other
      let store = migrated()
      defer store.close()
      let id = runner_job(store, verb, until, build)
      // Compatible jobs beside it release nothing on its behalf.
      runner_job(store, Once, Some(unending), Some("1.0.0")) |> ignore
      let own = own_job(store)
      hold(store)
      stamp(store, own, "1.0.0")
      assert_eq(held_outcome(store), expected, msg=what)
      assert_eq(stamped(store, own), Some("1.0.0"))
      // Once that job ends, the next stamp releases it.
      @jobs.cancel(store, id) |> ignore
      stamp(store, own, "1.0.0")
      assert_eq(held_outcome(store), "answered", msg=what)
    }
  }
}
