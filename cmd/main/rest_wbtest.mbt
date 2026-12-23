///|
/// The enrolled mandates `cases`, each created in its block's conversation,
/// its first turn answered with a wait nothing ends: nothing is due.
async fn Trial::waiting_in(
  self : Trial,
  cases : Array[(String, String, String)],
) -> Unit {
  for case in cases {
    let (id, block, thread) = case
    self.conversation(block, thread)
    let env = self.in_rex(block, thread)
    self.create_in(env, id) |> ignore
    self.once("delivered") |> ignore
    self.reply_to(env, id, self.queued(thread)[0], {
      "fact": "f",
      "next": "await",
      "status": "waiting",
    })
    |> ignore
    self.once("waiting") |> ignore
  }
}

///|
/// Until `done`, said as `what`, looked at every 20 ms.
async fn soon(what : String, done : async () -> Bool) -> Unit {
  until(what, done, async fn() { @async.sleep(20) })
}

///|
/// Waits for two whole looks of the watching runner from now, at a clock
/// that stands: block:b's, asked at each, is the count.
async fn Trial::looked(self : Trial) -> Unit {
  let path = self.db + ".rex-calls"
  let count = async fn() {
    if @fs.exists(path) {
      @fs.read_text(path).split("\n").filter(l => l.contains("block:b")).count()
    } else {
      0
    }
  }
  let before = count()
  soon("two looks", async fn() { count() >= before + 2 })
}

///|
/// The state of mandate `id`'s newest origin.
async fn Trial::origin_state(self : Trial, id : String) -> String {
  guard self.runner(["status"]) is { "origins": Array(all), .. } else {
    fail("no origins")
  }
  for o in all {
    if o is { "id": String(of), "state": String(state), .. } && of == id {
      return state.to_string()
    }
  }
  "none"
}

///|
/// A runner started on the store, and its pid once it runs: its lease
/// outlasts every step of a held clock.
async fn Trial::watching(self : Trial) -> (String, Int32) {
  self.sql(
    "UPDATE store_config SET value=\{HELD_LEASE} WHERE key='job_lease_ms'",
  )
  let job = queued_id(self.runner(["start"]))
  (job, runner_pid(self.db, job))
}

///|
async test "an origin whose agent left its block to the shell for a minute is parked, not stopped, its runner going on for another; bound again it goes on" {
  trial(t => {
    t.waiting_in([
      ("left", "block:a", "thread-a"),
      ("stays", "block:b", "thread-b"),
    ])
    let (job, pid) = t.watching()
    @fs.write_text(t.db + ".rex-app.block:a", "none")
    @fs.remove(t.db + ".rex-thread.block:a")
    t.looked()
    // A client started again within the minute begins it anew.
    t.clock(1030000L)
    t.looked()
    t.conversation("block:a", "thread-a")
    @fs.remove(t.db + ".rex-app.block:a")
    t.looked()
    @fs.write_text(t.db + ".rex-app.block:a", "none")
    @fs.remove(t.db + ".rex-thread.block:a")
    t.looked()
    t.clock(1060000L)
    t.looked()
    assert_eq(t.origin_state("left"), "bound")
    // A gap between two looks, as over a host's sleep, begins it anew.
    t.clock(1200000L)
    t.looked()
    assert_eq(t.origin_state("left"), "bound")
    t.clock(1230000L)
    t.looked()
    t.clock(1260000L)
    soon("the exit confirmed", async fn() { t.origin_state("left") == "exited" })
    // Parked: nothing ended but the binding, and how to go on is said.
    assert_eq(t.shown("left"), "waiting")
    let state = t.runner(["status"]).stringify()
    assert_true(state.contains("codex resume thread-a"), msg=state)
    assert_true(state.contains("runner bind left"), msg=state)
    assert_eq(t.origin_state("stays"), "bound")
    // The other is still followed: the same runner goes on.
    t.clock(1300000L)
    t.looked()
    assert_eq(status(t.db, job), "running")
    assert_true(alive(pid))
    // Shown again and bound, it takes its next turn there, once.
    t.conversation("block:a", "thread-a")
    @fs.remove(t.db + ".rex-app.block:a")
    let env = t.in_rex("block:a", "thread-a")
    t.from(env, ["runner", "bind", "left"]) |> ignore
    assert_eq(t.queued("thread-a").length(), 1)
    t.from(env, [
      "mandate", "report", "left", "--key", "go", "--revision", "2", "--fact", "more",
      "--next", "go on", "--status", "ready",
    ])
    |> ignore
    soon("its turn", async fn() { t.queued("thread-a").length() == 2 })
    t.looked()
    assert_eq(t.queued("thread-a").length(), 2)
  })
}

///|
async test "an agent still in its block's terminal, idle, suspended, showing another chat or failing to sign in, a remote or silent server, and a process list unread never count as its exit" {
  trials(
    [
      "idle", "suspended", "switched", "program", "remote", "down", "host", "unread",
      "answered",
    ],
    (t, case) => {
      let remote = case == "remote"
      if remote {
        @fs.write_text(t.db + ".rex-endpoint", "https://elsewhere.example")
      }
      t.waiting_in([
        ("kept", "block:a", "thread-a"),
        ("stays", "block:b", "thread-b"),
      ])
      if case == "answered" {
        t.sql(
          "UPDATE attempts SET outcome='reviewing',ended=NULL,review_until=9000000000000,review_label='r',review_block='block:b' WHERE id='kept'",
        )
      }
      @fs.remove(t.db + ".rex-thread.block:a")
      match case {
        // Codex is in front, its title naming no thread: idle, or at a
        // sign-in that failed.
        "idle" => ()
        "switched" => t.shows("block:a", "thread-other")
        "program" => @fs.write_text(t.db + ".rex-app.block:a", "vim")
        _ => @fs.write_text(t.db + ".rex-app.block:a", "none")
      }
      match case {
        "suspended" => @fs.write_text(t.db + ".ps", "  100 ttys900 \n")
        "down" => @fs.write_text(t.db + ".rex-down", "")
        "host" => @fs.write_text(t.db + ".rex-host", "host-other")
        "unread" => @fs.write_text(t.db + ".ps-fail", "")
        _ => ()
      }
      let (job, _) = t.watching()
      for at in [1000000L, 1030000L, 1060000L] {
        t.clock(at)
        // A server down answers nothing to count: its looks are timed.
        if case is ("down" | "host") {
          @async.sleep(2500)
        } else {
          t.looked()
        }
      }
      assert_eq(t.origin_state("kept"), "bound", msg=case)
      assert_eq(status(t.db, job), "running", msg=case)
    },
    at_once=9,
  )
}

///|
async test "a runner with nothing left to follow ends by itself within seconds, its process gone and nothing asked after, however its last mandate ended" {
  trials(
    ["stop", "disable", "finish", "close", "exit"],
    (t, case) => {
      t.waiting_in([
        ("last", "block:a", "thread-a"),
        ("other", "block:b", "thread-b"),
      ])
      let (job, pid) = t.watching()
      let end = async fn(id : String, block : String) {
        match case {
          "stop" =>
            t.does(["mandate", "stop", id, "--key", "end", "--revision", "2"])
          "disable" => t.does(["runner", "disable", id])
          "finish" => {
            t.does([
              "mandate", "report", id, "--key", "met", "--revision", "2", "--fact",
              "met", "--next", "none", "--status", "ready", "--check", "1", "--validation",
              "observation", "--reference", "seen",
            ])
            t.does(["mandate", "finish", id, "--key", "end", "--revision", "3"])
          }
          "close" => t.close_block(block)
          _ => {
            @fs.write_text(t.db + ".rex-app." + block, "none")
            @fs.remove(t.db + ".rex-thread." + block)
          }
        }
      }
      // One of the two ended, the other is still followed.
      end("last", "block:a")
      for at in [1030000L, 1060000L, 1090000L] {
        t.looked()
        t.clock(at)
      }
      t.looked()
      assert_eq(status(t.db, job), "running", msg=case)
      assert_true(alive(pid), msg=case)
      end("other", "block:b")
      // Its last look, by the clock's steps, until its process is gone.
      let mut at = 1090000L
      soon("the runner gone (\{case})", async fn() {
        if alive(pid) {
          at += 5000L
          t.clock(at)
          @async.sleep(1000)
          false
        } else {
          true
        }
      })
      let (code, out, _) = run(
        ["--db", t.db, "job", "wait", job, "--timeout", "5"],
        exe=t.exe,
      )
      assert_eq(code, 0, msg=out)
      assert_true(@json.parse(out) is { "runner": "ended", .. }, msg=out)
      assert_eq(status(t.db, job), "done", msg=case)
      let path = t.db + ".rex-calls"
      let before = @fs.read_text(path)
      @async.sleep(2500)
      assert_eq(@fs.read_text(path), before, msg=case)
      assert_true(t.runner(["status"]) is { "jobs": [], .. }, msg=case)
    },
    at_once=5,
  )
}

///|
/// A command that must succeed, its answer passed over.
async fn Trial::does(self : Trial, args : Array[String]) -> Unit {
  let (code, out, err) = run(["--db", self.db, ..args], exe=self.exe)
  assert_eq(code, 0, msg=out + err)
}

///|
async test "a runner that ended by itself starts again with the next work: enabled, or bound, by several at once, one runner goes on and each turn is typed once" {
  live_trial(t => {
    t.conversation("block:a", "thread-a")
    t.conversation("block:b", "thread-b")
    let a = t.in_rex("block:a", "thread-a")
    let b = t.in_rex("block:b", "thread-b")
    let (first, pid) = t.watching()
    soon("the empty store's runner gone", async fn() { !alive(pid) })
    assert_eq(status(t.db, first), "done")
    // Created outside Rex it is parked: nothing to run for, till it is bound.
    let running = async fn() {
      guard t.runner(["status"]) is { "jobs": Array(jobs), .. } else {
        fail("no jobs")
      }
      jobs.filter(j => j is { "status": String("running"), .. }).length()
    }
    t.enroll_outside("bound")
    assert_eq(running(), 0)
    t.from(b, ["runner", "bind", "bound"]) |> ignore
    soon("its turn", async fn() { t.queued("thread-b").length() == 1 })
    // Several at once, as that one goes: disabled, then enabled by three.
    t.runner(["disable", "bound"]) |> ignore
    for id in ["x", "y", "z"] {
      t.from(a, [
        "mandate", "create", id, "--key", "open", "--words", "Review", "--outcome",
        "Validated", "--scope", "Samples", "--criterion", "Verify", "--next", "Start",
      ])
      |> ignore
    }
    // About when the runner ends of itself, whichever comes first.
    @async.sleep(9500)
    @async.all(
      ["x", "y", "z"].map(id => () => t.runner(["enable", id]) |> ignore),
    )
    |> ignore
    soon("one turn of the three", async fn() {
      t.queued("thread-a").length() == 1
    })
    soon("one runner", async fn() { running() == 1 })
    @async.sleep(2500)
    assert_eq(t.queued("thread-a").length(), 1)
    assert_eq(running(), 1)
    // Stopped by its owner, it stays stopped.
    t.runner(["stop"]) |> ignore
    t.from(a, ["runner", "bind", "x"]) |> ignore
    assert_eq(running(), 0)
  })
}
