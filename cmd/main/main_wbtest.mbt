///|
let built_binary : Ref[String?] = { val: None, }

///|
/// The binary built for native: the path of its executable, built once per
/// test run.
async fn binary() -> String {
  if built_binary.val is Some(path) {
    return path
  }
  let built = @process.run(
    "moon",
    ["build", "--target", "native", "cmd/main"],
    stdout=Collect,
    stderr=Collect,
  )
  let path = built
    .stdout_text()
    .split("\n")
    .filter_map(line => {
      let line = line.trim()
      if line.has_suffix("main.exe") {
        line.split(" ").to_array().last().map(path => path.to_owned())
      } else {
        None
      }
    })
  guard path.next() is Some(path) else {
    fail("`moon build` named no main.exe: \{built.stdout_text()}")
  }
  built_binary.val = Some(path)
  path
}

///|
/// Held while a start of the binary makes its pipes and spawns it. A pipe's
/// ends are inherited from its `pipe()` until each is marked close-on-exec,
/// in a call of its own, and a child is spawned on another thread: one
/// spawned in between holds the other's pipe, whose reader then waits for
/// both to end.
let starting : @async.Mutex = @async.Mutex()

///|
/// `start`, which makes a child's pipes and spawns it, with no other start
/// of the binary under way.
async fn[T] start_alone(start : async () -> T) -> T {
  starting.acquire()
  defer starting.release()
  start()
}

///|
/// What the real binary answers `args`: its exit code, stdout and stderr.
/// `exe` is the binary already built, when a test has it, and `env` is set
/// in its environment, `outside_rex`.
async fn run(
  args : Array[String],
  exe? : String,
  env~ : Map[String, String] = {},
) -> (Int32, String, String) {
  let exe = match exe {
    Some(exe) => exe
    None => binary()
  }
  let mut ran = (-1, "", "")
  @async.with_task_group(group => {
    let process = start_alone(() => {
      @process.spawn(
        group,
        exe,
        args,
        extra_env=outside_rex(env),
        stdin=Empty,
        stdout=Collect,
        stderr=Collect,
        accepted_exit_code=_ => true,
      )
    })
    defer process.stdout.close()
    defer process.stderr.close()
    // Both read as it runs: a full pipe would hold it.
    let err = group.spawn(() => process.stderr.read_all())
    let out = process.stdout.read_all()
    ran = (process.wait(), @utf8.decode(out), @utf8.decode(err.wait()))
  })
  ran
}

///|
/// The environment of a process outside Rex and any agent conversation,
/// whatever the test runs in: the binary takes an empty one for none, so a
/// test never binds, or messages, the conversation that runs the suite.
/// `env` is set beside them, and may name them.
fn outside_rex(env : Map[String, String]) -> Map[String, String] {
  let all = {
    "REX_BLOCK": "",
    "MOONTRACTOR_REPLAY": if env
      .get("PATH")
      .map_or(false, p => p.contains("/tests/replay:")) {
      "tracker"
    } else {
      ""
    },
    "CODEX_THREAD_ID": "",
    "CLAUDE_CODE_SESSION_ID": "",
    "ANTIGRAVITY_CONVERSATION_ID": "",
  }
  for k, v in env {
    all[k] = v
  }
  all
}

///|
async test "doctor answers its findings, exit 0" {
  let root = @scratch.dir("db")
  defer @async.protect_from_cancel(() => @scratch.remove(root))
  // The store's directory is made.
  let (code, out, err) = run(["doctor", "--db", "\{root}/data/moontractor.db"])
  assert_eq((code, err), (0, ""))
  assert_eq(@json.parse(out), { "findings": [] })
}

///|
async test "--version names the binary and its stamped version" {
  let (code, out, err) = run(["--version"])
  assert_eq((code, err), (0, ""))
  assert_true(out.has_prefix("\{@core.binary} 0.1.0"), msg=out)
}

///|
async test "--help answers the manual's index" {
  let (code, out, err) = run(["--help"])
  assert_eq((code, err), (0, ""))
  assert_eq(out, manual().index())
}

///|
async test "a command there is not is refused: usage, exit 2" {
  let (code, out, err) = run(["nosuch"])
  assert_eq((code, err), (2, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("not one fault: \{out}")
  }
  assert_eq(faults[0].code, Usage)
  assert_eq(
    faults[0].fix,
    "run `\{@core.binary} --help`, then the command with what it takes",
  )
}

///|
test "the manual is whole" {
  @help.check(manual())
}

///|
/// A directory of its own for one test, which `body` uses and the test then
/// removes, given the path of a store in it, not made yet. Every runner the
/// test spawned on that store is ended with it, whether the test passes,
/// fails or times out: a runner is detached, its own session, so a runner
/// that never ends would otherwise outlive the test and spin on.
async fn with_no_store(body : async (String) -> Unit) -> Unit {
  @scratch.with_dir("db", async fn(root) {
    defer @async.protect_from_cancel(() => end_runners(root))
    body("\{root}/moontractor.db")
  })
}

///|
/// The file of a new store, migrated, made once per test run: each of the
/// migrations is a transaction synced to disk, and all of them, for every
/// test, would hold up every other test of the process.
let new_store : @async.Lazy[Bytes] = @async.Lazy(() => {
  @scratch.with_dir("new-store", async fn(root) {
    let db = "\{root}/moontractor.db"
    // Closed, its last connection leaves it whole in the one file.
    jobs_store(db).close()
    @fs.read_binary(db)
  })
})

///|
/// `with_no_store`, its store made: new and migrated.
async fn with_store(body : async (String) -> Unit) -> Unit {
  with_no_store(db => {
    @fs.write_binary(db, new_store.wait())
    body(db)
  })
}

///|
/// Kills each process whose command line names `root`, a test's own scratch
/// directory: the runners spawned on its store, `job run <id> --db
/// <root>/moontractor.db`. Where there is no `pgrep` (Windows) there is no
/// detached runner either.
async fn end_runners(root : String) -> Unit {
  guard @fs.exists("/usr/bin/pgrep") else { return }
  let found = @process.run("/usr/bin/pgrep", ["-f", root], stdout=Collect, accepted_exit_code=_ => {
    true
  })
  for pid in found.stdout_text().split("\n") {
    guard pid.trim() is pid && pid != "" else { continue }
    @process.run("/bin/kill", ["-KILL", pid.to_owned()], stderr=Discard, accepted_exit_code=_ => {
      true
    })
    |> ignore
  }
}

///|
/// A write of the thing `id` to the store at `db`, recording its change.
async fn changed(db : String, id : String) -> Unit {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  store.write(dry_run=false, tx => {
    tx.change(kind="thing", id~, from=None, to=Some(Json::string(id)))
  })
  |> ignore
}

///|
async test "changes --since a cursor answers each change after it once, and db export the store" {
  with_store(db => {
    changed(db, "a")
    let (code, out, err) = run(["changes", "--db", db])
    assert_eq((code, err), (0, ""))
    let answer : @core.Answer = @json.from_json(@json.parse(out))
    guard answer is Changes(changes~, cursor~) && changes.length() == 1 else {
      fail(out)
    }
    changed(db, "b")
    let (_, out, _) = run(["changes", "--db", db, "--since", cursor])
    let after : @core.Answer = @json.from_json(@json.parse(out))
    guard after is Changes(changes~, ..) &&
      changes.length() == 1 &&
      changes[0].contains("\"id\":\"b\"") else {
      fail(out)
    }
    let (code, out, _) = run(["db", "export", "--db", db])
    assert_eq(code, 0)
    assert_true(out.contains("\"tables\":{"), msg=out)
  })
}

///|
async test "a store at a newer version is refused store_newer, exit 4, and not written" {
  with_store(db => {
    @db.open(db, migrations=[..@core.migrations, "SELECT 1"]).close()
    let before = @fs.read_binary(db)
    let (code, out, _) = run(["changes", "--db", db])
    assert_eq(code, 4)
    let answer : @core.Answer = @json.from_json(@json.parse(out))
    guard answer is Refused(faults~, ..) else { fail(out) }
    assert_eq(faults[0].code, StoreNewer)
    assert_eq(@fs.read_binary(db), before)
  })
}

///|
async test "a --since older than the retention is refused cursor_expired, exit 5" {
  with_store(db => {
    changed(db, "a")
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE store_config SET value = 0 WHERE key = 'retention_seconds'",
        [],
      )
    })
    |> ignore
    store.close()
    // This write prunes the change before it.
    changed(db, "b")
    let (code, out, _) = run(["changes", "--db", db, "--since", "0"])
    assert_eq(code, 5)
    assert_true(out.contains("\"code\":\"cursor_expired\""), msg=out)
  })
}

///|
async test "a store that cannot be opened is refused bad_store; a cursor not handed out, usage" {
  let (code, out, _) = run(["doctor", "--db", "/dev/null/moontractor.db"])
  assert_eq(code, 3)
  assert_true(out.contains("\"code\":\"bad_store\""), msg=out)
  with_store(db => {
    assert_eq(run(["changes", "--db", db, "--since", "x"]).0, 2)
    assert_eq(run(["db", "nosuch", "--db", db]).0, 2)
  })
}

///|
/// How long a child told to end may take, in milliseconds: a guard against
/// a child that never ends, not a measure of how fast one does, so no load
/// a host bears reaches it.
const END : Int32 = 60000

///|
/// How long a child is given to end before what should end it is done
/// again, in milliseconds.
const AGAIN : Int32 = 100

///|
/// The exit code of `process`, a child told to end: by a signal, or its
/// input or its output closed. One still running after `END` is killed and
/// fails the test, which says it was `name`.
async fn exit_of(process : @process.Process, name : String) -> Int32 {
  if @async.with_timeout_opt(END, () => process.wait()) is Some(code) {
    return code
  }
  @process.run("kill", ["-KILL", process.pid.to_string()], accepted_exit_code=_ => {
    true
  })
  |> ignore
  fail("`\{name}` did not end within \{END} ms of being told to")
}

///|
/// The binary run on `args`, its stdin fed and its stdout read by `body` as
/// it runs, which closes each when it is done with it: its exit code and
/// its stderr once it ends.
/// Up to ten tests run at once in this process, and a pipe's ends can be
/// inherited from its `pipe()` until they are marked close-on-exec: a
/// child another test spawns in between holds them until it ends, and
/// until then closing `out` does not reach the binary. So `body` is also
/// given `until_ended`: what it does after closing `out` to end the
/// binary, its next event, it does through it, again until the binary
/// ends, and the test judges it ended, however long a holder holds on.
async fn streamed(
  args : Array[String],
  body : async (
    @process.WriteToProcess,
    @process.ReadFromProcess,
    async (async () -> Unit) -> Unit,
  ) -> Unit,
) -> (Int32, String) {
  @scratch.with_dir("stream", async fn(root) {
    let exe = binary()
    let code : Ref[Int32?] = Ref(None)
    @async.with_task_group(group => {
      let (process, feed, out) = start_alone(() => {
        let (input, feed) = @process.write_to_process()
        defer input.close()
        let (out, written) = @process.read_from_process()
        defer written.close()
        let process = @process.spawn(
          group,
          exe,
          args,
          extra_env=outside_rex({}),
          stdin=Shared(input),
          stdout=Shared(written),
          stderr=ToFile("\{root}/err.log"),
          accepted_exit_code=_ => true,
        )
        (process, feed, out)
      })
      let until_ended = async fn(again : async () -> Unit) {
        @async.with_timeout_opt(END, () => {
          while code.val is None {
            // Its stdin, once it ended, refuses a write: it ends regardless.
            again() catch {
              _ => ()
            }
            code.val = @async.with_timeout_opt(AGAIN, () => process.wait())
          }
        })
        |> ignore
      }
      body(feed, out, until_ended)
      if code.val is None {
        code.val = Some(exit_of(process, args.join(" ")))
      }
    })
    (code.val.unwrap_or(-1), @fs.read_text("\{root}/err.log"))
  })
}

///|
/// The next line `out` holds, without its newline.
async fn next_line(out : @process.ReadFromProcess) -> String {
  guard out.read_until(b"\n") is Some(line) else { fail("no line") }
  @utf8.decode(line)
}

///|
/// `briefs`, given `via` before it: each event arrives as its line is read,
/// while stdin is still open, then its answer; a NUL byte is refused
/// `bad_input` as its last line, exit 14; a reader that closes it early
/// ends it quietly, exit 13.
async fn briefs(via : Array[String]) -> Unit {
  let (code, err) = streamed([..via, "briefs"], (feed, out, _) => {
    feed.write(b"a\n")
    assert_true(
      @json.parse(next_line(out))
      is { "event": { "lines": 1, "mandate": { "id": "a", .. }, .. }, .. },
    )
    feed.write(b"bc\n")
    assert_true(
      @json.parse(next_line(out))
      is { "event": { "lines": 2, "mandate": { "id": "bc", .. }, .. }, .. },
    )
    feed.close()
    assert_eq(next_line(out), "{\"lines\":2,\"bytes\":5}")
    assert_eq(out.read(), None)
  })
  assert_eq((code, err), (0, ""))
  let (code, err) = streamed([..via, "briefs"], (feed, out, _) => {
    feed.write(b"a\n")
    assert_true(
      @json.parse(next_line(out))
      is { "event": { "lines": 1, "mandate": { "id": "a", .. }, .. }, .. },
    )
    feed.write(b"b\x00\n")
    let last = next_line(out)
    assert_true(last.contains("\"code\":\"bad_input\""), msg=last)
    assert_eq(out.read(), None)
    feed.close()
  })
  assert_eq((code, err), (14, ""))
  let (code, err) = streamed([..via, "briefs"], (feed, out, until_ended) => {
    feed.write(b"a\n")
    assert_true(
      @json.parse(next_line(out))
      is { "event": { "lines": 1, "mandate": { "id": "a", .. }, .. }, .. },
    )
    out.close()
    until_ended(() => feed.write(b"bc\n"))
    feed.close()
  })
  assert_eq((code, err), (13, ""))
}

///|
async test "briefs prints each event as its line is read, then its answer; a refusal mid-stream is its last line" {
  with_store(db => {
    for name in ["a", "bc"] {
      answered([..research(name), "--db", db]) |> ignore
    }
    briefs(["--db", db])
  })
}

///|
/// `changes --follow` on the store at `db`, given `via` before it: the
/// changes kept arrive first, then each change as its write commits; once
/// its reader closes it, a change's event after ends it quietly, exit 13.
/// The store, and its change `a`, are written before it starts: no write of
/// the test's waits on its opening the store, and each later one is made
/// once it has printed the change before.
async fn follows(db : String, via : Array[String]) -> Unit {
  changed(db, "a")
  let (code, err) = streamed([..via, "changes", "--follow"], (
    feed,
    out,
    until_ended,
  ) => {
    feed.close()
    let mut first = next_line(out)
    // A session or a credential a test started is a change too, before it.
    while !first.contains("\"kind\":\"thing\"") {
      first = next_line(out)
    }
    assert_true(first.has_prefix("{\"event\":{"), msg=first)
    assert_true(first.contains("\"id\":\"a\""), msg=first)
    changed(db, "b")
    assert_true(next_line(out).contains("\"id\":\"b\""))
    out.close()
    until_ended(() => changed(db, "c"))
  })
  assert_eq((code, err), (13, ""))
}

///|
async test "changes --follow prints each change as its write commits, until its reader closes it" {
  with_store(db => follows(db, ["--db", db]))
}

///|
/// The store at `db` with the tables of jobs, for a test to read and set.
async fn jobs_store(db : String) -> @db.Store {
  @db.open(db, migrations=@core.migrations, tables=@jobs.tables)
}

///|
/// What the binary answers `args`, exit 0 and nothing on stderr, as JSON.
async fn answered(args : Array[String]) -> Json {
  let (code, out, err) = run(args)
  assert_eq((code, err), (0, ""), msg=out)
  @json.parse(out)
}

///|
/// The id of the job `answer` says was queued, answered at once.
fn queued_id(answer : Json) -> String raise {
  guard answer is Object(fields) &&
    fields.get("job") is Some(String(id)) &&
    fields.get("status") is Some(String("queued")) else {
    fail("not a job queued: \{answer.stringify()}")
  }
  id
}

///|
/// The status `job show` answers for the job `id`.
async fn status(db : String, id : String) -> String {
  guard answered(["job", "show", id, "--db", db]) is Object(fields) &&
    fields.get("status") is Some(String(status)) else {
    fail("no status")
  }
  status
}

///|
/// The step of each event the job `id` emitted, in order.
async fn steps_of(db : String, id : String) -> Array[Int32] {
  let store = jobs_store(db)
  defer store.close()
  @jobs.events(store, id, 0L).0.map(event => {
    guard event is Object(fields) && fields.get("step") is Some(Number(n, ..)) else {
      return -1
    }
    n.to_int()
  })
}

///|
async test "a job is answered at once, its runner finishes it, and job wait answers its answer" {
  with_store(db => {
    let id = queued_id(
      answered(["monitor", "--interval-ms", "100", "--steps", "3", "--db", db]),
    )
    assert_eq(answered(["job", "wait", id, "--db", db]), { "samples": 3 })
    assert_eq(status(db, id), "done")
    assert_eq(steps_of(db, id), [1, 2, 3])
    guard answered(["job", "list", "--db", db]) is Object(listed) &&
      listed.get("jobs") is Some(Array(jobs)) &&
      jobs.length() == 1 else {
      fail("not one job listed")
    }
    // With --wait, the job's answer; a wait that times out, its state, exit 19.
    assert_eq(
      answered([
        "monitor", "--interval-ms", "100", "--steps", "1", "--wait", "--db", db,
      ]),
      { "samples": 1 },
    )
    let slow = queued_id(
      answered(["monitor", "--interval-ms", "100", "--steps", "50", "--db", db]),
    )
    let (code, out, _) = run(["job", "wait", slow, "--timeout", "0", "--db", db])
    assert_eq(code, 19, msg=out)
    assert_true(out.contains("\"timed_out\":true"), msg=out)
    // A second's timeout, within its quicker first reads, still a second.
    let began = @env.now()
    let (code, out, _) = run(["job", "wait", slow, "--timeout", "1", "--db", db])
    assert_eq(code, 19, msg=out)
    assert_true(@env.now() - began >= 1000UL, msg=out)
    // Canceled, it stops at its next step, and its wait refuses canceled.
    answered(["job", "cancel", slow, "--db", db]) |> ignore
    let (code, out, _) = run(["job", "wait", slow, "--db", db])
    assert_eq(code, 17, msg=out)
    // No such job is no_job; resuming one not lost, not_lost.
    assert_eq(run(["job", "show", "99", "--db", db]).0, 15)
    assert_eq(run(["job", "resume", id, "--db", db]).0, 16)
    assert_eq(run(["job", "show", "--db", db]).0, 2)
  })
}

///|
async test "job follow prints each step's event as its runner keeps it, then the job's answer" {
  with_store(db => {
    answered([..research("sample"), "--db", db]) |> ignore
    let id = queued_id(
      answered(["monitor", "--interval-ms", "100", "--steps", "3", "--db", db]),
    )
    let (code, err) = streamed(["--db", db, "job", "follow", id], (feed, out, _) => {
      feed.close()
      for i in 1..<=3 {
        assert_eq(
          next_line(out),
          "{\"event\":{\"step\":\{i},\"ready\":1,\"expired\":0}}",
        )
      }
      assert_eq(next_line(out), "{\"samples\":3}")
      assert_eq(out.read(), None)
    })
    assert_eq((code, err), (0, ""))
  })
}

///|
/// The store at `db` with its clock held at `ms`, as a simulation holds it:
/// the jobs' leases and their steps' waits run on it, and only its holder
/// moves it.
async fn hold_clock(db : String, ms : Int64) -> Unit {
  let store = jobs_store(db)
  defer store.close()
  set_clock(store, ms)
}

///|
/// `hold_clock` on a store already open.
fn set_clock(store : @db.Store, ms : Int64) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute("INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',?)", [
      Int64(ms),
    ])
  })
  |> ignore
}

///|
/// Does `between` until `settled` holds, judged before each: a state the
/// test waits for, however long a loaded host takes to reach it. `END`
/// guards only against one never reached, which fails the test naming
/// `what`.
async fn until(
  what : String,
  settled : async () -> Bool,
  between : async () -> Unit,
) -> Unit {
  let reached = @async.with_timeout_opt(END, () => {
    while !settled() {
      between()
    }
  })
  guard reached is Some(_) else { fail("not \{what} within \{END} ms") }
}

///|
/// The lease of the jobs in `a runner killed mid-job…`, in milliseconds of
/// its held clock: longer than all its moves, so no job of it is lost
/// before the test moves the clock past it.
const HELD_LEASE : Int64 = 1000000000

///|
async test "a runner killed mid-job leaves it lost, and the next run finishes it from the steps the store holds" {
  with_store(db => {
    let store = jobs_store(db)
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE store_config SET value = ? WHERE key = 'job_lease_ms'",
        [Int64(HELD_LEASE)],
      )
    })
    |> ignore
    store.close()
    let clock = Ref(1000000L)
    let tick = async fn() {
      clock.val = clock.val + 100L
      hold_clock(db, clock.val)
      @async.sleep(10)
    }
    hold_clock(db, clock.val)
    let id = queued_id(
      answered(["monitor", "--interval-ms", "100", "--steps", "20", "--db", db]),
    )
    // A step waits an interval of the held clock from where it read it, so
    // each tick lets one step pass at most: ticked only while fewer than 3
    // are kept, the runner is held at its 5th step at the latest.
    until("3 steps kept", async fn() { steps_of(db, id).length() >= 3 }, tick)
    let store = jobs_store(db)
    let runner = store.read(tx => {
      tx.query("SELECT runner FROM jobs WHERE id = ?", [Text(id)])[0].int(0)
    })
    store.close()
    assert_true(runner > 1, msg="runner \{runner}")
    @process.run("kill", ["-KILL", runner.to_string()]) |> ignore
    until(
      "the runner gone",
      async fn() {
        @process.run("kill", ["-0", runner.to_string()], stderr=Discard, accepted_exit_code=_ => {
          true
        }).exit_code !=
        0
      },
      async fn() { @async.sleep(10) },
    )
    // Nothing runs to notice: a read past its lease finds it lost.
    clock.val = clock.val + HELD_LEASE + 1L
    hold_clock(db, clock.val)
    assert_eq(status(db, id), "lost")
    // Its wait answers its state at once, lost.
    guard answered(["job", "wait", id, "--db", db])
      is Object({ "status": String("lost"), .. }) else {
      fail("its wait answered no lost state")
    }
    let before = steps_of(db, id)
    assert_true(
      before.length() >= 3 && before.length() < 20,
      msg=ToJson::to_json(before).stringify(),
    )
    answered(["job", "resume", id, "--db", db]) |> ignore
    // The clock ticked while its next runner runs it, until it is done.
    let done = Ref(false)
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        while !done.val {
          tick()
        }
      })
      assert_eq(answered(["job", "wait", id, "--db", db]), { "samples": 20 })
      done.val = true
    })
    // Each step done once, but the one it was killed in, which runs again.
    let after = steps_of(db, id)
    for i in 1..<=20 {
      assert_true(after.contains(i), msg=ToJson::to_json(after).stringify())
    }
    assert_true(after.length() <= 21, msg=ToJson::to_json(after).stringify())
  })
}

///|
async test "two processes contesting the last slot take one job between them" {
  with_store(db => {
    let exe = binary()
    let store = jobs_store(db)
    defer store.close()
    // The held clock keeps the job taken at its first wait, so its slot.
    set_clock(store, 1000L)
    @jobs.limit(store, 2)
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO jobs (command, status, runner) VALUES ('{}', 'running', 1)",
        [],
      )
    })
    |> ignore
    let command : @core.Request = Monitor(steps=1, interval_ms=100)
    let ids = [1, 2].map(_ => @jobs.queue(store, ToJson::to_json(command)))
    let ended = Ref(0)
    @async.with_task_group(group => {
      for id in ids {
        group.spawn_bg(no_wait=true, () => {
          assert_eq(run(["job", "run", id, "--db", db], exe~).0, 0)
          ended.val += 1
        })
      }
      // The one refused ends; the other holds the slot.
      until("one of them refused", () => ended.val > 0, () => @async.sleep(10))
      let seen = ids.map(id => @jobs.state(store, id).status)
      seen.sort()
      assert_eq((seen, ended.val), (["queued", "running"], 1))
    })
  })
}

///|
async test "a job run whose store's directory is removed ends by itself, saying so on stderr" {
  with_store(root => {
    // Its command line still names the test's directory, for `end_runners`.
    let dir = "\{root}.d"
    let db = "\{dir}/moontractor.db"
    let store = jobs_store(db)
    let command : @core.Request = Monitor(steps=1000000, interval_ms=100)
    let id = @jobs.queue(store, ToJson::to_json(command))
    store.close()
    let (code, err) = streamed(["job", "run", id, "--db", db], (feed, _, _) => {
      feed.close()
      until("the job running", () => status(db, id) == "running", () => {
        @async.sleep(10)
      })
      @scratch.remove(dir)
    })
    assert_eq(code, 3, msg=err)
    assert_true(err.contains("the store `\{db}` is gone"), msg=err)
    assert_false(@fs.exists(dir))
  })
}

///|
/// The core's `Request`, as committed: generated from the manual, whose one
/// writer is the test below.
let request_path : String = "core/request.mbt"

///|
/// The command that writes `core/request.mbt` again from the manual.
let rewrite : String = "MOONTRACTOR_REQUEST=write moon test --target native -p moontractor/cmd/main"

///|
async test "core/request.mbt is what the manual generates" {
  let generated = manual().request_source(rewrite~)
  if @env.get_env_var("MOONTRACTOR_REQUEST") == Some("write") {
    @fs.write_text(request_path, generated)
  }
  // The skeleton's header, while it heads the file, is the skeleton's own
  // line, not the manual's.
  let committed = @fs.read_text(request_path)
  let committed = match committed.split_once("\n\n") {
    Some((first, rest)) if first.has_prefix("// tide-cli skeleton ") &&
      !first.contains("\n") => rest.to_owned()
    _ => committed
  }
  assert_true(
    committed == generated,
    msg="\{request_path} is not what the manual generates: run `\{rewrite}`",
  )
}
