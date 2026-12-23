///|
/// Why a job command refused, or why a job's run stopped: each is a refusal
/// of the tool's, its code named beside it.
#derive(Eq, Debug)
pub(all) suberror JobError {
  /// `no_job`: no job has this id.
  NoJob(String)
  /// `not_lost`: `job resume` names a job that is not lost.
  NotLost(id~ : String, status~ : String)
  /// `canceled`: the job was canceled; its run stops at its next step.
  Canceled
  /// `unrepeatable`: the job was lost in the step that cannot be repeated.
  Unrepeatable(String)
  /// The job was handed to another runner (`Job::hand_over`): its run
  /// here ends, unfinished.
  Handed
  /// `bad_store`: the runner's store, at this path, is gone or another
  /// stands there (`while_home`): its run ends, writing nothing more.
  Homeless(String)
}

///|
/// The tables of jobs, kept beside the store's own, and their config: the
/// lease, 10 s, past which a job whose runner has not beaten it is lost;
/// and how many jobs run at once, 0 for half the cores; and the index
/// `jobs_live` of the jobs that are `live`, by which a claim and the active
/// runner reach them however many have ended. `@db.open` makes them, given
/// as its `tables`, on every open: a store made before the index has it
/// from its next.
pub let tables : String = tables_of +
  "CREATE INDEX IF NOT EXISTS jobs_live ON jobs(id) WHERE \{live};"

///|
/// A job that may run or runs: queued, running or lost, as its status is
/// stored. The one predicate of the index `jobs_live`, written alike in each
/// read that reaches the live jobs by it, as SQLite uses a partial index
/// only for a query whose terms include the index's own.
let live : String = "status IN ('queued', 'running')"

///|
/// The tables of `tables`, but its index.
let tables_of : String =
  #|CREATE TABLE IF NOT EXISTS jobs (
  #|  id INTEGER PRIMARY KEY AUTOINCREMENT,
  #|  command TEXT NOT NULL,
  #|  status TEXT NOT NULL,
  #|  runner INTEGER,
  #|  lease_until INTEGER,
  #|  answer TEXT,
  #|  why TEXT
  #|);
  #|CREATE TABLE IF NOT EXISTS job_steps (
  #|  job INTEGER NOT NULL,
  #|  name TEXT NOT NULL,
  #|  done INTEGER NOT NULL,
  #|  PRIMARY KEY (job, name)
  #|);
  #|CREATE TABLE IF NOT EXISTS job_events (
  #|  seq INTEGER PRIMARY KEY AUTOINCREMENT,
  #|  job INTEGER NOT NULL,
  #|  event TEXT NOT NULL
  #|);
  #|INSERT OR IGNORE INTO store_config VALUES ('job_lease_ms', 10000), ('jobs_max', 0);

///|
/// Now, in milliseconds since the epoch, as SQLite reads its clock; or, when
/// the store's config holds `job_clock_ms`, that: a clock its holder moves,
/// as the simulation of a lease does, so the wall clock never reaches it.
let now : String = "COALESCE((SELECT value FROM store_config WHERE key = 'job_clock_ms'), " +
  "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER))"

///|
/// A job's status as a reader sees it: a running job past its lease is
/// `lost`, whether or not anything runs to notice.
let seen : String = seen_at(now)

///|
/// `seen` as of `at`, an SQL expression in milliseconds since the epoch.
fn seen_at(at : String) -> String {
  "CASE WHEN status = 'running' AND lease_until < \{at} THEN 'lost' ELSE status END"
}

///|
/// A job as the store holds it: its id, its command's JSON, its status
/// (`queued`, `running`, `lost`, `done`, `canceled` or `failed`), the answer
/// of one done, and why one failed.
#derive(Eq, Debug)
pub struct State {
  id : String
  command : Json
  status : String
  answer : Json?
  why : String?
}

///|
/// `{"job": "<id>", "status": "…", "command": {…}}`, with its `answer` once
/// done and `why` once failed.
pub impl ToJson for State with fn to_json(self) {
  let object : Map[String, Json] = {
    "job": Json::string(self.id),
    "status": Json::string(self.status),
    "command": self.command,
  }
  if self.answer is Some(answer) {
    object["answer"] = answer
  }
  if self.why is Some(why) {
    object["why"] = Json::string(why)
  }
  Json::object(object)
}

///|
/// This process's id, from the C library.
extern "c" fn getpid() -> Int32 = "getpid"

///|
/// This process's id: a runner's, which its job's row records and its
/// lease is beaten under.
pub fn pid() -> Int32 {
  getpid()
}

///|
/// The columns `state_of` reads, in its order.
let columns : String = columns_at(now)

///|
/// `columns`, the status as of `at` (`seen_at`).
fn columns_at(at : String) -> String {
  "id, command, \{seen_at(at)}, answer, why"
}

///|
/// A row of `columns`, as a job's state.
fn state_of(row : @moondb.Row) -> State raise {
  {
    id: row.int64(0).to_string(),
    command: @json.parse(row.text(1)),
    status: row.text(2),
    answer: if row.is_null(3) {
      None
    } else {
      Some(@json.parse(row.text(3)))
    },
    why: if row.is_null(4) {
      None
    } else {
      Some(row.text(4))
    },
  }
}

///|
/// `id` read as a job's id, or `NoJob`.
fn key(id : String) -> Int64 raise JobError {
  if id.length() == 0 || id.length() > 18 {
    raise NoJob(id)
  }
  let mut n = 0L
  for c in id {
    guard c is ('0'..<='9') else { raise NoJob(id) }
    n = n * 10L + (c.to_int() - '0'.to_int()).to_int64()
  }
  n
}

///|
/// Queues the command `command`, its request's JSON, as a job: answers its
/// id at once. Its runner is spawned by the caller.
pub fn queue(store : @db.Store, command : Json) -> String raise @db.StoreError {
  let (id, _) = store.write(dry_run=false, tx => enqueue(tx, command))
  id
}

///|
/// `queue`, in the caller's own write: with what it read there.
pub fn enqueue(tx : @db.Tx, command : Json) -> String raise {
  tx.execute("INSERT INTO jobs (command, status) VALUES (?, 'queued')", [
    Text(command.stringify()),
  ])
  tx.query("SELECT last_insert_rowid()", [])[0].int64(0).to_string()
}

///|
/// The job `id`'s state, read in one transaction; `NoJob` when there is none.
pub fn state(store : @db.Store, id : String) -> State raise {
  let key = key(id)
  let rows = store.read(tx => {
    tx.query("SELECT \{columns} FROM jobs WHERE id = ?", [Int64(key)])
  })
  guard rows.get(0) is Some(row) else { raise NoJob(id) }
  state_of(row)
}

///|
/// Every job, oldest first.
pub fn list(store : @db.Store) -> Array[State] raise {
  let rows = store.read(tx => {
    tx.query("SELECT \{columns} FROM jobs ORDER BY id", [])
  })
  rows.map(state_of)
}

///|
/// Cancels the job `id`, unless it has ended: a queued one never runs, a
/// running one stops at its next step. Answers its state after.
pub fn cancel(store : @db.Store, id : String) -> State raise {
  let key = key(id)
  store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE jobs SET status = 'canceled' WHERE id = ? AND status IN ('queued', 'running')",
      [Int64(key)],
    )
  })
  |> ignore
  state(store, id)
}

///|
/// Queues the lost job `id` again, for a runner to take on from its last
/// step done; `NotLost` when it is not lost.
pub fn requeue(store : @db.Store, id : String) -> State raise {
  let before = state(store, id)
  guard before.status == "lost" else {
    raise NotLost(id~, status=before.status)
  }
  store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE jobs SET status = 'queued', runner = NULL WHERE id = ? AND \{seen} = 'lost'",
      [Int64(key(id))],
    )
  })
  |> ignore
  state(store, id)
}

///|
/// Queues every lost job again, as `serve` does when it starts: answers
/// their ids.
pub fn requeue_lost(store : @db.Store) -> Array[String] raise {
  let (ids, _) = store.write(dry_run=false, tx => {
    let ids = tx
      .query("SELECT id FROM jobs WHERE \{seen} = 'lost' ORDER BY id", [])
      .map(row => row.int64(0).to_string())
    tx.execute(
      "UPDATE jobs SET status = 'queued', runner = NULL WHERE \{seen} = 'lost'",
      [],
    )
    ids
  })
  ids
}

///|
/// Keeps `n` in the store's config as how many jobs run at once, 0 for half
/// the cores.
pub fn limit(store : @db.Store, n : Int32) -> Unit raise @db.StoreError {
  store.write(dry_run=false, tx => {
    tx.execute("UPDATE store_config SET value = ? WHERE key = 'jobs_max'", [
      Int(n),
    ])
  })
  |> ignore
}

///|
/// The events of the job `id` after `after`, each its JSON, and where the
/// next read follows on from.
pub fn events(
  store : @db.Store,
  id : String,
  after : Int64,
) -> (Array[Json], Int64) raise {
  let key = key(id)
  let rows = store.read(tx => {
    tx.query(
      "SELECT seq, event FROM job_events WHERE job = ? AND seq > ? ORDER BY seq",
      [Int64(key), Int64(after)],
    )
  })
  let last = rows.last().map(row => row.int64(0)).unwrap_or(after)
  (rows.map(row => @json.parse(row.text(1))), last)
}

///|
/// A job being run, given to the tool's code that runs its command.
pub struct Job {
  store : @db.Store
  id : String
}

///|
/// Emits `event` on the job: kept in the store, where `job follow` reads it.
pub fn Job::emit(self : Job, event : Json) -> Unit raise @db.StoreError {
  self.store.write(dry_run=false, tx => {
    tx.execute("INSERT INTO job_events (job, event) VALUES (?, ?)", [
      Text(self.id),
      Text(event.stringify()),
    ])
  })
  |> ignore
}

///|
/// What the store holds of the step `name`, read and marked in one
/// transaction: `canceled` (the job was), `done`, `begun` (marked, never
/// done) or `new`; a new step that is not `repeatable` is marked begun.
fn Job::begin(self : Job, name : String, repeatable : Bool) -> String raise {
  let key = key(self.id)
  let (seen, _) = self.store.write(dry_run=false, tx => {
    let status = tx.query("SELECT status FROM jobs WHERE id = ?", [Int64(key)])
    if status.get(0).map(row => row.text(0)) == Some("canceled") {
      return "canceled"
    }
    let done = tx.query(
      "SELECT done FROM job_steps WHERE job = ? AND name = ?",
      [Int64(key), Text(name)],
    )
    match done.get(0) {
      Some(row) if row.int(0) == 1 => "done"
      Some(_) => "begun"
      None => {
        if !repeatable {
          tx.execute("INSERT INTO job_steps VALUES (?, ?, 0)", [
            Int64(key),
            Text(name),
          ])
        }
        "new"
      }
    }
  })
  seen
}

///|
/// Checkpoints the step `name` done, so no runner runs it again.
fn Job::checkpoint(self : Job, name : String) -> Unit raise {
  self.store.write(dry_run=false, tx => {
    tx.execute("INSERT OR REPLACE INTO job_steps VALUES (?, ?, 1)", [
      Int64(key(self.id)),
      Text(name),
    ])
  })
  |> ignore
}

///|
/// Hands the job its runner `pid` runs to another runner: queued again,
/// then `take` starts the runner that takes it, and `Handed` ends its run
/// here, which leaves it unfinished and takes no other job. A job no
/// longer this runner's (canceled, taken over) is left as it is, and its
/// run ends all the same.
pub async fn Job::hand_over(
  self : Job,
  pid : Int32,
  take : async () -> Unit,
) -> Unit {
  let (queued, _) = self.store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE jobs SET status = 'queued', runner = NULL, lease_until = NULL " +
      "WHERE id = ? AND runner = ? AND status = 'running'",
      [Int64(key(self.id)), Int(pid)],
    )
    tx.query("SELECT changes()", [])[0].int(0) > 0
  })
  if queued {
    take()
  }
  raise Handed
}

///|
/// Ends the job its runner `pid` runs, `done` with `answer`, when `idle`
/// says so in the same write: what another command keeps before it is seen
/// by `idle`, and one after it finds the job ended. Answers whether it did;
/// a job no longer this runner's is left as it is. Its `perform` answers
/// `answer` next.
pub fn Job::retire(
  self : Job,
  pid : Int32,
  answer : Json,
  idle : (@db.Tx) -> Bool raise,
) -> Bool raise {
  self.store.write(dry_run=false, tx => {
    guard owns(tx, self.id, pid) && idle(tx) else { return false }
    tx.execute(
      "UPDATE jobs SET status = 'done', answer = ?, lease_until = NULL WHERE id = ?",
      [Text(answer.stringify()), Int64(key(self.id))],
    )
    true
  }).0
}

///|
/// Runs the step `name` of the job, once: a step done is skipped, so the
/// runner that takes a lost job on continues after the last step done. A
/// step is repeated when it was lost before it was checkpointed, unless it
/// is not `repeatable` (a payment, a message sent): then the job fails
/// `Unrepeatable`. A canceled job stops here, `Canceled`.
pub async fn Job::step(
  self : Job,
  name : String,
  body : async () -> Unit,
  repeatable~ : Bool = true,
) -> Unit {
  match self.begin(name, repeatable) {
    "canceled" => raise Canceled
    "done" => return
    "begun" if !repeatable => raise Unrepeatable(name)
    _ => ()
  }
  body()
  self.checkpoint(name)
}

///|
/// How many jobs may run at once, when the store's config holds 0: half
/// the online `cores`, at least one.
fn half(cores : Int32) -> Int32 {
  if cores / 2 < 1 {
    1
  } else {
    cores / 2
  }
}

///|
/// The host's online cores, read afresh in this process: sysconf(3), what
/// `getconf _NPROCESSORS_ONLN` answers, with no helper started
/// (docs/adr/0050); 2 when it answers none.
fn online_cores() -> Int32 {
  let cores = native_online_cores()
  if cores < 1 {
    2
  } else {
    cores
  }
}

///|
/// The host's online cores, 0 when it answers none (cores.c).
extern "c" fn native_online_cores() -> Int32 = "tide_cli_online_cores"

///|
/// What a claim found.
priv enum Claim {
  /// The job taken: its id and command.
  Taken(String, Json)
  /// No job queued or lost, or as many run as may.
  Nothing
  /// A job waits, another runs and the store's config holds 0: whether it
  /// may run too turns on the online cores, which the caller probes.
  Probe
}

///|
/// The jobs a claim may take: those queued or lost.
let eligible : String = "SELECT id, command FROM jobs WHERE \{live} AND \{seen} IN ('queued', 'lost')"

///|
/// The job of an id, when a claim may take it.
let named : String = "\{eligible} AND id = ?"

///|
/// The oldest job a claim may take, the first `jobs_live` reaches: nothing
/// is sorted, however many wait (docs/adr/0073).
let oldest : String = "\{eligible} ORDER BY id LIMIT 1"

///|
/// How many jobs run, their lease not past, counted no further than a
/// number: the read ends at the job that reaches it, however many live jobs
/// come after (docs/adr/0076).
let running_up_to : String = "SELECT COUNT(*) FROM (SELECT 1 FROM jobs WHERE \{live} AND \{seen} = 'running' LIMIT ?)"

///|
/// Takes a job to run for the runner `pid`: `id` when it is queued or lost,
/// else the oldest job queued or lost, while fewer run than the store's
/// config allows, or, when it holds 0, half the online `cores`; its lease
/// set. The cores are asked for (`Probe`) only when they decide: a job
/// waits and another runs.
fn claim(
  store : @db.Store,
  id : String?,
  pid : Int32,
  cores : Int32?,
) -> Claim raise {
  let wanted = match id {
    Some(id) => Some(key(id))
    None => None
  }
  let (taken, _) = store.write(dry_run=false, tx => {
    let asked = match wanted {
      Some(id) => tx.query(named, [Int64(id)])
      None => []
    }
    let rows = if asked.is_empty() { tx.query(oldest, []) } else { asked }
    guard rows.get(0) is Some(row) else { return Nothing }
    let configured = tx.query(
      "SELECT value FROM store_config WHERE key = 'jobs_max'",
      [],
    )[0].int(0)
    // How many may run, and what a claim finds once as many do: with the
    // cores unread, one may whatever they are, and past it they decide.
    let (max, full) = if configured > 0 {
      (configured, Nothing)
    } else {
      match cores {
        Some(cores) => (half(cores), Nothing)
        None => (1, Probe)
      }
    }
    if tx.query(running_up_to, [Int(max)])[0].int(0) >= max {
      return full
    }
    let id = row.int64(0)
    tx.execute(
      "UPDATE jobs SET status = 'running', runner = ?, " +
      "lease_until = \{now} + (SELECT value FROM store_config WHERE key = 'job_lease_ms') " +
      "WHERE id = ?",
      [Int(pid), Int64(id)],
    )
    Taken(id.to_string(), @json.parse(row.text(1)))
  })
  taken
}

///|
/// The lease of the store's config, in milliseconds.
fn lease(store : @db.Store) -> Int32 raise {
  store.read(tx => {
    tx.query("SELECT value FROM store_config WHERE key = 'job_lease_ms'", [])[0].int(
      0,
    )
  })
}

///|
/// Beats the lease of the job `id`, while its runner `pid` holds it: one
/// that expired unseen, as over a host's sleep, is that runner's again;
/// one canceled or taken over by another runner stays so.
pub fn beat(store : @db.Store, id : String, pid : Int32) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE jobs SET lease_until = \{now} + (SELECT value FROM store_config WHERE key = 'job_lease_ms') " +
      "WHERE id = ? AND runner = ? AND status = 'running'",
      [Int64(key(id)), Int(pid)],
    )
  })
  |> ignore
}

///|
/// Ends the job `id` its runner `pid` ran: `done` with `answer`, `canceled`,
/// or `failed` for `why`; unless another runner took it on since.
fn finish(
  store : @db.Store,
  id : String,
  pid : Int32,
  status : String,
  answer : Json?,
  why : String?,
) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE jobs SET status = CASE WHEN status = 'canceled' THEN 'canceled' ELSE ? END, " +
      "answer = ?, why = ?, lease_until = NULL WHERE id = ? AND runner = ?",
      [
        Text(status),
        match answer {
          Some(answer) => Text(answer.stringify())
          None => Null
        },
        match why {
          Some(why) => Text(why)
          None => Null
        },
        Int64(key(id)),
        Int(pid),
      ],
    )
  })
  |> ignore
}

///|
/// Runs jobs in this process, the runner `pid`: the job `id` when it is
/// queued or lost, then, as each ends, the next queued or lost, until none
/// is left or as many run as may. `perform` runs a job's command, given its
/// JSON, and answers its answer's; the lease is beaten meanwhile. A job
/// canceled ends `canceled`; one lost in a step that cannot be repeated, or
/// whose `perform` raised, `failed`, saying why; one handed over
/// (`Job::hand_over`) is left to its taker, and this runner stops. Answers
/// the ids of the jobs it ran.
pub async fn run(
  store : @db.Store,
  id : String?,
  pid~ : Int32,
  perform : async (Job, Json) -> Json,
) -> Array[String] {
  drain(store, id, pid, perform, online_cores)
}

///|
/// `run`, the online cores read by `cores`, afresh for each claim they
/// decide.
async fn drain(
  store : @db.Store,
  id : String?,
  pid : Int32,
  perform : async (Job, Json) -> Json,
  cores : () -> Int32,
) -> Array[String] {
  let ran = []
  let mut next = id
  for ;; {
    let taken = match claim(store, next, pid, None) {
      Probe => claim(store, next, pid, Some(cores()))
      taken => taken
    }
    guard taken is Taken(id, command) else { break }
    next = None
    ran.push(id)
    let every = if lease(store) / 4 < 10 { 10 } else { lease(store) / 4 }
    let mut ended = ("done", None, None)
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        for ;; {
          @async.sleep(every)
          beat(store, id, pid)
        }
      })
      ended = ("done", Some(perform({ store, id, }, command)), None) catch {
        Canceled => ("canceled", None, None)
        Handed => ("handed", None, None)
        Unrepeatable(step) =>
          (
            "failed",
            None,
            Some("lost in the step `\{step}`, which cannot be repeated"),
          )
        error => ("failed", None, Some(error.to_string()))
      }
    })
    let (status, answer, why) = ended
    if status == "handed" {
      break
    }
    finish(store, id, pid, status, answer, why)
  }
  ran
}

///|
/// Spawns `exe` with `args` detached, as a job's runner: it outlives this
/// process, reads nothing and writes nowhere, and no one waits for it.
/// It leads a session of its own (setsid(2)), with no controlling terminal,
/// before this returns: a caller whose process group is killed as it ends,
/// or whose terminal hangs up, as an agent's tool command is, ends it not.
pub async fn spawn(exe : String, args : Array[String]) -> Unit {
  @process.run(
    "perl",
    ["-MPOSIX", "-e", detach, exe, ..args],
    stdin=Empty,
    stdout=Discard,
    stderr=Discard,
    accepted_exit_code=_ => true,
  )
  |> ignore
}

///|
/// perl, which macOS and Linux have, for setsid(2): the runner forked, its
/// session made, its stdio at /dev/null and `exec`ed; the parent returns once
/// the pipe closes on that exec (perl marks it close-on-exec), so the runner
/// is in its session before the caller can end.
let detach : String =
  #|pipe(my $r, my $w) or exit 1;
  #|my $pid = fork() // exit 1;
  #|if ($pid) { close $w; sysread($r, my $b, 1); exit 0 }
  #|close $r;
  #|POSIX::setsid();
  #|open STDIN, '<', '/dev/null';
  #|open STDOUT, '>', '/dev/null';
  #|open STDERR, '>', '/dev/null';
  #|exec @ARGV;
  #|exit 127;
