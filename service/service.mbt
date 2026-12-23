///|
/// The tables the runtime keeps beside the tool's own, which opening the
/// store makes.
let tables : String = @jobs.tables

///|
/// Column `i` of `r` as JSON, `null` for `NULL`: a parsed JSON value, a
/// number, or text.
fn json_at(r : @moondb.Row, i : Int32) -> Json raise {
  if r.is_null(i) {
    Json::null()
  } else {
    @json.parse(r.text(i))
  }
}

///|
fn number_at(r : @moondb.Row, i : Int32) -> Json raise {
  if r.is_null(i) {
    Json::null()
  } else {
    Json::number(r.int64(i).to_double())
  }
}

///|
fn text_at(r : @moondb.Row, i : Int32) -> Json raise {
  if r.is_null(i) {
    Json::null()
  } else {
    Json::string(r.text(i))
  }
}

///|
fn opt_text(r : @moondb.Row, i : Int32) -> String? raise {
  if r.is_null(i) {
    None
  } else {
    Some(r.text(i))
  }
}

///|
fn opt_int(r : @moondb.Row, i : Int32) -> Int32? raise {
  if r.is_null(i) {
    None
  } else {
    Some(r.int(i))
  }
}

///|
fn opt_int64(r : @moondb.Row, i : Int32) -> Int64? raise {
  if r.is_null(i) {
    None
  } else {
    Some(r.int64(i))
  }
}

///|
/// Rows modified by the preceding statement in `tx`.
fn changes(tx : @db.Tx) -> Int32 raise {
  tx.query("SELECT changes()", [])[0].int(0)
}

///|
/// Parse JSON, returning `Json::null()` on malformed input.
fn parse_json(text : String) -> Json {
  @json.parse(text) catch {
    _ => Json::null()
  }
}

///|
/// First line of trimmed diagnostics text.
fn first_line(text : String) -> String {
  text.trim().split("\n").next().map_or("", l => l.to_owned())
}

///|
/// Answers every command: the one function the binary carries a `Request` to.
/// It opens the store at `db` on this machine, migrating it, answers the
/// request from it, and holds nothing after. A read answers in one
/// transaction (`store.read`), a write in one `BEGIN IMMEDIATE` transaction
/// that records each change (`store.write`).
/// A stream command reads `input` a chunk at a time and emits on `events`;
/// the others do neither. `build` is the version of the binary answering,
/// which runner status sets beside each runner job's (docs/adr/0019).
pub async fn handle(
  request : @core.Request,
  db~ : String,
  build~ : String,
  input~ : &@io.BinaryReader = @stream.nothing(),
  events~ : @stream.Events = @stream.Events::discard(),
) -> @core.Answer {
  try {
    let store = @db.open(db, migrations=@core.migrations, tables~)
    defer store.close()
    match request {
      Doctor => Doctor(findings=[])
      Changes(since~, follow=true) => follow(store, since, events)
      Changes(since~, follow=false) => {
        let (changes, cursor) = store.changes(since)
        Changes(
          changes=FixedArray::from_array(
            changes.map(change => change.stringify()),
          ),
          cursor~,
        )
      }
      Db(Export) => Exported(store=store.dump().stringify())
      Briefing(verb) => {
        let answer = briefing(store, verb)
        if verb is (Follow(..) | Alert(..)) {
          wake_watcher(store, db)
        }
        answer
      }
      Mandate(Create(id~, dry_run=false, ..) as verb) => {
        let answer = mandate(store, verb)
        // The conversation that created it, if it runs in Rex, is its
        // origin (docs/adr/0013); a retry binds nothing again.
        guard answer is Handoff(body~) &&
          @json.parse(body) is Object(fields) &&
          fields.get("changed") is Some(True) &&
          origin_at_create(store, id) is Some(origin) else {
          return answer
        }
        fields["origin"] = origin
        Handoff(body=Json::object(fields).stringify())
      }
      Mandate(verb) => mandate(store, verb)
      Briefs => briefs(store, input, events)
      Monitor(..) | Runner(Once | Start) => queued(store, request, db)
      Runner(verb) => {
        let answer = control(store, verb, build, db)
        if verb is (Enable(..) | Bind(..)) {
          wake_watcher(store, db)
        }
        answer
      }
      Job(verb) => job(store, verb, events, db)
    }
  } catch {
    error => refused(error, db)
  }
}

///|
/// How often `changes --follow` reads the store again, in milliseconds.
const POLL : Int32 = 20

///|
/// `changes --follow`: each change after `since` emitted, `{"event":
/// <change>}`, as its write commits, the store read again every `POLL` ms,
/// until the stream's reader is gone.
async fn follow(
  store : @db.Store,
  since : String?,
  events : @stream.Events,
) -> @core.Answer raise @db.StoreError {
  let mut since = since
  for ;; {
    let (changes, cursor) = store.changes(since)
    for change in changes {
      events.emit(change) catch {
        Closed => return closed()
      }
    }
    since = Some(cursor)
    if changes.is_empty() {
      @async.sleep(POLL)
    }
  }
}

///|
/// The answer refusing for `error`, the store at `db`.
fn refused(error : Error, db : String) -> @core.Answer {
  match error {
    @jobs.NoJob(id) =>
      @core.Answer::refuse(
        NoJob,
        "no job has the id `\{id}`",
        "run `\{@core.binary} job list` for the jobs there are",
      )
    @jobs.NotLost(id~, status~) =>
      @core.Answer::refuse(
        NotLost,
        "the job `\{id}` is \{status}, not lost",
        "resume only a lost job; `\{@core.binary} job wait \{id}` waits for this one",
      )
    @jobs.Homeless(db) =>
      @core.Answer::refuse(
        BadStore,
        "the store `\{db}` is gone, or another stands in its place: its runner ends",
        "start the work again on the store there is",
      )
    @db.Newer(version~, known~) =>
      @core.Answer::refuse(
        StoreNewer,
        "the store `\{db}` is at version \{version}; this `\{@core.binary}` knows up to \{known}",
        "upgrade `\{@core.binary}`: an older one never writes it",
      )
    @db.Expired(since~) =>
      @core.Answer::refuse(
        CursorExpired,
        "the changes after the cursor `\{since}` are no longer kept",
        "read the store whole again, then follow on from the cursor it answers",
      )
    @db.NotACursor(since) =>
      @core.Answer::usage(
        "`\{since}` is not a cursor `\{@core.binary}` handed out",
      )
    @db.Failed(why) =>
      @core.Answer::refuse(
        BadStore,
        "the store `\{db}` cannot be opened, read or written: \{why}",
        "check its directory is writable, or point `--db` at another file",
      )
    error =>
      @core.Answer::refuse(
        BadStore,
        "the store `\{db}` cannot be read or written: \{error}",
        "check its directory is writable, or point `--db` at another file",
      )
  }
}

///|
/// Queues the job command `request` as a job of the store at `db`, spawns
/// its runner, and answers at once.
async fn queued(
  store : @db.Store,
  request : @core.Request,
  db : String,
) -> @core.Answer {
  let id = @jobs.queue(store, ToJson::to_json(request))
  spawn(id, db)
  Queued(job=id)
}

///|
/// Spawns the runner of the job `id`, detached: this binary, `job run <id>`
/// on the store at `db`, the same whether the CLI or `serve` spawns it.
async fn spawn(id : String, db : String) -> Unit {
  @jobs.spawn(@env.args()[0], ["job", "run", id, "--db", db])
}

///|
/// Answers `job <verb>`.
async fn job(
  store : @db.Store,
  verb : @core.JobVerb,
  events : @stream.Events,
  db : String,
) -> @core.Answer {
  match verb {
    List =>
      Jobs(
        jobs=FixedArray::from_array(
          @jobs.list(store).map(job => ToJson::to_json(job).stringify()),
        ),
      )
    Show(id~) => stated(@jobs.state(store, id))
    Cancel(id~) => stated(@jobs.cancel(store, id))
    Resume(id~) => {
      let state = @jobs.requeue(store, id)
      spawn(id, db)
      stated(state)
    }
    Wait(id~, timeout~) => watch(store, id, None, timeout)
    Follow(id~) => watch(store, id, Some(events), None)
  }
}

///|
/// The answer of a job's state.
fn stated(state : @jobs.State) -> @core.Answer {
  JobState(state=ToJson::to_json(state).stringify())
}

///|
/// The answer of the job `state` once it has one: its command's own when
/// done, a refusal when canceled or failed; else its state, a lost one's
/// among them.
fn ended(state : @jobs.State) -> @core.Answer? raise {
  match (state.status, state.answer) {
    ("done", Some(answer)) => Some(@json.from_json(answer))
    ("canceled", _) =>
      Some(
        @core.Answer::refuse(
          Canceled,
          "the job `\{state.id}` was canceled",
          "run its command again to run it",
        ),
      )
    ("failed", _) =>
      Some(
        @core.Answer::refuse(
          JobFailed,
          "the job `\{state.id}` failed: \{state.why.unwrap_or("")}",
          "run its command again",
        ),
      )
    ("lost", _) => Some(stated(state))
    _ => None
  }
}

///|
/// How long `job wait` reads a job's state every `POLL / 2` ms before it
/// keeps to `POLL`, in milliseconds (docs/adr/0043).
const QUICK : Int32 = 2000

///|
/// `job wait` and `job follow`: each event of the job emitted on `events` as
/// its runner keeps it, then its answer once it has one, or its state once
/// it is lost; past `timeout` seconds, its state, `timed_out`. With no
/// `events`, as `job wait`, it reads only the state, every `POLL / 2` ms for
/// its first `QUICK` ms, then every `POLL`: a short job's answer comes
/// sooner, and no more reads are made a second than with its events.
async fn watch(
  store : @db.Store,
  id : String,
  events : @stream.Events?,
  timeout : Int32?,
) -> @core.Answer {
  let mut after = 0L
  let mut waited = 0
  for ;; {
    // Its state before its events: once it has ended, they are all kept.
    let state = @jobs.state(store, id)
    if events is Some(events) {
      let (kept, last) = @jobs.events(store, id, after)
      after = last
      for event in kept {
        events.emit(event) catch {
          Closed => return closed()
        }
      }
    }
    if ended(state) is Some(answer) {
      return answer
    }
    if timeout is Some(seconds) && waited >= seconds * 1000 {
      return TimedOut(state=ToJson::to_json(state).stringify())
    }
    let pause = if events is None && waited < QUICK { POLL / 2 } else { POLL }
    @async.sleep(pause)
    waited += pause
  }
}

///|
/// Runs jobs in this process, `job run [<id>]`: the job `id` when it is
/// queued or lost, then the next queued, until none is left or as many run
/// as may (`tide-cli help jobs`). Prints nothing: each job's answer is kept
/// in the store at `db`. Answers a refusal only when the store cannot be
/// opened, or once it is gone or another stands in its place, which it also
/// says on stderr (docs/adr/0068). `build` is this binary's version, which each runner job records
/// as it begins (docs/adr/0019).
pub async fn run(id : String?, db~ : String, build~ : String) -> @core.Answer? {
  try {
    let store = @db.open(db, migrations=@core.migrations, tables~)
    defer store.close()
    @jobs.while_home(db, () => {
      @jobs.run(store, id, pid=@jobs.pid(), (job, command) => {
        perform(job, @json.from_json(command), db, build)
      })
      |> ignore
    })
    None
  } catch {
    error => {
      let answer = refused(error, db)
      if error is @jobs.Homeless(_) && answer is Refused(faults~, ..) {
        eprintln("\{@core.binary}: \{faults[0].message}")
      }
      Some(answer)
    }
  }
}

///|
/// Runs the job command `request` as the job `job`, each step checkpointed
/// in the store: its answer's JSON.
async fn perform(
  job : @jobs.Job,
  request : @core.Request,
  db : String,
  build : String,
) -> Json {
  let answer : @core.Answer = match request {
    Runner(Once) => drive(job, false, db, build)
    Runner(Start) => drive(job, true, db, build)
    Monitor(steps~, interval_ms~) => {
      for i in 1..<=steps {
        job.step("monitor \{i}", () => {
          job.sleep(interval_ms)
          let items = job.store.read(mandates)
          let count = (status : String) => {
            ToJson::to_json(items.filter(b => b.status == status).length())
          }
          job.emit({
            "step": ToJson::to_json(i),
            "ready": count("ready"),
            "expired": count("expired"),
          })
        })
      }
      Monitored(steps~)
    }
    _ => @core.Answer::usage("`\{@core.binary} job run` runs a job's command")
  }
  ToJson::to_json(answer)
}

///|
/// Keeps `n` in the store at `db` as how many jobs run at once: `--jobs`,
/// or `MOONTRACTOR_JOBS`.
pub async fn limit(n : Int32, db~ : String) -> @core.Answer? {
  try {
    let store = @db.open(db, migrations=@core.migrations, tables~)
    defer store.close()
    @jobs.limit(store, n)
    None
  } catch {
    error => Some(refused(error, db))
  }
}

///|
/// Read one ID at a time. A lookup shares the same snapshot rules as show.
async fn briefs(
  store : @db.Store,
  input : &@io.BinaryReader,
  events : @stream.Events,
) -> @core.Answer {
  let mut lines = 0L
  let mut bytes = 0L
  while input.read_until(b"\n", include_delimiter=true) is Some(line) {
    bytes += line.length().to_int64()
    lines += 1
    let id = @utf8.decode(line) catch { _ => "" }
    let id = id.trim_end(chars="\r\n").to_owned()
    if id == "" || id.contains("\u0000") {
      return @core.Answer::refuse(
        BadInput,
        "invalid ID on line \{lines}",
        "write one UTF-8 mandate ID per line",
      )
    }
    let answer = mandate(store, Show(id~))
    if answer is Refused(..) {
      return answer
    }
    let event = ToJson::to_json(answer)
    if event is Object(fields) {
      fields["lines"] = Json::number(lines.to_double())
    }
    events.emit(event) catch {
      Closed => return closed()
    }
  }
  Streamed(lines~, bytes~)
}

///|
/// The answer of a stream whose reader is gone, which no one reads.
fn closed() -> @core.Answer {
  @core.Answer::refuse(
    Closed,
    "the stream's reader closed it before its answer",
    "read a stream to its last line, its answer",
  )
}
