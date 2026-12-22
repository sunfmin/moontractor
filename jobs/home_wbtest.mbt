///|
/// What `while_home` does on a store that `change` changes once its work
/// runs, looking every 10 ms: whether the work, 300 ms of it, ran to its end.
async fn stays(change : async (String) -> Unit) -> Bool {
  @scratch.with_dir("home", async fn(root) {
    let path = "\{root}/home/jobs.db"
    let store = @db.open(path, migrations=[], tables~)
    defer store.close()
    let mut whole = false
    while_home(path, every=10, () => {
      change(path)
      @async.sleep(300)
      whole = true
    }) catch {
      Homeless(gone) => assert_eq(gone, path)
      error => raise error
    }
    whole
  })
}

///|
async test "a runner's work ends once its store's file is gone or another stands in its place" {
  assert_false(stays(path => @fs.remove(path)))
  assert_false(
    stays(path => {
      @fs.write_text(path + ".new", "")
      @fs.rename(path + ".new", path, replace=true)
    }),
  )
}

///|
async test "a runner's work goes on while its store is written, locked by another, or not to be looked at" {
  assert_true(
    stays(path => {
      let other = @db.open(path, migrations=[], tables~)
      defer other.close()
      queue(other, { "n": 1 }) |> ignore
    }),
  )
  assert_true(
    stays(path => {
      // The write lock held by another process, over many looks.
      @process.run("sqlite3", [
        path, "BEGIN IMMEDIATE", ".shell sleep 0.2", "COMMIT",
      ])
      |> ignore
    }),
  )
  assert_true(
    stays(path => {
      let dir = path.strip_suffix("/jobs.db").unwrap().to_owned()
      @fs.chmod(dir, 0)
      defer @async.protect_from_cancel(() => @fs.chmod(dir, 0o700))
      @async.sleep(100)
    }),
  )
}
