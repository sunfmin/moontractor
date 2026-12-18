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
pub fn active(tx : @db.Tx, command : Json) -> Array[State] raise {
  tx
  .query(
    "SELECT \{columns} FROM jobs WHERE command=? AND status IN ('running','queued') ORDER BY id",
    [Text(command.stringify())],
  )
  .map(state_of)
}
