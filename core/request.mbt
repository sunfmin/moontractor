// tide-cli skeleton 36, 68476f1d85cf5047: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

// Generated from the manual by `MOONTRACTOR_REQUEST=write moon test --target native -p moontractor/cmd/main`: never edit it by hand.

///|
/// A command, as data: what the binary parsed, one variant per command of
/// the manual, each field declared by an argument of the command.
#derive(Eq, Debug)
pub(all) enum Request {
  /// `doctor`, as `--help` says.
  Doctor
  /// `changes`, as `--help` says.
  Changes(since~ : String?, follow~ : Bool)
  /// `db`, as `--help` says.
  Db(DbVerb)
  /// `count`, as `--help` says.
  Count
  /// `tick`, as `--help` says.
  Tick(steps~ : Int32)
  /// `job`, as `--help` says.
  Job(JobVerb)
}

///|
/// The verbs of `db`.
#derive(Eq, Debug)
pub(all) enum DbVerb {
  /// `db export`: The whole store as JSON.
  Export
}

///|
/// The verbs of `job`.
#derive(Eq, Debug)
pub(all) enum JobVerb {
  /// `job list`: Every job.
  List
  /// `job show`: The job's state.
  Show(id~ : String)
  /// `job wait`: Its answer, once it has one.
  Wait(id~ : String, timeout~ : Int32?)
  /// `job follow`: Its events, then its answer.
  Follow(id~ : String)
  /// `job cancel`: Cancel it.
  Cancel(id~ : String)
  /// `job resume`: Queue a lost job again.
  Resume(id~ : String)
}

///|
/// The request as JSON: its command under `command`, its verb under `verb`,
/// its fields beside them, an optional field `null` when `None`.
pub impl ToJson for Request with fn to_json(self) {
  match self {
    Doctor => @help.tagged("doctor", [])
    Changes(since~, follow~) =>
      @help.tagged("changes", [("since", @help.nullable(since)), ("follow", ToJson::to_json(follow))])
    Db(Export) => @help.tagged("db", [], verb="export")
    Count => @help.tagged("count", [])
    Tick(steps~) => @help.tagged("tick", [("steps", ToJson::to_json(steps))])
    Job(List) => @help.tagged("job", [], verb="list")
    Job(Show(id~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id))], verb="show")
    Job(Wait(id~, timeout~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id)), ("timeout", @help.nullable(timeout))], verb="wait")
    Job(Follow(id~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id))], verb="follow")
    Job(Cancel(id~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id))], verb="cancel")
    Job(Resume(id~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id))], verb="resume")
  }
}

///|
/// The request `json` holds, every key known: what [ToJson] writes, an
/// optional field or a flag also left out.
pub impl @json.FromJson for Request with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  let request : Request = match (fields.command(), fields.verb()) {
    ("doctor", None) => Doctor
    ("changes", None) =>
      Changes(since=fields.optional("since"), follow=fields.or("follow", false))
    ("db", Some("export")) => Db(Export)
    ("count", None) => Count
    ("tick", None) => Tick(steps=fields.or("steps", 3))
    ("job", Some("list")) => Job(List)
    ("job", Some("show")) => Job(Show(id=fields.need("id")))
    ("job", Some("wait")) =>
      Job(Wait(id=fields.need("id"), timeout=fields.optional("timeout")))
    ("job", Some("follow")) => Job(Follow(id=fields.need("id")))
    ("job", Some("cancel")) => Job(Cancel(id=fields.need("id")))
    ("job", Some("resume")) => Job(Resume(id=fields.need("id")))
    (command, verb) => raise fields.unknown(command, verb)
  }
  fields.end()
  request
}
