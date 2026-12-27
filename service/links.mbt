///|
/// Historical trials run with a disposable store and opt into a local
/// file fixture. It has no connection to a tracker or a Ringmaster crew.
fn replaying() -> Bool {
  variable("MOONTRACTOR_REPLAY") == Some("tracker") &&
  variable("TRIAL") is Some(_)
}

///|
async fn replay_tracker(
  args : Array[String],
  input? : String,
  meter? : Meter,
) -> Json {
  guard replaying() else { return Json::null() }
  cli_json("replay-tracker", args, input?, meter?)
}

///|
/// Only fixed CLI operations cross this boundary. Never echo subprocess diagnostics.
async fn cli_json(
  program : String,
  args : Array[String],
  input? : String,
  meter? : Meter,
) -> Json {
  let began = @async.now()
  guard exec(program, args, timeout_ms=15000, input?) is Some(result) else {
    return Json::null()
  }
  let json = @json.parse(result.stdout_text()) catch {
    _ => return Json::null()
  }
  note(
    program,
    args,
    input.unwrap_or(""),
    result.exit_code == 0,
    result.stdout_text(),
    @async.now() - began,
    meter?,
  )
  // A failed read may have printed partial data. Only its faults can
  // inform cursor recovery. No worker or cursor in it is evidence.
  if program == "ringmaster" &&
    (
      result.exit_code != 0 ||
      json is { "error": _, .. } ||
      !rows(json, "faults").is_empty()
    ) {
    { "faults": property(json, "faults") }
  } else if result.exit_code == 0 ||
    json is ({ "error": _, .. } | { "faults": _, .. }) {
    json
  } else {
    Json::null()
  }
}

///|
fn positive(s : StringView) -> Bool {
  !s.is_empty() && s.iter().all(c => c >= '0' && c <= '9') && !s.has_prefix("0")
}

///|
fn token_char(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c is ('_' | '-')
}

///|
fn issue_ref(s : String) -> (String, String)? {
  guard s.split_once("#") is Some((repo, n)) &&
    positive(n) &&
    !repo.is_empty() &&
    !repo.has_prefix("-") &&
    repo.iter().all(c => token_char(c) || c == '.') else {
    return None
  }
  Some((repo.to_owned(), n.to_owned()))
}

///|
fn historical_source(s : String) -> Bool {
  issue_ref(s) is Some(_) ||
  (s.split_once(":") is Some(("goal", n)) && positive(n))
}

///|
fn property(j : Json, k : String) -> Json {
  if j is Object(obj) {
    obj.get(k).unwrap_or(Json::null())
  } else {
    Json::null()
  }
}

///|
/// Read an untrimmed string or stringified number from JSON `j` at `k`.
/// Distinct from `field`, which trims report inputs and rejects numbers.
fn label(j : Json, k : String) -> String {
  match property(j, k) {
    String(s) => s
    Number(_, ..) as n => n.stringify()
    _ => ""
  }
}

///|
fn rows(j : Json, k : String) -> Array[Json] {
  if property(j, k) is Array(a) {
    a
  } else {
    []
  }
}

///|
fn reference(row : Json) -> String {
  if row is { "issue": String(s), .. } {
    s
  } else {
    label(row, "checkout") + "#" + label(row, "number")
  }
}

///|
/// The issue a wait `on` of an issue of checkout `repo` names: `#N` is
/// of `repo`, and a wait for its cut is for the issue.
fn wait_link(repo : String, on : String) -> String {
  let target = on.strip_suffix("@cut").unwrap_or(on[:]).to_owned()
  if target.has_prefix("#") {
    repo + target
  } else {
    target
  }
}
