// tide-cli skeleton 55, 854b690da337471c: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// `answer`, the JSON of a command's answer, in words: what the command
/// prints without `--json`, made to be read as it is. Each field is a line
/// `<key>: <value>`, a list an item per `- `, what a field holds indented
/// under it; a text of several lines is as many lines, never one with its
/// `\n` escaped; an empty list, an empty object and `null` are `none`. A
/// refusal, `{"error", "faults"}`, is an `error:` and a `fix:` line for each
/// fault. Pure, and total: an answer of any shape has its words.
pub fn words(answer : Json) -> String {
  let lines = match answer {
    Object(fields) => refusal(fields).unwrap_or_else(() => block(answer))
    _ => block(answer)
  }
  lines.join("\n")
}

///|
/// The lines of a refusal, `None` where `fields` are not one's alone: each
/// fault's message and fix, or the error itself where no fault is named.
fn refusal(fields : Map[String, Json]) -> Array[String]? {
  guard fields.get("error") is Some(error) &&
    fields.keys().all(key => key == "error" || key == "faults") else {
    return None
  }
  guard fields.get("faults") is Some(Array([_, ..] as faults)) else {
    return Some(field("error", error))
  }
  let lines = []
  for fault in faults {
    guard fault is Object(fault) && fault.get("message") is Some(message) else {
      return None
    }
    lines.append(field("error", message))
    if fault.get("fix") is Some(fix) {
      lines.append(field("fix", fix))
    }
  }
  Some(lines)
}

///|
/// The lines of one field: on the key's own line where the value is one
/// line, else indented under it.
fn field(key : String, value : Json) -> Array[String] {
  let lines = block(value)
  let holds = match value {
    Object(fields) => !fields.is_empty()
    Array(items) => !items.is_empty()
    _ => lines.length() > 1
  }
  if holds {
    ["\{key}:", ..lines.map(indented)]
  } else {
    ["\{key}: \{lines[0]}"]
  }
}

///|
/// `line` under what holds it, an empty one left empty.
fn indented(line : String) -> String {
  if line == "" {
    line
  } else {
    "  " + line
  }
}

///|
/// The lines of a value by itself, at least one.
fn block(value : Json) -> Array[String] {
  match value {
    String("") => ["\"\""]
    String(text) =>
      text
      .strip_suffix("\n")
      .unwrap_or(text[:])
      .split("\n")
      .map(line => line.to_owned())
      .collect()
    Object(fields) if !fields.is_empty() =>
      fields.iter().map(entry => field(entry.0, entry.1)).collect().flatten()
    Array([_, ..] as items) =>
      items
      .map(item => {
        let lines = block(item)
        ["- " + lines[0], ..lines[1:].map(indented)]
      })
      .flatten()
    Null | Object(_) | Array(_) => ["none"]
    _ => [value.stringify()]
  }
}
