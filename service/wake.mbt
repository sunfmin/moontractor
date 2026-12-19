///|
let installed_prefix : String = "installed:"

///|
let exploration_why : String = "an exploration of another direction in the mandate's scope"

///|
let repair_review : String = "two failed attempts in a row at problem "

///|
let no_reviewer : String = "an independent review started no reviewer"

///|
let await_came : String = "its await came: "

///|
let correction_why : String = "a correction of a refused report"

///|
let waiting_await_prefix : String = "the agent awaits "

///|
let waiting_outside : String = "the agent waits for outside evidence"

///|
let linked_evidence_prefix : String = "new linked evidence"

///|
let owner_update_prefix : String = "an owner update"

///|
let fallback_check_why : String = "the agent's fallback check; new evidence comes first"

///|
let not_before_why : String = "the agent's not-before"

///|
let ready_work_why : String = "ready work"

///|
let lead_prefix : String = "\{exploration_why}, the lead the agent named: "

///|
let chosen_prefix : String = "\{exploration_why}, a question the runner chose: "

///|
let measured_prefix : String = "\{exploration_why}, a lead the runner measured: "

///|
fn came_why(named : String, seen : String) -> String {
  "\{await_came}\{named.strip_prefix(installed_prefix).unwrap_or(named[:])} is installed (\{seen})"
}

///|
fn came_of(why : String) -> String? {
  guard why.strip_prefix(await_came) is Some(rest) &&
    rest.split_once(" is installed (") is Some((named, _)) else {
    return None
  }
  Some(installed_prefix + named.to_owned())
}

///|
fn lead_why(lead : String) -> String {
  lead_prefix + lead
}

///|
fn lead_of(why : String) -> String? {
  why.strip_prefix(lead_prefix).map(l => l.to_owned())
}

///|
fn chosen_why(question : String) -> String {
  chosen_prefix + question
}

///|
fn chosen_of(why : String) -> String? {
  why.strip_prefix(chosen_prefix).map(q => q.to_owned())
}

///|
fn measured_why(kind : String, key : String, episode : Int32) -> String {
  "\{measured_prefix}\{kind} #\{episode} of \{key}"
}

///|
fn measured_of(why : String) -> (String, String)? {
  guard why.strip_prefix(measured_prefix) is Some(rest) &&
    rest.split_once(" #") is Some((kind, after)) &&
    after.split_once(" of ") is Some((_, key)) else {
    return None
  }
  Some((kind.to_owned(), key.to_owned()))
}

///|
fn is_exploration(why : String) -> Bool {
  why.has_prefix(exploration_why)
}

///|
fn speculative(why : String) -> Bool {
  why.has_prefix(lead_prefix) ||
  why.has_prefix(chosen_prefix) ||
  why.has_prefix(measured_prefix)
}

///|
fn evidence_wake(why : String) -> Bool {
  why.has_prefix(linked_evidence_prefix) || why.has_prefix(await_came)
}

///|
fn renewed(why : String) -> Bool {
  evidence_wake(why) || why.has_prefix(owner_update_prefix)
}

///|
fn is_waiting_wake(why : String) -> Bool {
  why == "" || why.has_prefix(waiting_await_prefix) || why == waiting_outside
}

///|
fn keeps_review_reason(why : String) -> Bool {
  why.has_prefix(no_reviewer) || why.has_prefix(repair_review)
}

///|
/// Withdraw a speculative wake of mandate `id` and return `enrollment.why`
/// to waiting for its await or outside evidence.
fn reset_to_wait(
  tx : @db.Tx,
  id : String,
  target : String,
  prefix~ : Bool = false,
) -> Unit raise {
  let (clause, value) = if prefix {
    ("why LIKE ?", target + "%")
  } else {
    ("why=?", target)
  }
  tx.execute(
    "UPDATE enrollment SET due=NULL,hold=0,chosen=NULL,looked=NULL,why=CASE WHEN awaits IS NOT NULL THEN '\{waiting_await_prefix}'||awaits ELSE '\{waiting_outside}' END WHERE id=? AND \{clause}",
    [Text(id), Text(value)],
  )
}
