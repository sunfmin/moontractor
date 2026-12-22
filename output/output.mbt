// tide-cli skeleton 42, 789c799a383dd188: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// Puts stdout in binary mode, so a `\n` the tool prints is written `\n` on
/// every host: Windows' C runtime otherwise writes it `\r\n`.
extern "c" fn stdout_bytes() = "tide_cli_stdout_bytes"

///|
/// Prints `line` and a `\n` on stdout, the same bytes on every host.
fn print_line(line : StringView) -> Unit {
  stdout_bytes()
  println(line)
}

///|
/// Prints `answer`, the command's one JSON object, on a line of stdout. A
/// reader that closed early ends the tool quietly: the native runtime leaves
/// SIGPIPE at its default, so the write ends the process with nothing on
/// stderr.
pub fn answer(answer : Json) -> Unit {
  print_line(answer.stringify())
}

///|
/// Refuses: prints `{"error": "<message>"}` on stdout, the one JSON object
/// of a refused command, and exits 1.
pub fn[T] refuse(message : String) -> T {
  answer({ "error": Json::string(message) })
  @env.exit(1)
}

///|
/// Prints help, Markdown as the manual wrote it, on stdout. Help is the one
/// answer that is not JSON.
pub fn markdown(text : String) -> Unit {
  print_line(text.strip_suffix("\n").unwrap_or(text[:]))
}
