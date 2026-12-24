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
let turned_why : String = "a criterion turned for the worse"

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
/// Structured wake identity persisted in `enrollment`/`attempts` beside the
/// rendered prose in `why`/`wake` (NULL on legacy rows, which fall back to
/// prose parsing).
priv enum WakeKind {
  Measured(String, String, Int32)
  Lead(Int64)
  Chosen
  InstalledCame(String)
}

///|
fn WakeKind::columns(self : WakeKind) -> (String, String) {
  match self {
    Measured(kind, key, episode) => ("measured", "\{kind}\n\{episode}\n\{key}")
    Lead(serial) => ("lead", serial.to_string())
    Chosen => ("chosen", "")
    InstalledCame(named) => ("installed_came", named)
  }
}

///|
/// Recover the awaited `installed:` name from typed `(wake_kind, wake_ref)`
/// columns (0, 1, 2) when present, or legacy `why` prose when `wake_kind IS NULL`.
fn installed_from_row(r : @moondb.Row) -> String? raise {
  if opt_text(r, 1) == Some("installed_came") {
    opt_text(r, 2)
  } else {
    came_of(r.text(0))
  }
}

///|
/// The installation await turn `number` told met, and the version it told,
/// as its details keep them. A turn a build before 0.1.54 delivered kept
/// neither: they are the wake its enrollment still holds, only where the
/// turn was due for that very await and version, word for word; else None
/// (docs/adr/0061).
fn told_installation(tx : @db.Tx, number : Int32) -> (String, String)? raise {
  guard tx
    .query(
      "SELECT json_extract(a.context,'$.installed.await'),json_extract(a.context,'$.installed.seen'),a.wake,e.wake_ref,e.awaited FROM attempts a LEFT JOIN enrollment e ON e.id=a.id AND e.awaits IS NULL AND e.wake_kind='installed_came' WHERE a.turn=?",
      [Int(number)],
    )
    .get(0)
    is Some(r) else {
    return None
  }
  if opt_text(r, 0) is Some(named) {
    return Some((named, r.text(1)))
  }
  guard opt_text(r, 3) is Some(named) &&
    opt_text(r, 4) is Some(seen) &&
    opt_text(r, 2) == Some(came_why(named, seen)) else {
    return None
  }
  Some((named, seen))
}

///|
/// Withdraw a speculative wake of mandate `id` and return `enrollment.why`
/// to waiting for its await or outside evidence. Matches typed `wake` columns
/// or legacy `why` prose when `wake_kind IS NULL`.
fn reset_to_wait(tx : @db.Tx, id : String, wake : WakeKind) -> Unit raise {
  let (clause, args) : (String, Array[@moondb.Value]) = match wake {
    Chosen =>
      (
        "(wake_kind='chosen' OR (wake_kind IS NULL AND why LIKE ?))",
        [Text(id), Text(chosen_prefix + "%")],
      )
    Measured(kind, key, ep) => {
      let (wk, wr) = wake.columns()
      (
        "((wake_kind=? AND wake_ref=?) OR (wake_kind IS NULL AND why=?))",
        [Text(id), Text(wk), Text(wr), Text(measured_why(kind, key, ep))],
      )
    }
    Lead(_) => {
      let (wk, wr) = wake.columns()
      ("wake_kind=? AND wake_ref=?", [Text(id), Text(wk), Text(wr)])
    }
    _ => abort("only speculative wakes reset to wait")
  }
  tx.execute(
    "UPDATE enrollment SET due=NULL,hold=0,chosen=NULL,looked=NULL,wake_kind=NULL,wake_ref=NULL,why=CASE WHEN awaits IS NOT NULL THEN '\{waiting_await_prefix}'||awaits ELSE '\{waiting_outside}' END WHERE id=? AND \{clause}",
    args,
  )
}
