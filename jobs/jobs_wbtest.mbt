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
/// runner runs under a lease not yet past: their ids, in order.
fn contended(
  store : @db.Store,
  competitors : Int32,
  n : Int32,
) -> (Array[String], Array[String]) raise {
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
