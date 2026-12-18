///|
/// The store's migration steps, in order: step `n` takes it from
/// `user_version` `n - 1` to `n`, each in a transaction of its own, run as
/// the store is opened (`tide-cli help database`). Only ever appended: a
/// released step is never edited, since stores past it never run it again.
/// The runtime keeps its own tables, `changes` and `store_config`, beside
/// these.
pub let migrations : Array[String] = [
  (
    #|CREATE TABLE history (
    #|  seq INTEGER PRIMARY KEY, id TEXT NOT NULL, key TEXT NOT NULL,
    #|  at INTEGER NOT NULL, request TEXT NOT NULL, brief TEXT,
    #|  UNIQUE(id, key)
    #|);
    #|CREATE INDEX latest ON history(id, seq) WHERE brief IS NOT NULL;
  ),
]
