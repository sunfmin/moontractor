///|
/// How an issue read for a mandate is tied to it, where it is not its
/// source, a member of its goal or a repair of its own (docs/adr/0036).
priv enum Tie {
  /// Its next step names it.
  Named
  /// Only a wait of an issue it follows reaches it.
  Waited
}

///|
/// The issues `text` names, each once, in order: `checkout#N` as written,
/// and `#N` of checkout `home`, when there is one.
fn issues_in(text : String, home : String?) -> Array[String] {
  let found = []
  let parts = text.split("#").map(s => s.to_owned()).collect()
  for i in 1..<parts.length() {
    let number = String::from_iter(
      parts[i].iter().take_while(c => c >= '0' && c <= '9'),
    )
    let before = parts[i - 1].to_array()
    let mut start = before.length()
    while start > 0 &&
          (token_char(before[start - 1]) || before[start - 1] == '.') {
      start = start - 1
    }
    let word = String::from_array(before[start:])
    // The stop that ends a sentence is no checkout's name.
    let checkout = if word == "" || word.has_suffix(".") {
      home
    } else {
      Some(word)
    }
    // A number longer than any tracker's is none.
    if checkout is Some(repo) &&
      checkout_name(repo) &&
      positive(number) &&
      number.length() <= 9 {
      let issue = repo + "#" + number
      if !found.contains(issue) {
        found.push(issue)
      }
    }
  }
  found
}

///|
/// The issues the next step `next` of mandate `id` names, beside the source
/// it follows: those its last read holds, and those never read. `#N` is of
/// the source's own checkout, else of the one it may write to, else of the
/// one checkout everything it follows is in (docs/adr/0036).
fn named_issues(
  tx : @db.Tx,
  id : String,
  next : String,
) -> (Array[String], Array[String]) raise {
  guard next.contains("#") &&
    tx
    .query(
      "SELECT source,observed,(SELECT checkout FROM grants g WHERE g.id=f.id AND revoked IS NULL) FROM following f WHERE id=? AND source<>'local'",
      [Text(id)],
    )
    .get(0)
    is Some(row) else {
    return ([], [])
  }
  let observed : Map[String, String] = match opt_text(row, 1) {
    Some(t) => @json.from_json(@json.parse(t))
    None => Map([])
  }
  let home = match (issue_ref(row.text(0)), opt_text(row, 2)) {
    (Some((repo, _)), _) | (None, Some(repo)) => Some(repo)
    (None, None) => {
      let repos = @set.Set([])
      for topic in observed.keys() {
        if issue_ref(topic) is Some((repo, _)) {
          repos.insert(repo)
        }
      }
      if repos.length() == 1 {
        repos.iter().next()
      } else {
        None
      }
    }
  }
  let read = []
  let unread = []
  for issue in issues_in(next, home) {
    if observed.contains(issue) {
      read.push(issue)
    } else {
      unread.push(issue)
    }
  }
  (read, unread)
}
