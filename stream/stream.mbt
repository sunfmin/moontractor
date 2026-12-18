// tide-cli skeleton 36, b9db51b78eac33a4: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// A stream's reader is gone, `| head -1` or a client that left: the
/// command stops at the event it could not write, refused `closed`, and
/// prints nothing more.
pub(all) suberror Closed

///|
/// Where a stream command's events go: stdout here, the response's body
/// served, nowhere for a command run on a path that is not a stream's.
pub struct Events {
  priv sink : async (Bytes) -> Unit
}

///|
/// Events written to `out`, each a line written through as it is emitted.
pub fn Events::to(out : &@io.BinaryWriter) -> Events {
  {
    sink: line => {
      out.write(line)
      out.flush_partial_data()
    },
  }
}

///|
/// Events no one reads: those of a command that is not run as a stream.
pub fn Events::discard() -> Events {
  { sink: _ => (), }
}

///|
/// Emits `{"event": <event>}` as one line. Once its reader is gone,
/// refuses `Closed`: the command stops there.
pub async fn Events::emit(self : Events, event : Json) -> Unit raise Closed {
  self.line({ "event": event })
}

///|
/// Writes `value` as one line: an event, or the stream's last, its answer.
pub async fn Events::line(self : Events, value : Json) -> Unit raise Closed {
  (self.sink)(@utf8.encode(value.stringify() + "\n")) catch {
    _ => raise Closed
  }
}

///|
/// An input with nothing in it: that of a command that is not run as a
/// stream.
pub fn nothing() -> &@io.BinaryReader {
  let (read, write) = @io.memory_pipe()
  write.close()
  read
}

///|
/// Runs a stream command in this process: `handle` reads stdin a chunk at
/// a time and emits on stdout, and its answer is printed as the last line,
/// written through. Answers that answer, for its exit code; once stdout's
/// reader is gone, nothing more is printed, and the process ends quietly:
/// the async runtime ignores SIGPIPE.
pub async fn[A : ToJson] here(
  handle : async (&@io.BinaryReader, Events) -> A,
) -> A {
  let events = Events::to(@stdio.stdout)
  let answer = handle(@stdio.stdin, events)
  events.line(answer.to_json()) catch {
    Closed => ()
  }
  answer
}
