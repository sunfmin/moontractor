// tide-cli skeleton 48, ed8b160dd0ed95bd: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// The level of a page's title: a text written as a page of its own leaves
/// it to the manual, its own sections starting at `##`.
let page : Int32 = 1

///|
/// The deepest heading Markdown has.
let deepest : Int32 = 6

///|
/// `text`'s lines, split at each newline.
fn lines(text : String) -> Array[String] {
  text.split("\n").map(line => line.to_owned()).to_array()
}

///|
/// A heading of `level` naming `title`, ended by a newline.
fn heading(level : Int32, title : String) -> String {
  "#".repeat(level) + " " + title + "\n"
}

///|
/// The level of the heading `line` opens: its run of one to six `#`, which
/// ends the line or is followed by a space. None when it opens none.
fn atx(line : String) -> Int32? {
  let mut level = 0
  while level < line.length() && line[level] == '#' {
    level = level + 1
  }
  if level == 0 || level > deepest {
    return None
  }
  if level == line.length() || line[level] == ' ' {
    Some(level)
  } else {
    None
  }
}

///|
/// Whether `line` opens or closes a fenced code block.
fn is_fence(line : String) -> Bool {
  let line = line.trim_start(chars=" ").to_owned()
  line.has_prefix("```") || line.has_prefix("~~~")
}

///|
/// `text`, written as a page of its own, placed under a heading of level
/// `under`: each heading outside a fenced code block moves down `under - 1`
/// levels, so `##` sits one below `under`. A `#` heading and one moved past
/// `######` are faults naming `at`.
fn nest(
  text : String,
  under : Int32,
  at : String,
  faults : Array[String],
) -> String {
  let out = StringBuilder()
  let mut fenced = false
  for i, line in lines(text) {
    if i > 0 {
      out.write_char('\n')
    }
    if is_fence(line) {
      fenced = !fenced
    }
    match (fenced, atx(line)) {
      (false, Some(1)) => {
        faults.push(
          "\{at}: a `#` heading; the manual writes the title, start sections at `##`",
        )
        out.write_string(line)
      }
      (false, Some(level)) if level + under - 1 > deepest => {
        faults.push(
          "\{at}: the heading `\{line}` would sit past `######` in the manual",
        )
        out.write_string(line)
      }
      (false, Some(level)) =>
        out.write_string(
          "#".repeat(level + under - 1) +
          line.clamped_view(start=level).to_owned(),
        )
      _ => out.write_string(line)
    }
  }
  out.to_string()
}

///|
/// The topic each `[...](help:<topic>)` in `text` names.
fn links(text : String) -> Array[String] {
  let found = []
  let parts = text.split("](help:").to_array()
  for i, part in parts {
    if i == 0 {
      continue
    }
    if part.split_once(")") is Some((topic, _)) &&
      !topic.contains_any(chars=" \t\n(") {
      found.push(topic.to_owned())
    }
  }
  found
}

///|
/// The first sentence of `markdown`, the line the index shows of a topic: its
/// first line, which opens a paragraph, up to the first `.`, `!` or `?`
/// outside a code span that ends the line or is followed by a space. None
/// when `markdown` does not open with one.
fn sentence(markdown : String) -> String? {
  let line = lines(markdown)[0]
  if line == "" ||
    line.has_prefix(" ") ||
    line.has_prefix(">") ||
    line.has_prefix("|") ||
    line.has_prefix("- ") ||
    line.has_prefix("* ") ||
    atx(line) is Some(_) ||
    is_fence(line) {
    return None
  }
  let mut code = false
  for i in 0..<line.length() {
    let c = line[i]
    if c == '`' {
      code = !code
    } else if !code &&
      (c == '.' || c == '!' || c == '?') &&
      (i + 1 == line.length() || line[i + 1] == ' ') {
      return Some(line.clamped_view(end=i + 1).to_owned())
    }
  }
  None
}

///|
/// One Markdown list item, `indent` deep, ended by a newline: `name` in
/// backticks, then, unless it is empty, `markdown`, whose later lines are
/// indented to stay inside the item.
fn item(indent : String, name : String, markdown : String) -> String {
  let out = StringBuilder()
  out.write_string(indent + "- `" + name + "`")
  if markdown != "" {
    for i, line in lines(markdown) {
      if i == 0 {
        out.write_string(": ")
      } else {
        out.write_char('\n')
        if line != "" {
          out.write_string(indent + "  ")
        }
      }
      out.write_string(line)
    }
  }
  out.write_char('\n')
  out.to_string()
}

///|
/// `names` in backticks, joined by commas; `none` when there are none.
fn joined(names : Array[String]) -> String {
  if names.is_empty() {
    return "none"
  }
  names.map(name => "`" + name + "`").join(", ")
}
