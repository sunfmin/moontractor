// tide-cli skeleton 55, a3a71de13c7e8450: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// How the name of every scratch directory starts, and the
/// directory that holds them all, `<prefix>scratch`:
/// `scripts/scratch-left.sh` reads it from this line, and the gate fails on
/// one of them the tests leave.
pub let prefix : String = "moontractor-"

///|
/// `body` run on a new, empty directory of its own,
/// `<base>/<prefix><name>.<pid>.<random>`, which is removed with all it
/// holds when `body` ends, whether it returns, raises or is cancelled.
pub async fn[T] with_dir(name : StringView, body : async (String) -> T) -> T {
  let dir = dir(name)
  defer @async.protect_from_cancel(() => remove(dir))
  body(dir)
}

///|
/// A new, empty directory `<base>/<prefix><name>.<pid>.<random>`, for what
/// outlives one block (a bench its tests share): its maker removes it with
/// `remove`. A block's own is `with_dir`'s.
///
/// `<base>` is `${XDG_CACHE_HOME:-~/.cache}/<prefix>scratch`, which holds
/// nothing else; under a gate `$TIDE_CLI_SCRATCH`, the directory it made
/// there for its own tests (`scripts/scratch-left.sh run`), so it counts
/// what they leave and no other run's. Not `/tmp`, where `@fs.tmpdir` makes them on macOS and
/// Linux: every program shares it, and a run ended by SIGKILL leaves its
/// own. Nor `$TMPDIR`: macOS's `dsymutil` reads each directory above what it
/// links whole, 1.5 to 3.7 s a link with 850,000 entries there. On Windows
/// `@fs.tmpdir` takes the user's own temporary directory, and serves.
/// Elsewhere a shell makes it, its `$PPID` this process; its `PATH` is the
/// system's, as a test may point this process's elsewhere.
pub async fn dir(name : StringView) -> String {
  if @env.get_env_var("OS") is Some("Windows_NT") {
    return @fs.tmpdir(prefix="\{prefix}\{name}")
  }
  let script =
    #|PATH=/usr/bin:/bin
    #|base=${TIDE_CLI_SCRATCH:-${XDG_CACHE_HOME:-${HOME:?}/.cache}/$1scratch}
    #|mkdir -p "$base" && exec mktemp -d "$base/$1$2.$PPID.XXXXXXXX"
  // Cancelled between the making and the answer, it would be nobody's.
  let ran = @async.protect_from_cancel(() => {
    @process.run(
      "/bin/sh",
      ["-c", script, "sh", prefix, name.to_owned()],
      stdout=Collect,
      stderr=Collect,
      accepted_exit_code=_ => true,
    )
  })
  guard ran.exit_code == 0 else {
    fail("no scratch directory: \{ran.stderr_text()}")
  }
  ran.stdout_text().trim_end(chars="\n").to_owned()
}

///|
/// A test can replace PATH while another one cleans up. Keep the search
/// path with which the Windows runner started.
let initial_path : String = @env.get_env_var("PATH").unwrap_or("")

///|
/// The `rm` that `remove` runs, `os` the environment's `OS` and `path` the
/// search path: on Windows Git Bash's, the first `rm.exe` in `path`, else
/// `rm` by its name; `/bin/rm` on any other system.
async fn rm_command(os : String?, path : String) -> String {
  if os is Some("Windows_NT") {
    for entry in path.split(";") {
      let exe = "\{entry}/rm.exe"
      if entry != "" && @fs.exists(exe) {
        return exe
      }
    }
    return "rm"
  }
  "/bin/rm"
}

///|
/// Removes `dir`, a scratch directory, with all it holds, the git
/// repositories among it: git writes its objects read-only, and Windows
/// deletes a read-only file only once it is made writable, which
/// `@fs.remove` does not do and Git Bash's `rm -rf` does. On Windows,
/// as `OS` says, it runs the `rm.exe` found through the `PATH` this process
/// started with, elsewhere `/bin/rm`: a test that points `PATH` elsewhere,
/// in the process every test of the package shares, does not stop it.
pub async fn remove(dir : String) -> Unit {
  let rm = rm_command(@env.get_env_var("OS"), initial_path)
  let ran = @process.run(rm, ["-rf", dir], stderr=Collect, accepted_exit_code=_ => {
    true
  })
  guard ran.exit_code == 0 else {
    fail("`rm -rf \{dir}` exited \{ran.exit_code}: \{ran.stderr_text()}")
  }
}
