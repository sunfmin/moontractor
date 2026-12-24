// tide-cli skeleton 48, dd1908bfba7c3717: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
async test "a scratch directory is new and empty, named by the prefix, and gone after" {
  let mut seen = ""
  let held = @scratch.with_dir("scratch-test", async fn(dir) {
    seen = dir
    assert_eq(@fs.readdir(dir), [])
    @fs.mkdir("\{dir}/nested/deeper", recursive=true)
    @fs.write_text("\{dir}/nested/deeper/file", "x")
    @fs.readdir(dir)
  })
  assert_eq(held, ["nested"])
  assert_true(
    seen
    .replace_all(old="\\", new="/")
    .contains("/\{@scratch.prefix}scratch-test."),
    msg=seen,
  )
  assert_false(@fs.exists(seen))
}

///|
/// A test that fails after writing into its directory, as an assertion
/// does: the directory it was given.
async fn failing(seen : Ref[String]) -> Unit {
  @scratch.with_dir("scratch-failing", async fn(dir) {
    seen.val = dir
    @fs.write_text("\{dir}/file", "x")
    fail("this test fails on purpose")
  })
}

///|
async test "a test that fails still removes its scratch directory" {
  let seen = Ref("")
  let failed = try failing(seen) catch {
    Failure(why) => why
    e => fail("not the failure: \{e}")
  } noraise {
    _ => fail("the failing test passed")
  }
  assert_true(failed.contains("this test fails on purpose"), msg=failed)
  assert_true(seen.val != "")
  assert_false(@fs.exists(seen.val))
}

///|
async test "a directory made apart is the prefix's, and remove takes it with what it holds" {
  let dir = @scratch.dir("scratch-apart")
  assert_true(
    dir
    .replace_all(old="\\", new="/")
    .contains("/\{@scratch.prefix}scratch-apart."),
    msg=dir,
  )
  @fs.mkdir("\{dir}/a", recursive=true)
  @fs.write_text("\{dir}/a/file", "x", permission=0o444)
  @scratch.remove(dir)
  assert_false(@fs.exists(dir))
}

///|
/// Another test of the package, run at once in the same process, may point
/// `PATH` at a directory of stubs: a scratch directory still goes when its
/// block ends, as `remove` finds no program through `PATH`.
async test "a scratch directory goes when its block ends with PATH pointing at an empty directory" {
  let path = @env.get_env_var("PATH")
  defer restore_path(path)
  let mut seen = ""
  @scratch.with_dir("scratch-path", async fn(empty) {
    @scratch.with_dir("scratch-path-held", async fn(dir) {
      seen = dir
      @fs.write_text("\{dir}/file", "x")
      @env.set_env_var("PATH", empty)
    })
  })
  assert_true(seen != "")
  assert_false(@fs.exists(seen))
}

///|
fn restore_path(path : String?) -> Unit {
  match path {
    Some(value) => @env.set_env_var("PATH", value)
    None => @env.unset_env_var("PATH")
  }
}

///|
/// A run ended by SIGKILL removes nothing: what it leaves is in a directory
/// that holds nothing else, where the next gate's sweep looks. Under a gate
/// that is the one the gate made there for its own tests.
async test "a scratch directory is in the tool's own cache directory, in its gate's own there under a gate, where scratch-left.sh lists it" {
  if @env.get_env_var("OS") is Some("Windows_NT") {
    return
  }
  let cache = match @env.get_env_var("XDG_CACHE_HOME") {
    Some(cache) if cache != "" => cache
    _ => "\{@env.get_env_var("HOME").unwrap_or("")}/.cache"
  }
  let base = "\{cache}/\{@scratch.prefix}scratch"
  let made = match @env.get_env_var("TIDE_CLI_SCRATCH") {
    Some(run) if run != "" => run
    _ => base
  }
  let start = "\{made}/\{@scratch.prefix}scratch-listed."
  @scratch.with_dir("scratch-listed", async fn(dir) {
    assert_true(dir.has_prefix(start), msg=dir)
    let listed = @process.run(
      "scripts/scratch-left.sh",
      ["list"],
      // The test above points this process's own elsewhere, maybe now.
      extra_env={ "PATH": "/usr/bin:/bin" },
      stdout=Collect,
    ).stdout_text()
    assert_true(
      listed.split("\n").any(line => line == dir),
      msg="\{dir} is not in:\n\{listed}",
    )
  })
}
