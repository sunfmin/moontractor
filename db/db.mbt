// tide-cli skeleton 55, b10aaf29c4dc129c: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// Why the store refused: each is a refusal of the tool's, its code named
/// beside it.
#derive(Eq, Debug)
pub(all) suberror StoreError {
  /// `store_newer`: the store is at a version newer than the tool knows.
  Newer(version~ : Int32, known~ : Int32)
  /// `cursor_expired`: changes after the cursor were pruned.
  Expired(since~ : String)
  /// `usage`: the cursor is not one the tool handed out.
  NotACursor(String)
  /// `bad_store`: SQLite could not open, read or write the store.
  Failed(String)
}

///|
/// The tables the runtime keeps beside the tool's own: the changes, and the
/// store's config.
let runtime_tables : String =
  #|CREATE TABLE IF NOT EXISTS changes (
  #|  cursor INTEGER PRIMARY KEY AUTOINCREMENT,
  #|  at TEXT NOT NULL,
  #|  kind TEXT NOT NULL,
  #|  id TEXT NOT NULL,
  #|  "from" TEXT,
  #|  "to" TEXT
  #|);
  #|CREATE TABLE IF NOT EXISTS store_config (
  #|  key TEXT PRIMARY KEY,
  #|  value INTEGER NOT NULL
  #|);

///|
/// How long a statement, and `open` turning a new store to WAL, waits for
/// a lock another process holds.
const BUSY_TIMEOUT_MS : Int64 = 5000

///|
/// A tool's own store, open and migrated.
struct Store {
  conn : @sqlite.SqliteDriver
}

///|
/// The store's path: `given` (from `--db` or `<NAME>_DB`) when not empty,
/// else `$XDG_DATA_HOME/<name>/<name>.db`, `~/.local/share` when unset.
pub fn path(
  given : String,
  name~ : String,
  env~ : Map[String, String],
) -> String {
  if given != "" {
    return given
  }
  let data = match env.get("XDG_DATA_HOME") {
    Some(dir) if dir != "" => dir
    _ => env.get("HOME").unwrap_or(".") + "/.local/share"
  }
  "\{data}/\{name}/\{name}.db"
}

///|
/// Opens the store at `path`, its directory made, in WAL mode with a busy
/// timeout, and migrates it: step `n` of `migrations` takes it from
/// `user_version` `n - 1` to `n`, each step in a `BEGIN IMMEDIATE`
/// transaction of its own with its `user_version`, so processes that open
/// it at once migrate it once. A store still locked at the end of the
/// timeout is refused `Failed`. A store newer than `migrations` is refused
/// `Newer`, never written. `tables` is another runtime's own tables, made
/// beside `changes` and `store_config` when missing, whatever the version.
pub async fn open(
  path : String,
  migrations~ : Array[String],
  tables~ : String = "",
) -> Store raise StoreError {
  if path.rev_find("/") is Some(i) && i > 0 {
    @fs.mkdir(path[:i].to_owned(), recursive=true, allow_existing=true) catch {
      error => raise Failed("its directory cannot be made: \{error}")
    }
  }
  let known = migrations.length()
  let conn = guarded(() => @sqlite.SqliteDriver::open(path))
  let store = { conn, }
  errdefer conn.close()
  // Read before WAL is set: setting it writes the file's header.
  let mut reached = guarded(() => {
    conn.exec_script("PRAGMA busy_timeout = \{BUSY_TIMEOUT_MS}")
    version(conn)
  })
  if reached <= known {
    set_wal(conn)
    while true {
      // Each transaction answers the version it leaves the store at.
      reached = guarded(() => {
        transaction(conn, () => {
          let at = version(conn)
          if at > known {
            return at
          }
          conn.exec_script(runtime_tables)
          if tables != "" {
            conn.exec_script(tables)
          }
          conn.execute(
            "INSERT OR IGNORE INTO store_config VALUES ('retention_seconds', ?), ('pruned_through', 0)",
            [Int(@store.RETENTION)],
          )
          |> ignore
          if at == known {
            return at
          }
          conn.exec_script(migrations[at])
          conn.exec_script("PRAGMA user_version = \{at + 1}")
          at + 1
        })
      })
      if reached >= known {
        break
      }
    }
  }
  if reached > known {
    raise Newer(version=reached, known~)
  }
  store
}

///|
/// Sets the store's journal to WAL. On a store not in WAL yet, SQLite takes
/// a read lock and then the write lock, and answers `SQLITE_BUSY` at once
/// when another connection holds that one, whatever the busy timeout: two
/// that each waited holding a read lock would wait for each other. So the
/// timeout is waited out here, the read lock let go between tries.
async fn set_wal(conn : @sqlite.SqliteDriver) -> Unit raise StoreError {
  let deadline = @async.now() + BUSY_TIMEOUT_MS
  while true {
    try conn.exec_script("PRAGMA journal_mode = WAL") catch {
      error if locked(error) && @async.now() < deadline => @async.sleep(10)
      error => raise Failed(error.to_string())
    } noraise {
      _ => return
    }
  }
}

///|
/// Whether SQLite refused for a lock: `SQLITE_BUSY` or `SQLITE_LOCKED`, the
/// low byte of its extended code.
fn locked(error : @moondb.DbError) -> Bool {
  error.code() is Some(code) && (code & 0xFF) is (5 | 6)
}

///|
/// The store's `user_version`.
fn version(conn : @sqlite.SqliteDriver) -> Int32 raise {
  conn.query("PRAGMA user_version", [])[0].int(0)
}

///|
/// Closes the store.
pub fn Store::close(self : Store) -> Unit {
  self.conn.close()
}

///|
/// A read or write in progress: one transaction.
struct Tx {
  conn : @sqlite.SqliteDriver
  mut changed : Bool
}

///|
/// Answers a read: `body` in one transaction, so what it reads, the cursor
/// among it, is one moment of the store.
pub fn[T] Store::read(
  self : Store,
  body : (Tx) -> T raise,
) -> T raise StoreError {
  guarded(() => {
    let tx = { conn: self.conn, changed: false, }
    transaction(self.conn, () => body(tx), begin="BEGIN")
  })
}

///|
/// Answers a write: `body` in one `BEGIN IMMEDIATE` transaction, which
/// takes the write lock before it reads, so what it decides from is never
/// stale. Committed when `body` returns, rolled back when it raises, and
/// with `dry_run` rolled back always: the dry run answers as the write
/// would, and writes nothing. Answers `body`'s answer and whether the write
/// changed something, as `Tx::change` recorded it.
pub fn[T] Store::write(
  self : Store,
  body : (Tx) -> T raise,
  dry_run~ : Bool,
) -> (T, Bool) raise StoreError {
  guarded(() => {
    let tx = { conn: self.conn, changed: false, }
    let answer = transaction(self.conn, () => body(tx), rollback=dry_run)
    (answer, tx.changed)
  })
}

///|
/// The rows `sql` answers with `params`, in this transaction.
pub fn Tx::query(
  self : Tx,
  sql : String,
  params : Array[@moondb.Value],
) -> Array[@moondb.Row] raise {
  self.conn.query(sql, params)
}

///|
/// Runs `sql` with `params`, in this transaction.
pub fn Tx::execute(
  self : Tx,
  sql : String,
  params : Array[@moondb.Value],
) -> Unit raise {
  self.conn.execute(sql, params) |> ignore
}

///|
/// Records that this write took the thing `kind` `id` from `from` to `to`,
/// its JSON before and after, `None` for one created or deleted: a row of
/// `changes`, in this transaction. Equal ones change nothing and append
/// nothing. The first change of a write prunes the changes older than the
/// store's retention first.
pub fn Tx::change(
  self : Tx,
  kind~ : String,
  id~ : String,
  from~ : Json?,
  to~ : Json?,
) -> Unit raise {
  if from == to {
    return
  }
  if !self.changed {
    prune(self.conn)
  }
  self.changed = true
  let text = (json : Json?) => {
    match json {
      Some(json) => @moondb.Value::Text(json.stringify())
      None => Null
    }
  }
  self.execute(
    (
      #|INSERT INTO changes (at, kind, id, "from", "to")
      #|VALUES (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), ?, ?, ?, ?)
    ),
    [Text(kind), Text(id), text(from), text(to)],
  )
}

///|
/// Deletes the changes at or before now less the retention, and records the
/// last cursor deleted, so a `since` before it is refused.
fn prune(conn : @sqlite.SqliteDriver) -> Unit raise {
  let last = conn.query(
      (
        #|SELECT MAX(cursor) FROM changes WHERE at <= strftime('%Y-%m-%dT%H:%M:%fZ', 'now',
        #|  '-' || (SELECT value FROM store_config WHERE key = 'retention_seconds') || ' seconds')
      ),
      [],
    )[0]
  if last.is_null(0) {
    return
  }
  let last = last.int64(0)
  conn.execute("DELETE FROM changes WHERE cursor <= ?", [Int64(last)]) |> ignore
  conn.execute(
    "UPDATE store_config SET value = MAX(value, ?) WHERE key = 'pruned_through'",
    [Int64(last)],
  )
  |> ignore
}

///|
/// The store's cursor, read in this transaction: where `changes --since`
/// follows on from. Opaque to its caller.
pub fn Tx::cursor(self : Tx) -> String raise {
  self.conn.query(
    "SELECT COALESCE((SELECT seq FROM sqlite_sequence WHERE name = 'changes'), 0)",
    [],
  )[0]
  .int64(0)
  .to_string()
}

///|
/// The changes after the cursor `since`, in order, each
/// `{cursor, at, kind, id, from, to}`, and the store's cursor; with no
/// `since`, every change kept. A cursor older than what is kept is refused
/// `Expired`, one the tool never handed out `NotACursor`.
pub fn Store::changes(
  self : Store,
  since : String?,
) -> (Array[Json], String) raise StoreError {
  let after = match @store.after(since) {
    Ok(after) => after
    Err(since) => raise NotACursor(since)
  }
  let read = self.read(tx => {
    let pruned = tx.query(
      "SELECT value FROM store_config WHERE key = 'pruned_through'",
      [],
    )[0].int64(0)
    if !@store.kept(after, pruned~) {
      return None
    }
    let rows = tx.query(
      (
        #|SELECT cursor, at, kind, id, "from", "to" FROM changes
        #|WHERE cursor > ? ORDER BY cursor
      ),
      [Int64(after)],
    )
    Some((rows.map(change), tx.cursor()))
  })
  match (read, since) {
    (Some(read), _) => read
    (None, since) => raise Expired(since=since.unwrap_or(""))
  }
}

///|
/// A row of `changes`, as JSON.
fn change(row : @moondb.Row) -> Json raise {
  let text = (i : Int32) => {
    if row.is_null(i) {
      None
    } else {
      Some(row.text(i))
    }
  }
  @store.change(
    cursor=row.int64(0),
    at=row.text(1),
    kind=row.text(2),
    id=row.text(3),
    from=text(4),
    to=text(5),
  )
}

///|
/// The whole store as JSON, read in one transaction:
/// `{"version": <user_version>, "tables": {"<table>": [{"<column>": …}]}}`,
/// every table, the runtime's among them, each row by its columns. So the
/// store is never a file only the tool understands.
pub fn Store::dump(self : Store) -> Json raise StoreError {
  self.read(tx => {
    let tables : Map[String, Json] = Map([])
    let names = tx.query(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
      [],
    )
    for name in names {
      let name = name.text(0)
      let rows = tx.query("SELECT * FROM \"\{name}\"", [])
      tables[name] = Json::array(
        rows.map(row => {
          let object : Map[String, Json] = Map([])
          for i, column in row.columns {
            object[column] = @json.parse(row.values[i].json_text())
          }
          Json::object(object)
        }),
      )
    }
    { "version": Json::number(version(tx.conn).to_double()), "tables": tables }
  })
}

///|
/// Runs `body` in one transaction, `BEGIN IMMEDIATE` unless `begin` says
/// otherwise: committed when it returns, or rolled back with `rollback`;
/// rolled back when it raises.
fn[T] transaction(
  conn : @sqlite.SqliteDriver,
  body : () -> T raise,
  begin~ : String = "BEGIN IMMEDIATE",
  rollback~ : Bool = false,
) -> T raise {
  conn.exec_script(begin)
  errdefer rollback_quietly(conn)
  let result = body()
  if rollback {
    conn.rollback()
  } else {
    conn.commit()
  }
  result
}

///|
/// `body`, its SQLite errors raised as `Failed`.
fn[T] guarded(body : () -> T raise) -> T raise StoreError {
  body() catch {
    error => raise Failed(error.to_string())
  }
}

///|
/// Rolls back after a failure, which already says what went wrong.
fn rollback_quietly(conn : @sqlite.SqliteDriver) -> Unit {
  conn.rollback() catch {
    _ => ()
  }
}
