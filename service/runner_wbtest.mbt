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
  @scratch.with_dir("stamp", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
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
  })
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
async test "runner status, builds_json, reviews_json, sessions_json and reconcile handle stale jobs and held answers" {
  @scratch.with_dir("runner-status", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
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
  })
}
