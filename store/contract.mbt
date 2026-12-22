// tide-cli skeleton 42, 5b3bf7a3d653c3b5: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// The migrations of the contract's store: a table of notes, by id.
pub let notes : Array[String] = [
  "CREATE TABLE notes (id TEXT PRIMARY KEY, text TEXT NOT NULL)",
]

///|
/// A store the contract's behaviours run against, opened fresh on `notes`:
/// what each store spells its own way, its SQL and its refusals. `db/`'s
/// tests and `postgres/`'s each implement it and run every behaviour below,
/// so the two stores are held to one contract by one test source.
pub(open) trait Contract {
  /// The note `id` set to `text`, idempotent, recording its change, and
  /// with `dry_run` rolled back: whether it changed the store.
  async fn set(Self, id : String, text : String, dry_run : Bool) -> Bool
  /// The store's `changes`, after the cursor `since`.
  async fn changes(Self, since : String?) -> (Array[Json], String)
  /// The cursor of a read.
  async fn cursor(Self) -> String
  /// The store's export.
  async fn dump(Self) -> Json
  /// A write that sets `store_config`'s `retention_seconds` to 0, recording
  /// no change: whether the write says it changed the store.
  async fn keep_none(Self) -> Bool
  /// The store opened again, by another process, with `migrations` and
  /// another runtime's `tables`.
  async fn reopen(Self, migrations : Array[String], tables : String) -> Self
  /// What a write would change: SQLite's files, Postgres's export.
  async fn image(Self) -> Bytes
  /// `error` as the refusal it is: `store_newer <version> <known>`,
  /// `cursor_expired <since>`, `usage <since>` or `bad_store <why>`.
  fn refusal(Self, error : Error) -> String
}

///|
/// A dry run answers as the write would and writes nothing.
pub async fn[S : Contract] dry_run_writes_nothing(store : S) -> Unit {
  assert_true(store.set("a", "x", true))
  assert_eq(store.changes(None), ([], "0"))
  assert_eq(rows(store, "notes"), Some(Json::array([])))
}

///|
/// A write run twice appends one change, `{cursor, at, kind, id, from, to}`.
pub async fn[S : Contract] write_twice_changes_once(store : S) -> Unit {
  assert_true(store.set("a", "x", false))
  assert_true(!store.set("a", "x", false))
  let (changes, cursor) = store.changes(None)
  assert_eq(cursor, "1")
  guard changes is [Object(change)] else { fail("not one change") }
  assert_eq(change.get("cursor"), Some(Json::string("1")))
  assert_true(change.get("at") is Some(String(_)))
  assert_eq(change.get("kind"), Some(Json::string("note")))
  assert_eq(change.get("id"), Some(Json::string("a")))
  assert_eq(change.get("from"), Some(Json::null()))
  assert_eq(change.get("to"), Some(Json::string("x")))
}

///|
/// `changes --since` a read's cursor misses none and repeats none.
pub async fn[S : Contract] since_misses_none(store : S) -> Unit {
  ignore(store.set("a", "1", false))
  let cursor = store.cursor()
  ignore(store.set("b", "1", false))
  ignore(store.set("a", "2", false))
  let (changes, next) = store.changes(Some(cursor))
  assert_eq(ids(changes), ["b", "a"])
  assert_eq(store.changes(Some(next)), ([], next))
}

///|
/// A store at a version newer than the tool knows is refused
/// `store_newer`, and not written.
pub async fn[S : Contract] newer_refused_unwritten(store : S) -> Unit {
  ignore(store.set("a", "x", false))
  let before = store.image()
  // Nor are another runtime's tables made in it.
  for tables in ["", "CREATE TABLE IF NOT EXISTS runs (id TEXT PRIMARY KEY)"] {
    assert_eq(
      refused(store, () => store.reopen([], tables)),
      Some("store_newer 1 0"),
    )
    assert_eq(store.image(), before)
  }
}

///|
/// A `--since` older than the retention is refused `cursor_expired`; the
/// last cursor pruned still follows on; one never handed out is `usage`.
pub async fn[S : Contract] expired_refused(store : S) -> Unit {
  ignore(store.set("a", "1", false))
  let kept = store.cursor()
  assert_true(!store.keep_none())
  // The next write prunes every change before it.
  ignore(store.set("b", "1", false))
  assert_eq(
    refused(store, () => store.changes(Some("0"))),
    Some("cursor_expired 0"),
  )
  assert_eq(ids(store.changes(Some(kept)).0), ["b"])
  assert_eq(refused(store, () => store.changes(Some("x1"))), Some("usage x1"))
}

///|
/// Opening again with one more step runs only that step, and the export
/// answers the store whole: its version and every table, the runtime's
/// among them, each row by its columns.
pub async fn[S : Contract] migrates_once_and_exports(store : S) -> Unit {
  ignore(store.set("a", "x", false))
  let store = store.reopen(
    [..notes, "ALTER TABLE notes ADD COLUMN n INTEGER"],
    "",
  )
  guard store.dump() is Object(dumped) else { fail("not an export") }
  assert_eq(dumped.get("version"), Some(Json::number(2)))
  assert_eq(
    rows(store, "notes"),
    Some(Json::array([{ "id": "a", "text": "x", "n": Json::null() }])),
  )
  assert_true(rows(store, "changes") is Some(_))
  assert_true(rows(store, "store_config") is Some(_))
}

///|
/// Opening makes another runtime's tables beside the store's own when
/// they are missing, whatever the store's version.
pub async fn[S : Contract] makes_other_tables(store : S) -> Unit {
  ignore(store.set("a", "x", false))
  let tables = "CREATE TABLE IF NOT EXISTS runs (id TEXT PRIMARY KEY)"
  let store = store.reopen(notes, tables)
  assert_eq(rows(store, "runs"), Some(Json::array([])))
  // And again: they are made once.
  let store = store.reopen(notes, tables)
  assert_eq(rows(store, "runs"), Some(Json::array([])))
}

///|
/// The rows of `table` in the store's export.
pub async fn[S : Contract] rows(store : S, table : String) -> Json? {
  guard store.dump() is Object(dumped) &&
    dumped.get("tables") is Some(Object(tables)) else {
    fail("not an export")
  }
  tables.get(table)
}

///|
/// What `operation` was refused for; `None` when it answered.
async fn[S : Contract, T] refused(
  store : S,
  operation : async () -> T,
) -> String? {
  try {
    operation() |> ignore
    None
  } catch {
    error => Some(store.refusal(error))
  }
}

///|
/// The ids of `changes`, in order.
fn ids(changes : Array[Json]) -> Array[String] {
  changes.map(change => {
    guard change is Object(change) && change.get("id") is Some(String(id)) else {
      return "?"
    }
    id
  })
}
