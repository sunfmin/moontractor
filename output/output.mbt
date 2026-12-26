// tide-cli skeleton 55, 02c946bff58dad21: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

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
/// Prints `text`, an answer in words, on stdout: what a command prints
/// unless `--json` is given.
pub fn words(text : String) -> Unit {
  print_line(text)
}

///|
/// Prints `answer`, the command's one JSON object, on a line of stdout:
/// what a command prints with `--json`. A reader that closed early ends the tool quietly: the native runtime leaves
/// SIGPIPE at its default, so the write ends the process with nothing on
/// stderr.
pub fn answer(answer : Json) -> Unit {
  print_line(answer.stringify())
}

///|
/// Prints help, Markdown as the manual wrote it, on stdout, with `--json`
/// as without.
pub fn markdown(text : String) -> Unit {
  print_line(text.strip_suffix("\n").unwrap_or(text[:]))
}
