///|
/// A store with the tables of jobs, in a directory of its own, which `body`
/// uses and the test then removes.
async fn with_jobs(body : async (@db.Store) -> Unit) -> Unit {
  @scratch.with_dir("jobs", async fn(root) {
    let store = @db.open("\{root}/jobs.db", migrations=[], tables~)
    defer store.close()
    body(store)
  })
}

///|
/// Runs the job's steps `1` to `n`, recording in `log` each one whose body
/// ran, and answers `{"steps": n}`.
async fn steps(job : Job, n : Int32, log : Array[Int32]) -> Json {
  for i in 1..<=n {
    job.step("\{i}", () => log.push(i))
  }
  { "steps": Json::number(n.to_double()) }
}

///|
/// The job `id`'s lease set past, as its runner killed would leave it.
fn expire(store : @db.Store, id : String) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute("UPDATE jobs SET lease_until = 0 WHERE id = ?", [Text(id)])
  })
  |> ignore
}

///|
async test "a job is answered at once, queued, and its runner finishes it with its events kept" {
  with_jobs(store => {
    let id = queue(store, { "command": "tick" })
    let queued = state(store, id)
    assert_eq(
      (queued.status, queued.command),
      ("queued", { "command": "tick" }),
    )
    let log = []
    let ran = run(store, None, pid=1, (job, command) => {
      assert_eq(command, { "command": "tick" })
      job.emit({ "step": 1 })
      steps(job, 2, log)
    })
    assert_eq((ran, log), ([id], [1, 2]))
    let done = state(store, id)
    assert_eq((done.status, done.answer), ("done", Some({ "steps": 2 })))
    assert_eq(events(store, id, 0L).0, [{ "step": 1 }])
    assert_eq(list(store).map(job => job.id), [id])
    assert_true(ToJson::to_json(done).stringify().contains("\"answer\":"))
  })
}

///|
async test "a job past its lease reads lost with no runner to notice and is taken on after its last step done" {
  with_jobs(store => {
    let id = queue(store, { "command": "tick" })
    guard claim(store, Some(id), 1, None) is Taken(_) else { fail("not taken") }
    let job = { store, id, }
    let log = []
    job.step("1", () => log.push(1))
    // The runner is killed in step 2, before it is checkpointed.
    job.step("2", () => fail("killed")) catch {
      _ => ()
    }
    assert_eq(state(store, id).status, "running")
    expire(store, id)
    assert_eq(state(store, id).status, "lost")
    assert_eq(requeue(store, id).status, "queued")
    let ran = run(store, None, pid=2, (job, _) => steps(job, 3, log))
    assert_eq((ran, log), ([id], [1, 2, 3]))
    assert_eq(state(store, id).status, "done")
    // A job that is not lost is not resumed.
    let refused = try {
      requeue(store, id) |> ignore
      false
    } catch {
      NotLost(status="done", ..) => true
      _ => false
    }
    assert_true(refused)
  })
}

///|
async test "a lease is beaten only by the runner that holds it" {
  with_jobs(store => {
    let id = queue(store, { "command": "tick" })
    guard claim(store, Some(id), 1, None) is Taken(_) else { fail("not taken") }
    expire(store, id)
    beat(store, id, 2)
    assert_eq(state(store, id).status, "lost")
    beat(store, id, 1)
    assert_eq(state(store, id).status, "running")
  })
}

///|
async test "a job lost in a step that cannot be repeated fails, saying which" {
  with_jobs(store => {
    let id = queue(store, { "command": "pay" })
    guard claim(store, Some(id), 1, None) is Taken(_) else { fail("not taken") }
    { store, id, }.step("pay", () => fail("killed"), repeatable=false) catch {
      _ => ()
    }
    expire(store, id)
    assert_eq(requeue_lost(store), [id])
    let paid = []
    run(store, None, pid=2, (job, _) => {
      job.step("pay", () => paid.push(1), repeatable=false)
      {}
    })
    |> ignore
    let failed = state(store, id)
    assert_eq(
      (failed.status, failed.why, paid),
      ("failed", Some("lost in the step `pay`, which cannot be repeated"), []),
    )
  })
}

///|
async test "a canceled job never runs queued, and stops at its next step running" {
  with_jobs(store => {
    let queued = queue(store, {})
    assert_eq(cancel(store, queued).status, "canceled")
    assert_eq(run(store, Some(queued), pid=1, (_, _) => {}), [])
    let id = queue(store, {})
    let log = []
    run(store, Some(id), pid=1, (job, _) => {
      job.step("1", () => {
        log.push(1)
        cancel(store, job.id) |> ignore
      })
      steps(job, 2, log)
    })
    |> ignore
    assert_eq((state(store, id).status, log), ("canceled", [1]))
    // An ended job is not canceled again, and no job is no job.
    assert_eq(cancel(store, queued).status, "canceled")
    let missing = try {
      state(store, "99") |> ignore
      false
    } catch {
      NoJob("99") => true
      _ => false
    }
    assert_true(missing)
  })
}

///|
async test "at most the configured number of jobs run at once; the rest stay queued" {
  with_jobs(store => {
    limit(store, 1)
    let first = queue(store, {})
    let second = queue(store, {})
    guard claim(store, Some(first), 1, None) is Taken(_) else {
      fail("not taken")
    }
    assert_eq(run(store, Some(second), pid=2, (_, _) => {}), [])
    assert_eq(state(store, second).status, "queued")
    // Raised while the first runs, the next claim takes the second.
    limit(store, 2)
    guard claim(store, None, 2, None) is Taken(_) else { fail("not taken") }
  })
}

///|
async test "the cores are probed only when they decide: a job waits, another runs and the config holds 0" {
  with_jobs(store => {
    limit(store, 0)
    // An empty queue, as a short job's runner sees it after, asks nothing.
    assert_true(claim(store, None, 1, None) is Nothing)
    let first = queue(store, {})
    let second = queue(store, {})
    let third = queue(store, {})
    // With none running, one may run whatever the cores.
    guard claim(store, Some(first), 1, None) is Taken(_) else {
      fail("not taken")
    }
    // With one running, half the cores decide, at least one.
    assert_true(claim(store, None, 2, None) is Probe)
    assert_true(claim(store, None, 2, Some(1)) is Nothing)
    assert_true(claim(store, None, 2, Some(3)) is Nothing)
    guard claim(store, None, 2, Some(4)) is Taken(id, _) else {
      fail("not taken")
    }
    assert_eq(id, second)
    assert_true(claim(store, None, 3, Some(4)) is Nothing)
    // A fixed limit decides alone, cores given or not.
    limit(store, 3)
    assert_true(claim(store, None, 3, Some(2)) is Taken(_))
    assert_eq(state(store, third).status, "running")
    assert_true(claim(store, None, 4, None) is Nothing)
    // Drained while others run, the queue asks nothing either.
    limit(store, 0)
    assert_true(claim(store, None, 4, None) is Nothing)
    // The probe answers the host's cores.
    assert_true(online_cores() >= 1)
  })
}

///|
async test "a job handed over is queued again for the runner its taker starts, and its runner takes no other job" {
  with_jobs(store => {
    let id = queue(store, { "command": "watch" })
    let other = queue(store, { "command": "tick" })
    let taken = []
    let ran = run(store, Some(id), pid=1, (job, _) => {
      job.hand_over(1, () => taken.push(state(store, id).status))
      {}
    })
    // Queued before its taker starts, never finished by the runner that
    // handed it over, and the next queued job left for another runner.
    assert_eq((ran, taken), ([id], ["queued"]))
    assert_eq(state(store, id).status, "queued")
    assert_eq(state(store, other).status, "queued")
    // The taker runs it from there.
    assert_eq(run(store, Some(id), pid=2, (_, _) => {}), [id, other])
    assert_eq(state(store, id).status, "done")
  })
}

///|
async test "a job no longer its runner's, canceled meanwhile, is not handed over: its taker is not started and it stays canceled" {
  with_jobs(store => {
    let id = queue(store, { "command": "watch" })
    let taken = []
    let ran = run(store, Some(id), pid=1, (job, _) => {
      cancel(store, id) |> ignore
      job.hand_over(1, () => taken.push(id))
      {}
    })
    assert_eq((ran, taken), ([id], []))
    assert_eq(state(store, id).status, "canceled")
  })
}

///|
/// Waits, 20 ms at a time and 5 s at most, until `ready` holds, failing
/// naming `what` if it never does.
async fn until(what : String, ready : async () -> Bool) -> Unit {
  for tries = 0; tries < 250; tries = tries + 1 {
    if ready() {
      return
    }
    @async.sleep(20)
  }
  fail("never: \{what}")
}

///|
async test "spawn returns once its runner is started, and the runner runs" {
  @scratch.with_dir("jobs", async fn(root) {
    let ran = "\{root}/ran"
    spawn("/bin/sh", ["-c", "touch \"$1\"", "runner", ran])
    until("the runner ran", async fn() { @fs.exists(ran) })
  })
}

///|
/// `n` jobs queued, `{"n": i}` each, behind `competitors` jobs another
/// runner runs: their ids, in order. The store's leases are longer than any
/// wait of a loaded host, as no one renews the competitors'.
fn contended(
  store : @db.Store,
  competitors : Int32,
  n : Int32,
) -> (Array[String], Array[String]) raise {
  store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE store_config SET value = 1000000000 WHERE key = 'job_lease_ms'",
      [],
    )
  })
  |> ignore
  let running = []
  for i in 0..<competitors {
    let id = queue(store, { "competitor": Json::number(i.to_double()) })
    guard claim(store, Some(id), 90 + i, Some(64)) is Taken(_) else {
      fail("not taken")
    }
    running.push(id)
  }
  let queued = []
  for i in 0..<n {
    queued.push(queue(store, { "n": Json::number(i.to_double()) }))
  }
  (running, queued)
}

///|
/// A reader of the online cores that answers `counts` in turn, its last
/// one after, and counts its readings in `read`.
fn reader(counts : Array[Int32], read : Ref[Int32]) -> () -> Int32 {
  () => {
    let i = read.val
    read.val += 1
    if i < counts.length() {
      counts[i]
    } else {
      counts[counts.length() - 1]
    }
  }
}

///|
async test "a drain behind a running job reads the cores afresh for each claim, and alone, fixed or empty reads none" {
  with_jobs(store => {
    limit(store, 0)
    let (_, queued) = contended(store, 1, 37)
    let read = Ref(0)
    let performed = []
    let ran = drain(
      store,
      None,
      1,
      (_, command) => {
        performed.push(command)
        { "ok": true }
      },
      reader([18], read),
    )
    // 37 claims the cores decided, one reading each; the empty queue after
    // asks nothing.
    assert_eq(read.val, 37)
    assert_eq(ran, queued)
    assert_eq(performed.length(), 37)
    for i, id in queued {
      assert_eq(performed[i], { "n": Json::number(i.to_double()) })
      let done = state(store, id)
      assert_eq((done.status, done.answer), ("done", Some({ "ok": true })))
    }
  })
  // Alone: one may run whatever the cores, and the next claim the same.
  with_jobs(store => {
    limit(store, 0)
    let (_, queued) = contended(store, 0, 5)
    let read = Ref(0)
    assert_eq(drain(store, None, 1, (_, _) => {}, reader([18], read)), queued)
    assert_eq(read.val, 0)
  })
  // A fixed limit decides alone.
  with_jobs(store => {
    limit(store, 4)
    let (_, queued) = contended(store, 1, 5)
    let read = Ref(0)
    assert_eq(drain(store, None, 1, (_, _) => {}, reader([18], read)), queued)
    assert_eq(read.val, 0)
  })
  // An empty queue behind a running job asks nothing.
  with_jobs(store => {
    limit(store, 0)
    contended(store, 1, 0) |> ignore
    let read = Ref(0)
    assert_eq(drain(store, None, 1, (_, _) => {}, reader([18], read)), [])
    assert_eq(read.val, 0)
  })
}

///|
async test "the next claim follows the cores as they change, and a count the host cannot give lets one run" {
  // 18 online, then 2: the first claim beside one running, then no more.
  with_jobs(store => {
    limit(store, 0)
    let (_, queued) = contended(store, 1, 3)
    let read = Ref(0)
    let ran = drain(store, None, 1, (_, _) => {}, reader([18, 2], read))
    assert_eq((ran, read.val), ([queued[0]], 2))
    assert_eq(state(store, queued[1]).status, "queued")
  })
  // Beside two running: 4 lets none more run, 6 one more.
  with_jobs(store => {
    limit(store, 0)
    let (_, queued) = contended(store, 2, 3)
    let read = Ref(0)
    assert_eq(drain(store, None, 1, (_, _) => {}, reader([4, 6], read)), [])
    assert_eq(read.val, 1)
    let ran = drain(store, None, 1, (_, _) => {}, reader([6], read))
    assert_eq((ran, read.val), (queued, 4))
    read.val = 0
    let more = queue(store, {})
    assert_eq(drain(store, None, 1, (_, _) => {}, reader([4], read)), [])
    assert_eq((read.val, state(store, more).status), (1, "queued"))
  })
  // A count of none or below: one may run, so none beside one running.
  with_jobs(store => {
    limit(store, 0)
    let (_, queued) = contended(store, 1, 1)
    for count in [0, -1, 1, -2147483648] {
      let read = Ref(0)
      assert_eq(drain(store, None, 1, (_, _) => {}, reader([count], read)), [])
      assert_eq(read.val, 1)
    }
    assert_eq(state(store, queued[0]).status, "queued")
  })
  // The host's own reading is a count of one or more.
  assert_true(online_cores() >= 1)
}

///|
async test "a limit changed while a drain runs decides its next claim" {
  with_jobs(store => {
    limit(store, 0)
    let (_, queued) = contended(store, 1, 6)
    let read = Ref(0)
    let ran = drain(
      store,
      None,
      1,
      (job, _) => {
        // Fixed at the second, automatic again at the fourth.
        if job.id == queued[1] {
          limit(store, 3)
        }
        if job.id == queued[3] {
          limit(store, 0)
        }
        if job.id == queued[4] {
          limit(store, 1)
        }
        {}
      },
      reader([18], read),
    )
    // Read for the first two and for the fifth; the sixth is held by the
    // limit of one beside the one running.
    assert_eq((ran, read.val), (queued[0:5].to_owned(), 3))
    assert_eq(state(store, queued[5]).status, "queued")
  })
}

///|
async test "a running job past its lease is taken on first, the drain behind it reading no cores" {
  with_jobs(store => {
    limit(store, 0)
    let (running, queued) = contended(store, 1, 3)
    expire(store, running[0])
    let read = Ref(0)
    let ran = drain(store, None, 1, (_, _) => {}, reader([2], read))
    assert_eq((ran, read.val), ([running[0], ..queued], 0))
  })
}

///|
async test "two drains racing behind a running job run each job once, in order" {
  with_jobs(store => {
    limit(store, 0)
    let (_, queued) = contended(store, 1, 37)
    let read = Ref(0)
    let performed = []
    let perform = async fn(job : Job, _) -> Json {
      performed.push(job.id)
      @async.sleep(1)
      {}
    }
    let ran = [[], []]
    @async.with_task_group(group => {
      for i in 0..<2 {
        group.spawn_bg(() => {
          ran[i] = drain(store, None, 1 + i, perform, reader([18], read))
        })
      }
    })
    assert_eq(performed, queued)
    assert_eq(ran[0].length() + ran[1].length(), 37)
    assert_eq(read.val, 37)
    for id in queued {
      assert_eq(state(store, id).status, "done")
    }
  })
}

///|
/// What `sql` touches of `jobs`, and what it sorts, as SQLite plans it on a
/// store of jobs: the plan, not a timing, so the test is the same on any
/// host (docs/adr/0005).
async fn touches(sql : String, params : Array[@moondb.Value]) -> Array[String] {
  let plan = []
  with_jobs(store => {
    plan.append(
      store.read(tx => {
        tx
        .query("EXPLAIN QUERY PLAN " + sql, params)
        .map(row => row.text(3))
        .filter(step => step.contains(" jobs") || step.contains("TEMP B-TREE"))
      }),
    )
  })
  plan
}

///|
async test "a claim and the active runner reach the live jobs by index, never the ended" {
  // The job to take: the one named by its key, else the oldest, unsorted.
  assert_eq(touches(named, [Int64(1L)]), [
    "SEARCH jobs USING INTEGER PRIMARY KEY (rowid=?)",
  ])
  assert_eq(touches(oldest, []), ["SCAN jobs USING INDEX jobs_live"])
  // Those running, counted among the live alone.
  assert_eq(touches(running_up_to, [Int(1)]), [
    "SCAN jobs USING INDEX jobs_live",
  ])
  // The jobs of one command that are queued or running.
  assert_eq(touches(live_of("NULL"), [Text("{}"), Int64(0L)]), [
    "SCAN jobs USING INDEX jobs_live",
  ])
  assert_eq(touches(running_of, [Text("{}"), Int64(0L)]), [
    "SCAN jobs USING INDEX jobs_live",
  ])
}

///|
/// Adds `n` jobs done, as a runner's history keeps them, and sets the
/// store's clock at 1000 ms.
fn ended(store : @db.Store, n : Int32) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute(
      "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < ?) " +
      "INSERT INTO jobs (command, status, answer) SELECT '{}', 'done', '{}' FROM n",
      [Int(n)],
    )
    tx.execute(
      "INSERT OR REPLACE INTO store_config VALUES ('job_clock_ms', 1000)",
      [],
    )
  })
  |> ignore
}

///|
/// Adds `n` jobs queued, `{"n": i}` each from 1, in one statement.
fn waiting(store : @db.Store, n : Int32) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute(
      "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < ?) " +
      "INSERT INTO jobs (command, status) SELECT json_object('n', i), 'queued' FROM n",
      [Int(n)],
    )
  })
  |> ignore
}

///|
/// The job `id`'s lease set at `until`, `None` for none.
fn leased(store : @db.Store, id : String, until : Int64?) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute("UPDATE jobs SET lease_until = ? WHERE id = ?", [
      match until {
        Some(until) => Int64(until)
        None => Null
      },
      Text(id),
    ])
  })
  |> ignore
}

///|
/// The id a claim took, or a failure.
fn took(claimed : Claim) -> String raise {
  guard claimed is Taken(id, _) else { fail("not taken") }
  id
}

///|
async test "behind ten thousand ended jobs a claim takes the live job it names, else the oldest, a lease lost only once past" {
  with_jobs(store => {
    ended(store, 10000)
    limit(store, 10)
    let ids = [queue(store, {}), queue(store, {}), queue(store, {})]
    let (a, b, c) = (ids[0], ids[1], ids[2])
    let d = queue(store, {})
    let e = queue(store, {})
    // The job named, when queued, before older ones.
    assert_eq(took(claim(store, Some(c), 1, None)), c)
    // Named running, ended or missing, the oldest queued.
    assert_eq(took(claim(store, Some(c), 2, None)), a)
    assert_eq(took(claim(store, Some("1"), 3, None)), b)
    assert_eq(took(claim(store, Some("999999"), 4, None)), d)
    // A lease at the clock still runs, one with none is never lost; one
    // past is taken on first, named or not.
    leased(store, a, Some(1000L))
    leased(store, b, None)
    leased(store, c, Some(999L))
    leased(store, d, Some(0L))
    assert_eq(took(claim(store, Some(d), 5, None)), d)
    assert_eq(took(claim(store, None, 6, None)), c)
    assert_eq(took(claim(store, None, 7, None)), e)
    assert_true(claim(store, None, 8, None) is Nothing)
    assert_eq(
      (state(store, a).status, state(store, b).status),
      ("running", "running"),
    )
    // The ended stay as they were.
    let kept = list(store).filter(job => job.status == "done")
    assert_eq(kept.length(), 10000)
    assert_eq(kept[0].answer, Some({}))
  })
}

///|
async test "behind ten thousand ended jobs the fixed and the default caps decide, and two drains share one free slot" {
  with_jobs(store => {
    ended(store, 10000)
    limit(store, 1)
    let (_, queued) = contended(store, 1, 4)
    assert_true(claim(store, None, 1, None) is Nothing)
    limit(store, 0)
    assert_true(claim(store, None, 1, None) is Probe)
    assert_true(claim(store, None, 1, Some(2)) is Nothing)
    // Half of four cores: one slot beside the job running, two drains on it.
    let busy = Ref(0)
    let most = Ref(0)
    let performed = []
    let perform = async fn(job : Job, _) -> Json {
      busy.val += 1
      most.val = if busy.val > most.val { busy.val } else { most.val }
      performed.push(job.id)
      @async.sleep(1)
      busy.val -= 1
      {}
    }
    let ran = [[], []]
    @async.with_task_group(group => {
      for i in 0..<2 {
        group.spawn_bg(() => {
          ran[i] = drain(store, None, 1 + i, perform, reader([4], Ref(0)))
        })
      }
    })
    assert_eq((performed, most.val), (queued, 1))
    assert_eq(ran[0].length() + ran[1].length(), 4)
  })
}

///|
async test "behind a running job, 37 or ten thousand queued, a claim takes the last it names, then the oldest in turn, and leaves the rest as they were" {
  for n in [37, 10000] {
    for cap in [0, 2] {
      with_jobs(store => {
        ended(store, 3)
        limit(store, cap)
        // The jobs' ids: three ended, one running, then the queued.
        let (running, _) = contended(store, 1, 0)
        waiting(store, n)
        let last = "\{4 + n}"
        let before = list(store)
        // No slot free: the job named waits like any other.
        limit(store, 1)
        assert_true(claim(store, Some(last), 1, None) is Nothing)
        assert_eq(list(store), before)
        limit(store, cap)
        let order = [last]
        for i in 0..<36 {
          order.push("\{5 + i}")
        }
        for i, id in order {
          // Each claim names the last, ended once it is done.
          assert_eq(took(claim(store, Some(last), 1, Some(4))), id)
          // The one slot is taken until its job ends.
          assert_true(claim(store, None, 2, Some(4)) is Nothing)
          if i == 1 {
            // Its runner gone, another takes it on by name, before older.
            expire(store, id)
            expire(store, running[0])
            assert_eq(took(claim(store, Some(id), 3, Some(4))), id)
            leased(store, running[0], None)
            finish(store, id, 3, "done", Some({}), None)
          } else {
            finish(store, id, 1, "done", Some({}), None)
          }
        }
        let after = list(store)
        assert_eq(after.length(), before.length())
        for i, job in after {
          if order.contains(job.id) {
            assert_eq((job.status, job.answer), ("done", Some({})))
          } else {
            assert_eq(job, before[i])
          }
        }
      })
    }
  }
  // Two drains name the last, one slot free: it, then the rest, each once.
  with_jobs(store => {
    limit(store, 0)
    let (_, queued) = contended(store, 1, 37)
    let performed = []
    let perform = async fn(job : Job, _) -> Json {
      performed.push(job.id)
      @async.sleep(1)
      {}
    }
    @async.with_task_group(group => {
      for i in 0..<2 {
        group.spawn_bg(() => {
          drain(store, Some(queued[36]), 1 + i, perform, reader([4], Ref(0)))
          |> ignore
        })
      }
    })
    assert_eq(performed, [queued[36], ..queued[0:36]])
  })
}

///|
/// Every column of every job, in order: what a refusal leaves as it was.
fn rows(store : @db.Store) -> Array[String] raise {
  store.read(tx => {
    tx
    .query(
      "SELECT json_array(id, command, status, runner, lease_until, answer, why) FROM jobs ORDER BY id",
      [],
    )
    .map(row => row.text(0))
  })
}

///|
/// Runs `body` while any read of the status of a job after `first` and
/// before `last` fails, by a view that hides the table on this connection:
/// so a claim that answers read none of them.
fn unread(
  store : @db.Store,
  first : Int32,
  last : Int32,
  body : () -> Unit raise,
) -> Unit raise {
  let set = (sql : String) => {
    store.write(dry_run=false, tx => tx.execute(sql, [])) |> ignore
  }
  set(
    "CREATE TEMP VIEW jobs AS SELECT id, command, CASE WHEN id > \{first} AND id < \{last} " +
    "THEN json('read ' || id) ELSE status END AS status, runner, lease_until, answer, why FROM main.jobs",
  )
  body()
  set("DROP VIEW temp.jobs")
}

///|
async test "a claim refused reads no job past the one that fills the cap, fixed or automatic, by name or oldest, and changes nothing" {
  for running in 1..<=2 {
    with_jobs(store => {
      contended(store, running, 0) |> ignore
      waiting(store, 40)
      let last = running + 40
      let before = rows(store)
      unread(store, running + 1, last, () => {
        for id in [None, Some("\{last}")] {
          limit(store, running)
          assert_true(claim(store, id, 1, None) is Nothing)
          limit(store, 0)
          assert_true(claim(store, id, 1, None) is Probe)
          assert_true(claim(store, id, 1, Some(running * 2)) is Nothing)
          // With a slot free it must read them all, which here fails.
          limit(store, running + 1)
          let read = try {
            claim(store, id, 1, None) |> ignore
            false
          } catch {
            _ => true
          }
          assert_true(read)
        }
      })
      assert_eq(rows(store), before)
    })
  }
}

///|
async test "a full cap frees its slot a millisecond past the lease, never without one, and follows the limit between claims" {
  with_jobs(store => {
    // The clock held at 1000 ms, behind one job ended.
    ended(store, 1)
    limit(store, 1)
    let (running, queued) = contended(store, 1, 3)
    for until in [Some(1000L), None] {
      leased(store, running[0], until)
      let before = rows(store)
      assert_true(claim(store, None, 1, None) is Nothing)
      assert_true(claim(store, Some(queued[2]), 1, None) is Nothing)
      assert_eq(rows(store), before)
    }
    leased(store, running[0], Some(999L))
    assert_eq(took(claim(store, None, 1, None)), running[0])
    assert_true(claim(store, None, 2, None) is Nothing)
    limit(store, 2)
    assert_eq(took(claim(store, None, 2, None)), queued[0])
    // Lowered below those running, none more until fewer run.
    limit(store, 1)
    assert_true(claim(store, None, 3, None) is Nothing)
    finish(store, running[0], 1, "done", None, None)
    assert_true(claim(store, None, 3, None) is Nothing)
    finish(store, queued[0], 2, "done", None, None)
    assert_eq(took(claim(store, None, 3, None)), queued[1])
  })
}

///|
async test "what changed while the cores were read decides the claim after: the limit, the job waiting, the lease" {
  // What another process does meanwhile, and the job then taken of the one
  // running and the two queued, on four cores.
  let meanwhile : Array[(String, (@db.Store) -> Unit raise, String?)] = [
    ("nothing", _ => (), Some("2")),
    ("limit lowered", store => limit(store, 1), None),
    ("limit fixed", store => limit(store, 2), Some("2")),
    ("canceled", store => cancel(store, "2") |> ignore, Some("3")),
    ("lost", store => expire(store, "1"), Some("1")),
    ("taken", store => took(claim(store, None, 2, Some(4))) |> ignore, None),
  ]
  for change in meanwhile {
    let (what, change, expected) = change
    with_jobs(store => {
      contended(store, 1, 2) |> ignore
      assert_true(claim(store, None, 1, None) is Probe)
      change(store)
      let taken = match claim(store, None, 1, Some(4)) {
        Taken(id, _) => Some(id)
        _ => None
      }
      assert_eq(taken, expected, msg=what)
    })
  }
}

///|
async test "a store made before the index has it from its next open, its jobs, leases and history as they were, nothing run again" {
  @scratch.with_dir("jobs", async fn(root) {
    let path = "\{root}/jobs.db"
    let old = @db.open(path, migrations=[], tables=tables_of)
    ended(old, 3)
    let running = queue(old, { "running": true })
    guard claim(old, Some(running), 90, Some(64)) is Taken(_) else {
      fail("not taken")
    }
    let waiting = queue(old, { "waiting": true })
    Job::{ store: old, id: running, }.emit({ "step": 1 })
    let before = list(old)
    let lease = old.read(tx => {
      tx.query("SELECT runner, lease_until FROM jobs WHERE id = ?", [
        Text(running),
      ])[0].int64(1)
    })
    old.close()
    for _ in 0..<2 {
      let store = @db.open(path, migrations=[], tables~)
      let (indexes, until) = store.read(tx => {
        (
          tx.query(
            "SELECT COUNT(*) FROM sqlite_master WHERE name = 'jobs_live'",
            [],
          )[0].int(0),
          tx.query("SELECT lease_until FROM jobs WHERE id = ?", [Text(running)])[0].int64(
            0,
          ),
        )
      })
      assert_eq((indexes, until), (1, lease))
      assert_eq(list(store), before)
      assert_eq(events(store, running, 0L).0, [{ "step": 1 }])
      assert_eq(state(store, waiting).status, "queued")
      store.close()
    }
  })
}
