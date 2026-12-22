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
async test "the upgrade names exactly the jobs listed as running another build, though leases expire as status reads" {
  let store = migrated()
  defer store.close()
  // A lease expires every 1 ms for 5 s: whenever status reads, some
  // expire between its first read of a job and its last.
  store.write(dry_run=false, tx => {
    set_runner_jobs(
      tx,
      "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<5000) SELECT 'once' AS verb,'running' AS status,\{@jobs.clock(tx)}+i AS lease,'0.9.0' AS build FROM n",
    )
  })
  |> ignore
  let (jobs, upgrade) = store.read(tx => builds_json(tx, "1.0.0"))
  guard jobs is Array(jobs) else { fail("no jobs listed") }
  assert_eq(jobs.length(), 5000)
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
    let (jobs, upgrade) = store.read(tx => builds_json(tx, "1.0.0"))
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
    assert_true(builds_json(tx, "0.1.0").1 is Null)
    let (_, upgrade) = builds_json(tx, "0.2.0")
    assert_true(
      upgrade is { "why": String(why), "fix": String(_), .. } &&
      why.contains("turn 2 of `m`"),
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
