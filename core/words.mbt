// tide-cli skeleton 55, 1c6902a330cb5df9: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// The answer in words: what a command prints without `--json`, made to be
/// read as it is. A kind with no arm of its own prints its fields, as
/// `@help.words` writes any JSON; give it one where a sentence reads better,
/// such as for an empty list.
pub fn Answer::words(self : Answer) -> String {
  match self {
    Doctor(findings~) if findings.length() == 0 => "nothing to fix"
    _ => @help.words(ToJson::to_json(self))
  }
}
