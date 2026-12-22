///|
/// Fence a write under the same lock as the lease check, including after
/// cancellation, loss and takeover by a different runner.
pub fn owns(tx : @db.Tx, id : String, pid : Int32) -> Bool raise {
  tx
  .query("SELECT 1 FROM jobs WHERE id=? AND runner=? AND \{seen}='running'", [
    Text(id),
    Int(pid),
  ])
  .length() ==
  1
}

///|
pub fn clock(tx : @db.Tx) -> Int64 raise {
  tx.query("SELECT \{now}", [])[0].int64(0)
}

///|
/// The jobs of one command, its JSON given, stored queued or running, as of
/// a time given.
let live_of : String = "SELECT \{columns_at("?2")} FROM jobs WHERE \{live} AND command=?1 ORDER BY id"

///|
/// The jobs of one command, its JSON given, queued, running or lost as of
/// `at`, oldest first. Reads given one `at`, a `clock`, judge every lease by
/// it: SQLite reads its own afresh in each query, and at each row of one.
pub fn active(tx : @db.Tx, command : Json, at : Int64) -> Array[State] raise {
  tx.query(live_of, [Text(command.stringify()), Int64(at)]).map(state_of)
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
