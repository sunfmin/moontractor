///|
/// The binary's name, as its messages write it.
pub let binary : String = "moontractor"

///|
/// Whether `request` runs as a job: answered at once, run by a process of
/// its own. Declared here, once; the command's help says so.
pub fn Request::job(self : Request) -> Bool {
  self is Monitor(..) || self is Runner(Once | Start)
}

///|
/// What `doctor` found, and the line that fixes it.
#derive(Eq, Debug)
pub(all) struct Finding {
  finding : String
  fix : String
}

///|
/// Why `moontractor` refused a command.
#derive(Eq, Debug)
pub(all) enum Refusal {
  /// The arguments do not parse.
  Usage
  Conflict
  Unverified
  /// The store cannot be opened, read or written.
  BadStore
  /// The store is at a version newer than this binary knows.
  StoreNewer
  /// `changes --since` names a cursor older than the changes kept.
  CursorExpired
  /// A stream's reader closed it before its answer.
  Closed
  /// A stream's input is not what it reads.
  BadInput
  /// No job has the id.
  NoJob
  /// `job resume` names a job that is not lost.
  NotLost
  /// The job was canceled.
  Canceled
  /// The job failed.
  JobFailed
}

///|
/// Every refusal, in the order the manual lists them.
pub fn Refusal::all() -> Array[Refusal] {
  [
    Usage,
    Conflict,
    Unverified,
    BadStore,
    StoreNewer,
    CursorExpired,
    Closed,
    BadInput,
    NoJob,
    NotLost,
    Canceled,
    JobFailed,
  ]
}

///|
pub impl @help.Table for Refusal with fn code(self) {
  match self {
    Conflict => "conflict"
    Unverified => "unverified"
    Usage => "usage"
    BadStore => "bad_store"
    StoreNewer => "store_newer"
    CursorExpired => "cursor_expired"
    Closed => "closed"
    BadInput => "bad_input"
    NoJob => "no_job"
    NotLost => "not_lost"
    Canceled => "canceled"
    JobFailed => "job_failed"
  }
}

///|
pub impl @help.Table for Refusal with fn help(self) {
  match self {
    Conflict =>
      "The key, revision or mandate state conflicts with this write. Read the brief again."
    Unverified => "Validation is missing. Report evidence for each criterion."
    Usage =>
      "The arguments do not parse: the message names what is wrong, and the command's `--help` says what it takes."
    BadStore =>
      "The store (`--db`, `MOONTRACTOR_DB`) cannot be opened, read or written: the message names the file and SQLite's reason."
    StoreNewer =>
      "The store is at a version newer than this binary knows: upgrade `moontractor`; an older binary never writes it."
    CursorExpired =>
      "`changes --since` names a cursor older than the changes the store keeps: read the store whole again, then follow on from the cursor it answers."
    Closed =>
      "The reader of a stream's output closed it before its answer, such as `| head -1`: the command stopped there, and printed nothing more."
    BadInput =>
      "A stream's input is not what it reads: the message says where. `briefs` reads text, which holds no NUL byte."
    NoJob => "No job has the id: `moontractor job list` lists them."
    NotLost =>
      "`job resume` names a job that is not lost: only a job whose runner stopped beating its lease is resumed."
    Canceled =>
      "The job was canceled by `job cancel`: it stopped at its next step."
    JobFailed =>
      "The job failed, and the message says why: one lost in a step that cannot be repeated (a payment, a message sent) fails, its fix to run its command again."
  }
}

///|
/// One reason a command was refused: its code, what happened, its fix.
#derive(Eq, Debug)
pub(all) struct Fault {
  code : Refusal
  message : String
  fix : String
}

///|
/// What a command answers: the one JSON object it prints. Its lists are
/// `FixedArray`s: `moon prove` 0.1.20261207 cannot read an `Array` in an
/// enum's payload.
#derive(Eq, Debug)
pub(all) enum Answer {
  /// `doctor`'s answer: each finding with its fix.
  Doctor(findings~ : FixedArray[Finding])
  /// `changes`' answer: each change after `--since`, and the store's cursor
  /// to follow on from. Each change is its JSON as text: `moon prove`
  /// cannot read a `Json`.
  Changes(changes~ : FixedArray[String], cursor~ : String)
  /// `db export`'s answer: the whole store, its JSON as text.
  Exported(store~ : String)
  /// Read or receipt from the mandate log, as JSON text.
  Handoff(body~ : String)
  /// The stream totals.
  Streamed(lines~ : Int64, bytes~ : Int64)
  /// A job command's answer, at once: the job, queued.
  Queued(job~ : String)
  /// A job's state, its JSON as text: `job show`, `cancel` and `resume`.
  JobState(state~ : String)
  /// A `wait` that timed out: the job's state, its JSON as text, with
  /// `"timed_out": true`.
  TimedOut(state~ : String)
  /// `job list`'s answer: every job's state, each its JSON as text.
  Jobs(jobs~ : FixedArray[String])
  /// `monitor`'s answer: the steps it ran.
  Monitored(steps~ : Int32)
  /// A refusal, naming every fault at once.
  Refused(error~ : String, faults~ : FixedArray[Fault])
}

///|
/// An exit code: 0 for an answer, 1 to 125 for a refusal, so it never reads
/// as a signal or a shell's own code. Its one constructor checks the bound.
#derive(Eq, Debug)
pub struct ExitCode {
  code : Int32
}

///|
/// The only way to make an exit code: `moon prove` refuses one past 125.
pub fn ExitCode::new(
  code : Int32,
) -> ExitCode where {
  proof_require: 0 <= code && code <= 125,
} {
  { code, }
}

///|
/// The code, for the process to exit with.
pub fn ExitCode::get(self : ExitCode) -> Int32 {
  self.code
}

///|
/// The exit code a command refused for this reason exits with.
pub fn Refusal::exit_code(
  self : Refusal,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Conflict => ExitCode::new(20)
    Unverified => ExitCode::new(21)
    Usage => ExitCode::new(2)
    BadStore => ExitCode::new(3)
    StoreNewer => ExitCode::new(4)
    CursorExpired => ExitCode::new(5)
    Closed => ExitCode::new(13)
    BadInput => ExitCode::new(14)
    NoJob => ExitCode::new(15)
    NotLost => ExitCode::new(16)
    Canceled => ExitCode::new(17)
    JobFailed => ExitCode::new(18)
  }
}

///|
/// The answer when the arguments did not parse: `message` says why.
pub fn Answer::usage(message : String) -> Answer {
  Answer::refuse(
    Usage,
    message,
    "run `\{binary} --help`, then the command with what it takes",
  )
}

///|
/// The answer refusing for `code`: `message` says what happened, `fix` what
/// to do.
pub fn Answer::refuse(code : Refusal, message : String, fix : String) -> Answer {
  Refused(error=message, faults=[{ code, message, fix, }])
}

///|
/// The exit code: derived here, from the first fault's refusal.
pub fn Answer::exit_code(
  self : Answer,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Refused(faults~, ..) =>
      if faults.length() > 0 {
        faults[0].code.exit_code()
      } else {
        ExitCode::new(1)
      }
    // A wait that timed out: not a refusal, the job's state.
    TimedOut(..) => ExitCode::new(19)
    _ => ExitCode::new(0)
  }
}
