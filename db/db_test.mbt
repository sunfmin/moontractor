// tide-cli skeleton 44, 2a5b391e5bbb4dce: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// The tests' store of notes (`@store.notes`) on SQLite, held to the store
/// contract (`@store.Contract`): its path, and every store a test opened
/// on it, closed when the test ends.
priv struct Notes {
  path : String
  store : @db.Store
  opened : Array[@db.Store]
}

///|
/// The store at `path` opened with `migrations` and `tables`, recorded in
/// `opened`.
async fn Notes::open(
  path : String,
  migrations : Array[String],
  tables : String,
  opened : Array[@db.Store],
) -> Notes {
  let store = @db.open(path, migrations~, tables~)
  opened.push(store)
  { path, store, opened, }
}

///|
/// A store of notes in a directory of its own, which `body` uses and the
/// test then removes. Its directory is made: the path is one level below
/// the temp directory.
async fn with_store(body : async (Notes) -> Unit) -> Unit {
  @scratch.with_dir("db", async fn(root) {
    let opened : Array[@db.Store] = []
    defer opened.each(store => store.close())
    body(Notes::open("\{root}/data/notes.db", @store.notes, "", opened))
  })
}

///|
impl @store.Contract for Notes with fn set(self, id, text, dry_run) {
  let (_, changed) = self.store.write(dry_run~, tx => {
    let before = tx.query("SELECT text FROM notes WHERE id = ?", [Text(id)])
    let from = before.get(0).map(row => Json::string(row.text(0)))
    tx.execute("INSERT OR REPLACE INTO notes VALUES (?, ?)", [
      Text(id),
      Text(text),
    ])
    tx.change(kind="note", id~, from~, to=Some(Json::string(text)))
  })
  changed
}

///|
impl @store.Contract for Notes with fn changes(self, since) {
  self.store.changes(since)
}

///|
impl @store.Contract for Notes with fn cursor(self) {
  self.store.read(tx => tx.cursor())
}

///|
impl @store.Contract for Notes with fn dump(self) {
  self.store.dump()
}

///|
impl @store.Contract for Notes with fn keep_none(self) {
  let (_, changed) = self.store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE store_config SET value = 0 WHERE key = 'retention_seconds'",
      [],
    )
  })
  changed
}

///|
impl @store.Contract for Notes with fn reopen(self, migrations, tables) {
  Notes::open(self.path, migrations, tables, self.opened)
}

///|
/// The store's file and its write-ahead log, as they are.
impl @store.Contract for Notes with fn image(self) {
  let image = Buffer()
  for path in [self.path, "\{self.path}-wal"] {
    if @fs.exists(path) {
      image.write_bytesview(@fs.read_binary(path))
    }
  }
  image.to_bytes()
}

///|
impl @store.Contract for Notes with fn refusal(_, error) {
  match error {
    @db.Newer(version~, known~) => "store_newer \{version} \{known}"
    @db.Expired(since~) => "cursor_expired \{since}"
    @db.NotACursor(since) => "usage \{since}"
    @db.Failed(why) => "bad_store \{why}"
    error => "not refused: \{error}"
  }
}

///|
async test "a dry run answers as the write would and writes nothing" {
  with_store(@store.dry_run_writes_nothing)
}

///|
async test "a write run twice appends one change" {
  with_store(@store.write_twice_changes_once)
}

///|
async test "changes --since a read's cursor misses none and repeats none" {
  with_store(@store.since_misses_none)
}

///|
async test "a store at a newer version is refused store_newer and not written" {
  with_store(@store.newer_refused_unwritten)
}

///|
async test "a --since older than the retention is refused cursor_expired" {
  with_store(@store.expired_refused)
}

///|
async test "opening migrates once, on the store's version, and export answers the store whole" {
  with_store(@store.migrates_once_and_exports)
}

///|
async test "opening makes another runtime's tables when missing, whatever the version" {
  with_store(@store.makes_other_tables)
}

///|
test "the store is --db's path, else in the XDG data directory" {
  assert_eq(@db.path("/a.db", name="t", env=Map([])), "/a.db")
  assert_eq(
    @db.path("", name="t", env=Map([("XDG_DATA_HOME", "/x")])),
    "/x/t/t.db",
  )
  assert_eq(
    @db.path("", name="t", env=Map([("HOME", "/h")])),
    "/h/.local/share/t/t.db",
  )
}
