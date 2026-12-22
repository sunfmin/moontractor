///|
/// How often a runner looks whether its store's file is still the one it
/// opened, in milliseconds: it ends within this and what its work takes to
/// be cancelled (docs/adr/0068).
pub const HOME_CHECK : Int32 = 2000

///|
/// What stands at a path.
#derive(Eq)
priv enum Home {
  /// The file of this device and inode.
  File(Int64, Int64)
  /// No file.
  Gone
  /// The host does not say: a directory not to be searched, an I/O error.
  Unknown
}

///|
/// The device and inode of the file at the NUL-ended `path` (home.c).
#borrow(path, id)
extern "c" fn native_file_id(path : Bytes, id : FixedArray[Int64]) -> Int32 = "moontractor_file_id"

///|
fn home(path : String) -> Home {
  let id : FixedArray[Int64] = [0L, 0L]
  match native_file_id(@utf8.encode("\{path}\u0000"), id) {
    0 => File(id[0], id[1])
    1 => Gone
    _ => Unknown
  }
}

///|
/// Runs `body`, a runner's work on the store open at `path`, while the file
/// there stays the one it opened: once it is gone or another stands in its
/// place, `body` is cancelled, the programs it runs with it, and `Homeless`
/// raised. It looks every `every` ms, by the path alone: a store written,
/// locked or busy is the same file, and a look the host does not answer
/// says nothing.
pub async fn while_home(
  path : String,
  body : async () -> Unit,
  every~ : Int32 = HOME_CHECK,
) -> Unit {
  let opened = home(path)
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      for ;; {
        let now = home(path)
        if now is Gone || (now is File(_) && opened is File(_) && now != opened) {
          raise Homeless(path)
        }
        @async.sleep(every)
      }
    })
    body()
  })
}
