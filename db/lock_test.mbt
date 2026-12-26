///|
async test "opening a store another process is writing waits for it, then opens" {
  @scratch.with_dir("db", async fn(root) {
    let path = "\{root}/notes.db"
    // Not in WAL yet, so opening it must turn it, which the lock refuses.
    let writer = @sqlite.SqliteDriver::open(path)
    defer writer.close()
    writer.exec_script("CREATE TABLE other (id); BEGIN IMMEDIATE")
    @async.with_task_group(async fn(group) {
      group.spawn_bg(() => {
        @async.sleep(50)
        writer.exec_script("COMMIT")
      })
      @db.open(path, migrations=@store.notes).close()
    })
  })
}
