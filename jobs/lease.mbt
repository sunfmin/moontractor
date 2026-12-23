///|
/// The read of a job by its id and runner, while its lease holds as of
/// `at`, an SQL expression.
fn owned(at : String) -> String {
  "SELECT 1 FROM jobs WHERE id=?1 AND runner=?2 AND \{seen_at(at)}='running'"
}

///|
/// Fence a write under the same lock as the lease check, including after
/// cancellation, loss and takeover by a different runner.
pub fn owns(tx : @db.Tx, id : String, pid : Int32) -> Bool raise {
  !tx.query(owned(now), [Text(id), Int(pid)]).is_empty()
}

///|
/// Whether the runner `pid` held the job `id` as of `at`, a `clock`: for a
/// reader that tells it beside jobs judged at that time. It fences no
/// write: `owns` does.
pub fn owns_at(tx : @db.Tx, id : String, pid : Int32, at : Int64) -> Bool raise {
  !tx.query(owned("?3"), [Text(id), Int(pid), Int64(at)]).is_empty()
}

///|
pub fn clock(tx : @db.Tx) -> Int64 raise {
  tx.query("SELECT \{now}", [])[0].int64(0)
}

///|
/// The jobs of one command, its JSON given, stored queued or running, as of
/// a time given, each with `beside`, an SQL expression over its row.
fn live_of(beside : String) -> String {
  "SELECT \{columns_at("?2")}, \{beside} FROM jobs WHERE \{live} AND command=?1 ORDER BY id"
}

///|
/// The jobs of one command, its JSON given, queued, running or lost as of
/// `at`, oldest first. Reads given one `at`, a `clock`, judge every lease by
/// it, where each query would read SQLite's own afresh.
pub fn active(tx : @db.Tx, command : Json, at : Int64) -> Array[State] raise {
  active_with(tx, command, at, "NULL").map(job => job.0)
}

///|
/// `active`, each job with the text the caller keeps on it, none when null:
/// `beside`, an SQL expression over `jobs.id`, read in the same statement,
/// so what is kept on many jobs costs no query of each.
pub fn active_with(
  tx : @db.Tx,
  command : Json,
  at : Int64,
  beside : String,
) -> Array[(State, String?)] raise {
  tx
  .query(live_of(beside), [Text(command.stringify()), Int64(at)])
  .map(row => {
    (state_of(row), if row.is_null(5) { None } else { Some(row.text(5)) })
  })
}

///|
/// The jobs of `live_of` that run, their lease not past. The stored status
/// is tested first: it passes over each queued job at least cost.
let running_of : String = "SELECT id FROM jobs WHERE \{live} AND status='running' AND command=?1 AND \{seen_at("?2")}='running' ORDER BY id"

///|
/// The ids of the jobs of one command, its JSON given, that run as of
/// `at`, oldest first: those queued or lost are passed over in the read
/// itself, however many wait (docs/adr/0078).
pub fn running(tx : @db.Tx, command : Json, at : Int64) -> Array[String] raise {
  tx
  .query(running_of, [Text(command.stringify()), Int64(at)])
  .map(row => row.int64(0).to_string())
}
