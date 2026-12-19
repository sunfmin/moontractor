///|
/// The full path of program `name` on this process's PATH, if any.
async fn which(name : String) -> String? {
  for dir in variable("PATH").unwrap_or("").split(":") {
    let path = "\{dir}/\{name}"
    let found = @fs.exists(path) catch { _ => false }
    if !dir.is_empty() && found {
      return Some(path)
    }
  }
  None
}

///|
/// Run `program` with `args` under `timeout_ms`: None on timeout or spawn
/// failure. Centralizes subprocess timeouts, optional stdin piping, extra
/// env, and stderr capture.
async fn exec(
  program : String,
  args : Array[String],
  timeout_ms~ : Int32,
  extra_env? : Map[String, String],
  input? : String,
  collect_stderr~ : Bool = false,
) -> @process.ProcessResult? {
  Some(
    @async.with_timeout(timeout_ms, () => {
      async fn run(stdin : @process.ProcessInput) -> @process.ProcessResult {
        @process.run(
          program,
          args,
          extra_env=extra_env.unwrap_or(Map([])),
          stdin~,
          stdout=Collect,
          stderr=if collect_stderr { Collect } else { Discard },
          accepted_exit_code=_ => true,
        )
      }
      match input {
        None => run(Empty)
        Some(text) => {
          let mut sent = None
          @async.with_task_group(group => {
            let (reader, writer) = @process.write_to_process()
            defer reader.close()
            group.spawn_bg(() => {
              defer writer.close()
              writer.write(@utf8.encode(text))
            })
            sent = Some(run(Shared(reader)))
          })
          sent.unwrap()
        }
      }
    }),
  ) catch {
    _ => None
  }
}

///|
/// Attribute metered calls made during `body` to `id`, restoring the prior
/// mandate even when `body` raises.
async fn[T] with_serving(id : String?, body : async () -> T) -> T {
  let prior = serving.val
  serving.val = id
  defer {
    serving.val = prior
  }
  body()
}

///|
/// Run one runner stage and flush its metered calls into `store` on exit.
async fn with_stage(store : @db.Store, body : async () -> Unit) -> Unit {
  defer flush(store)
  body()
}
