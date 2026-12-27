///|
/// Who runs a command: the agent.
let by_the_agent : String = "Run by the agent"

///|
/// The binary's commands, each answering its help.
enum Command {
  Doctor
  Mandate
  Runner
  Briefing
  Changes
  Db
  Briefs
  Monitor
  Job
  Help
}

///|
impl @help.Command for Command with fn help(self) {
  match self {
    Briefing => briefing_help()
    Runner => runner_help()
    Mandate => mandates()
    Doctor =>
      @help.CommandHelp::new(
        "doctor",
        group=by_the_agent,
        text=(
          #|Says whether this machine can run `moontractor`: opens the store, migrating it, and changes nothing else.
          #|
          #|Answers `{"findings": [{"finding": "…", "fix": "…"}]}`, empty when there is nothing to fix.
        ),
      )
    Changes =>
      @help.CommandHelp::new(
        "changes",
        group=by_the_agent,
        text=(
          #|Lists the store's changes after a cursor: reads the store, changes nothing.
          #|
          #|Every write that changed something appends one change per thing it changed, in its own transaction; a read answers the store's cursor beside its data. Read once whole, then `moontractor changes --since <its cursor>`, missing no change and seeing none twice.
          #|
          #|Answers `{"changes": [{"cursor": "…", "at": "…", "kind": "…", "id": "…", "from": … | null, "to": … | null}], "cursor": "…"}`: `from` is the thing's JSON before, `to` after, `null` for one created or deleted. Changes are kept for the retention the store's `store_config` holds, 30 days unless set; a `--since` older than that is refused `cursor_expired`.
          #|
          #|With `--follow` it prints each change as `{"event": <change>}` as its write commits, the store read again every 20 ms, until its reader closes it (`| head -1`).
        ),
        args=[
          @help.Arg::option(
            "since",
            help="A cursor `moontractor` answered; opaque. Every change kept when not given.",
            value_name="CURSOR",
            field=Optional(Text),
          ),
          @help.Arg::flag(
            "follow",
            help="Print each change as its write commits, until the reader closes it.",
            field=Switch,
          ),
        ],
        stream=true,
      )
    Db =>
      @help.CommandHelp::new(
        "db",
        group=by_the_agent,
        text=(
          #|Answers the store whole, so it is never a file only `moontractor` understands: reads it, changes nothing.
          #|
          #|`moontractor db export` answers `{"version": 1, "tables": {"<table>": [{"<column>": …}]}}`, `version` the schema's, every table by its rows.
        ),
        args=[
          @help.Arg::positional("verb", help="What of the store.", values=[
            ("export", "The whole store as JSON."),
          ]),
        ],
      )
    Briefs =>
      @help.CommandHelp::new(
        "briefs",
        group=by_the_agent,
        text=(
          #|Read one mandate ID per line from stdin. For each, emit an event with its line number, current local brief and cursor. End with the number of lines and bytes read. A malformed ID stops the stream with bad_input.
        ),
        stream=true,
      )
    Monitor =>
      @help.CommandHelp::new(
        "monitor",
        group=by_the_agent,
        text=(
          #|Sample the local store on a timer, including deadline changes while agents are away. Each event gives the step number and counts of ready and expired mandates. This job observes only.
          #|
          #|Each invocation queues a new job and answers with its job ID and queued status. Use `moontractor job follow <id>` to read its events. With `--wait`, answer with the number of samples taken, or the job state and timed_out on timeout (exit 19).
        ),
        args=[
          @help.Arg::option(
            "interval-ms",
            help="Milliseconds between samples and before the first.",
            default="60000",
            field=Whole,
          ),
          @help.Arg::option(
            "steps",
            help="How many steps.",
            value_name="N",
            default="3",
            field=Whole,
          ),
          @help.Arg::flag("wait", help="Wait for the job's answer."),
          @help.Arg::option(
            "timeout",
            help="With `--wait`, how long to wait at most.",
            value_name="SECONDS",
          ),
        ],
      )
    Job =>
      @help.CommandHelp::new(
        "job",
        group=by_the_agent,
        text=(
          #|The jobs: each a row of the store, run by a process of its own.
          #|
          #|`list` answers `{"jobs": [<state>]}`, a state `{"job": "<id>", "status": "…", "command": {…}}` with `answer` once done and `why` once failed; its status `queued`, `running`, `lost` (its runner stopped beating its lease), `done`, `canceled` or `failed`. `show` answers one's state; `cancel` cancels it, `resume` queues a lost one again and spawns its runner; both answer its state. `wait` answers its command's answer once it has one, and a lost one's state; `--timeout` bounds it, as `monitor --wait` does. `follow` prints each event as `{"event": …}`, then that answer. `run` is the runner, which `moontractor` spawns itself: it runs the job, then the next queued, and prints nothing; once its store's file is gone or replaced it ends, refused `bad_store`, and says so on stderr.
        ),
        args=[
          @help.Arg::positional(
            "verb",
            help="What of the jobs.",
            values=[
              ("list", "Every job."),
              ("show", "The job's state."),
              ("wait", "Its answer, once it has one."),
              ("follow", "Its events, then its answer."),
              ("cancel", "Cancel it."),
              ("resume", "Queue a lost job again."),
              ("run", "Run it, here: the runner."),
            ],
            own=["run"],
          ),
          @help.Arg::positional(
            "id",
            help="The job's id; `list` takes none, `run` takes the oldest queued without one.",
            required=false,
            field=Text,
            verbs=["show", "wait", "follow", "cancel", "resume"],
          ),
          @help.Arg::option(
            "timeout",
            help="For `wait`, how long to wait at most.",
            value_name="SECONDS",
            field=Optional(Whole),
            verbs=["wait"],
          ),
        ],
        stream=true,
      )
    Help =>
      @help.CommandHelp::new(
        "help",
        group=by_the_agent,
        text="Shows one topic of this manual, or all of it.",
        args=[
          @help.Arg::positional(
            "topic",
            help="The topic, or `all` for the whole manual; none answers the index.",
            required=false,
          ),
        ],
        request=false,
      )
  }
}

///|
/// The binary's manual, assembled from the help written on each type.
fn manual() -> @help.Help[Command] {
  @help.Help::new(
    @core.binary,
    text=(
      #|Moon Tractor helps agents follow a goal across sessions and verify its outcome and performance. Use `moontractor mandate --help` to create, pick up, steer and validate local work. No repository or tracker is needed. For a cross-repository briefing see `moontractor briefing --help`. For opt-in unattended reviews see `moontractor runner --help`.
      #|
      #|It keeps its data in its own SQLite store, `$XDG_DATA_HOME/moontractor/moontractor.db` (`~/.local/share` when unset), or `--db`, or `MOONTRACTOR_DB`; opening it migrates it. Each mandate write is one `BEGIN IMMEDIATE` transaction, and its `--dry-run` runs it and rolls it back. A read answers the store's cursor, which `moontractor changes --since` follows on from.
      #|
      #|Commands answer one JSON object on stdout, with `--json` or without. `--plan` prints Ringmaster tasks instead and stays silent when there are none. Streams emit event lines first. Help and version print text. A refusal is `{"error": "…", "faults": [{"code": "…", "message": "…", "fix": "…"}]}`, its exit code the first fault's; each code is one of:
      #|
      #|{table:refusal}
      #|
      #|Run `moontractor doctor` first on a new host.
    ),
    args=[
      @help.Arg::option(
        "db",
        help="The SQLite store; made, with its directory, when first opened. `$XDG_DATA_HOME/moontractor/moontractor.db` when not given.",
        value_name="PATH",
        env="MOONTRACTOR_DB",
      ),
      @help.Arg::option(
        "jobs",
        help="How many jobs run at once, kept in the store: 0 for half the cores, the default.",
        value_name="N",
        env="MOONTRACTOR_JOBS",
      ),
    ],
    commands=[
      Doctor,
      Mandate,
      Runner,
      Briefing,
      Changes,
      Db,
      Briefs,
      Monitor,
      Job,
      Help,
    ],
  ).table("refusal", @core.Refusal::all())
}

///|
/// Prints `answer` and exits with its code.
fn finish(answer : @core.Answer) -> Unit {
  @output.answer(ToJson::to_json(answer))
  exit(answer)
}

///|
/// Exits with `answer`'s code, once it is printed.
fn exit(answer : @core.Answer) -> Unit {
  let code = answer.exit_code().get()
  if code != 0 {
    @env.exit(code)
  }
}

///|
/// Answers `help`: the index with no topic, else the topic, `all` the whole
/// manual.
fn help(manual : @help.Help[Command], args : @argparse.Matches) -> Unit {
  let topic = value(args, "topic")
  let answer = try {
    if topic == "" {
      manual.index()
    } else {
      manual.topic_help(topic)
    }
  } catch {
    Faults(faults) => return finish(@core.Answer::usage(faults.join("; ")))
  }
  @output.markdown(answer)
}

///|
/// Entry point: parse argv into a `Request`, carry it to `handle`, print its
/// `Answer` with the exit code it derives.
async fn main {
  let argv = @env.args()[1:].to_owned()
  if argv == ["--version"] {
    @output.markdown("\{@core.binary} \{version}")
    return
  }
  let manual = manual()
  match manual.parse(argv, env=@env.get_env_vars()) {
    Answer(text) => @output.markdown(text)
    Refused(why) => finish(@core.Answer::usage(why))
    Run(Help, args) => help(manual, args)
    Run(command, args) if args.flags.get("plan") is Some(true) => {
      guard request(manual, command, args) is Some(request) else { return }
      if request.job() && !limited(args) {
        return
      }
      let timeout = match seconds(args) {
        Ok(timeout) => timeout
        Err(why) => return finish(why)
      }
      match @service.export_plan(request, db=store(args), timeout~) {
        Ok("") => ()
        Ok(plan) => @output.words(plan)
        Err(why) => {
          eprintln(ToJson::to_json(why).stringify())
          exit(why)
        }
      }
    }
    Run(command, args) if command is (Monitor | Runner) =>
      submit(manual, command, args)
    Run(Job, args) => job(manual, args)
    // Every other command: its `Request`, read as its help declares it.
    Run(command, args) => {
      guard request(manual, command, args) is Some(request) else { return }
      if @help.Command::help(command).stream() {
        return stream(request, args)
      }
      finish(@service.handle(request, db=store(args), build=version))
    }
  }
}

///|
/// `command`'s `Request`, read from `args` as its help declares each
/// field; `None` once the refusal of what it lacks is printed.
fn request(
  manual : @help.Help[Command],
  command : Command,
  args : @argparse.Matches,
) -> @core.Request? {
  let refused = match manual.request(command, args) {
    Ok(json) =>
      try {
        return Some(@json.from_json(json))
      } catch {
        error => error.to_string()
      }
    Err(why) => why
  }
  finish(@core.Answer::usage(refused))
  None
}

///|
/// The one value an argument was given; empty when it was given none.
fn value(args : @argparse.Matches, name : String) -> String {
  match args.values.get(name) {
    Some([value, ..]) => value
    _ => ""
  }
}

///|
/// The store's path: `--db` or `MOONTRACTOR_DB`, else in the XDG data directory.
fn store(args : @argparse.Matches) -> String {
  @db.path(value(args, "db"), name=@core.binary, env=@env.get_env_vars())
}

///|
/// Runs the stream command `request`: in this process, on stdin and stdout,
/// each event printed as it happens, then its answer; exits with the
/// answer's code.
async fn stream(request : @core.Request, args : @argparse.Matches) -> Unit {
  let answer = @stream.here((input, events) => {
    @service.handle(request, db=store(args), build=version, input~, events~)
  })
  exit(answer)
}

///|
/// Job commands share one submission and wait path.
async fn submit(
  manual : @help.Help[Command],
  command : Command,
  args : @argparse.Matches,
) -> Unit {
  guard request(manual, command, args) is Some(request) else { return }
  if request.job() && !limited(args) {
    return
  }
  if request is Monitor(steps~, interval_ms~) &&
    (steps <= 0 || interval_ms <= 0) {
    return finish(
      @core.Answer::usage(
        "give positive whole numbers for --steps and --interval-ms",
      ),
    )
  }
  let timeout = match seconds(args) {
    Ok(value) => value
    Err(why) => return finish(why)
  }
  match @service.handle(request, db=store(args), build=version) {
    Queued(job~) if args.flags.get("wait") is Some(true) =>
      stream(Job(Wait(id=job, timeout~)), args)
    answer => finish(answer)
  }
}

///|
/// `job <verb> [<id>]`: `run` here, the runner; every other verb as a stream,
/// here or on the server `--server` names.
async fn job(manual : @help.Help[Command], args : @argparse.Matches) -> Unit {
  guard limited(args) else { return }
  let id = value(args, "id")
  let verb = value(args, "verb")
  if verb == "run" {
    let refused = @service.run(
      if id == "" {
        None
      } else {
        Some(id)
      },
      db=store(args),
      build=version,
    )
    if refused is Some(answer) {
      finish(answer)
    }
    return
  }
  if seconds(args) is Err(why) {
    return finish(why)
  }
  guard request(manual, Job, args) is Some(request) else { return }
  stream(request, args)
}

///|
/// Keeps `--jobs` (`MOONTRACTOR_JOBS`) in the store when it is given, run here;
/// with `--server`, the server's store keeps its own. Answers whether the
/// command goes on: a refusal is printed.
async fn limited(args : @argparse.Matches) -> Bool {
  let jobs = value(args, "jobs")
  if jobs == "" {
    return true
  }
  guard whole(jobs) is Some(n) && n >= 0 else {
    finish(
      @core.Answer::usage("`--jobs` is a whole number, 0 for half the cores"),
    )
    return false
  }
  match @service.limit(n, db=store(args)) {
    Some(refused) => {
      finish(refused)
      false
    }
    None => true
  }
}

///|
/// `--timeout`: none when not given, or why not.
fn seconds(args : @argparse.Matches) -> Result[Int32?, @core.Answer] {
  match value(args, "timeout") {
    "" => Ok(None)
    text =>
      match whole(text) {
        Some(n) if n >= 0 => Ok(Some(n))
        _ =>
          Err(@core.Answer::usage("`--timeout` is a whole number of seconds"))
      }
  }
}

///|
/// `text` read as a whole number, if it is one.
fn whole(text : String) -> Int32? {
  Some(@string.parse_int(text)) catch {
    _ => None
  }
}
