///|
pub impl ToJson for Finding with fn to_json(self) {
  { "finding": ToJson::to_json(self.finding), "fix": ToJson::to_json(self.fix) }
}

///|
pub impl @json.FromJson for Finding with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("finding") is Some(String(finding)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a finding is `{\"finding\", \"fix\"}`")
  }
  { finding, fix, }
}

///|
pub impl ToJson for Refusal with fn to_json(self) {
  Json::string(@help.Table::code(self))
}

///|
pub impl @json.FromJson for Refusal with fn from_json(json, path) {
  guard json is String(code) else { raise path.error("a code is a string") }
  match
    Refusal::all().search_by(refusal => @help.Table::code(refusal) == code) {
    Some(i) => Refusal::all()[i]
    None => raise path.error("no refusal `\{code}`")
  }
}

///|
pub impl ToJson for Fault with fn to_json(self) {
  {
    "code": ToJson::to_json(self.code),
    "message": ToJson::to_json(self.message),
    "fix": ToJson::to_json(self.fix),
  }
}

///|
pub impl @json.FromJson for Fault with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("code") is Some(code) &&
    object.get("message") is Some(String(message)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a fault is `{\"code\", \"message\", \"fix\"}`")
  }
  { code: @json.from_json(code, path~), message, fix, }
}

///|
/// An answer prints its fields alone, with no tag naming it.
pub impl ToJson for Answer with fn to_json(self) {
  match self {
    Doctor(findings~) => { "findings": ToJson::to_json(findings) }
    Changes(changes~, cursor~) =>
      {
        "changes": ToJson::to_json(changes.map(parsed)),
        "cursor": ToJson::to_json(cursor),
      }
    Exported(store~) => parsed(store)
    Handoff(body~) => parsed(body)
    Streamed(lines~, bytes~) =>
      {
        "lines": Json::number(lines.to_double()),
        "bytes": Json::number(bytes.to_double()),
      }
    Queued(job~) => { "job": Json::string(job), "status": "queued" }
    JobState(state~) => parsed(state)
    TimedOut(state~) =>
      match parsed(state) {
        Object(fields) => {
          fields["timed_out"] = Json::boolean(true)
          Json::object(fields)
        }
        state => state
      }
    Jobs(jobs~) => { "jobs": ToJson::to_json(jobs.map(parsed)) }
    Monitored(steps~) => { "samples": Json::number(steps.to_double()) }
    Refused(error~, faults~) =>
      { "error": ToJson::to_json(error), "faults": ToJson::to_json(faults) }
  }
}

///|
/// Reads the first variant whose fields fit.
pub impl @json.FromJson for Answer with fn from_json(json, path) {
  guard json is Object(object) else {
    raise path.error("an answer is an object")
  }
  if object.contains("receipts") ||
    object.contains("changed") ||
    (object.contains("key") && object.contains("status")) ||
    object.contains("runner") ||
    object.contains("mandate") ||
    object.contains("mandates") ||
    object.contains("history") {
    Handoff(body=json.stringify())
  } else if object.get("findings") is Some(findings) {
    Doctor(findings=@json.from_json(findings, path~))
  } else if object.get("changes") is Some(Array(changes)) &&
    object.get("cursor") is Some(String(cursor)) {
    Changes(
      changes=FixedArray::from_array(changes.map(change => change.stringify())),
      cursor~,
    )
  } else if object.get("version") is Some(_) && object.get("tables") is Some(_) {
    Exported(store=json.stringify())
  } else if object.get("lines") is Some(Number(lines, ..)) &&
    object.get("bytes") is Some(Number(bytes, ..)) {
    Streamed(lines=lines.to_int64(), bytes=bytes.to_int64())
  } else if object.get("jobs") is Some(Array(jobs)) {
    Jobs(jobs=FixedArray::from_array(jobs.map(job => job.stringify())))
  } else if object.get("samples") is Some(Number(steps, ..)) {
    Monitored(steps=steps.to_int())
  } else if object.get("job") is Some(String(_)) &&
    object.get("command") is Some(_) {
    if object.get("timed_out") is Some(True) {
      let state = object.copy()
      state.remove("timed_out")
      TimedOut(state=Json::object(state).stringify())
    } else {
      JobState(state=json.stringify())
    }
  } else if object.get("job") is Some(String(job)) &&
    object.get("status") is Some(String("queued")) {
    Queued(job~)
  } else if object.get("error") is Some(String(error)) &&
    object.get("faults") is Some(faults) {
    Refused(error~, faults=@json.from_json(faults, path~))
  } else {
    raise path.error("no answer has these fields")
  }
}

///|
/// An optional field read back from `@help.nullable`: its value, or `None`
/// for `null` or no field at all. `json` is the object's field, as `get`
/// answers it.
pub fn[T : @json.FromJson] optional_from(
  json : Json?,
  path : @json.JsonPath,
) -> T? raise @json.JsonDecodeError {
  match json {
    None | Some(Null) => None
    Some(json) => Some(@json.from_json(json, path~))
  }
}

///|
/// A JSON text the store answered, as JSON again; a text that is not JSON
/// stays a string.
fn parsed(text : String) -> Json {
  @json.parse(text) catch {
    _ => Json::string(text)
  }
}
