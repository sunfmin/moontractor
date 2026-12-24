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
/// An issue a report's `await` names (docs/adr/0086).
priv enum Waited {
  Issue(String)
  /// The next one of a checkout whose title begins so, filed yet or not.
  Next(String, String)
}

///|
/// The issues the await `named` names, a comma apart: none unless each part
/// names one.
fn waited(named : String) -> Array[Waited] {
  let found = []
  for part in named.split(",") {
    let part = part.trim().to_owned()
    match part.strip_prefix("next:").bind(rest => rest.split_once(":")) {
      Some((repo, title)) if checkout_name(repo.to_owned()) &&
        !title.trim().is_empty() =>
        found.push(Next(repo.to_owned(), title.trim().to_owned().to_lower()))
      _ if issue_ref(part) is Some(_) => found.push(Issue(part))
      _ => return []
    }
  }
  found
}

///|
/// What of the tracker a mandate's next step waits for, from its own words:
/// the await its last report named, else the issues the next step names.
priv struct Bears {
  awaits : String
  named : Array[String]
}

///|
/// Whether news of issue `link`, titled `title`, bears on the next step.
fn Bears::on(self : Bears, link : String, title : String) -> Bool {
  match waited(self.awaits) {
    [] => self.awaits == "each" || self.named.contains(link)
    issues =>
      issues.any(w => {
        match w {
          Issue(i) => i == link
          Next(repo, start) =>
            link.has_prefix(repo + "#") && title.to_lower().has_prefix(start)
        }
      })
  }
}

///|
/// What stands between two numbers of a range of issues.
let range_words : Array[String] = [
  "to", "through", "-", "–", "—", "..", "~", "到", "至",
]

///|
/// The most issues a range names one by one: of a longer one, its ends.
const RANGE_KEPT : Int32 = 50

///|
/// The issues `text` names, each once, in order: `checkout#N` as written,
/// and `#N` of checkout `home`, when there is one. A range (`#4 to #7`)
/// names each issue in it.
fn issues_in(text : String, home : String?) -> Array[String] {
  let found = []
  let parts = text.split("#").map(s => s.to_owned()).collect()
  let mut last : (String, Int32)? = None
  for i in 1..<parts.length() {
    let number = String::from_iter(
      parts[i].iter().take_while(c => c >= '0' && c <= '9'),
    )
    // A number longer than any tracker's is none.
    guard positive(number) && number.length() <= 9 else {
      last = None
      continue
    }
    let n = @string.parse_int(number) catch { _ => 0 }
    if last is Some((repo, from)) {
      let gap = parts[i - 1].trim_start(char_set="0123456789")
      let gap = gap.strip_suffix(repo).unwrap_or(gap).to_owned()
      let word = gap.trim().to_owned()
      // Set apart alike from both numbers: `#4 -#5` is no range.
      let spaced = gap == word || gap == " \{word} "
      if range_words.contains(word) &&
        spaced &&
        n > from &&
        n - from <= RANGE_KEPT {
        for k in (from + 1)..<=n {
          let issue = "\{repo}#\{k}"
          if !found.contains(issue) {
            found.push(issue)
          }
        }
        last = None
        continue
      }
    }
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
    last = None
    if checkout is Some(repo) && checkout_name(repo) {
      let issue = repo + "#" + number
      if !found.contains(issue) {
        found.push(issue)
      }
      last = Some((repo, n))
    }
  }
  found
}

///|
/// The issues the next step `next` of mandate `id`, or its await `awaits`, names,
/// beside the source it follows: those its last read holds, and those never
/// read. `#N` is of the source's own checkout, else of its project's one
/// (docs/adr/0036).
fn named_issues(
  tx : @db.Tx,
  id : String,
  next : String,
  awaits : String,
) -> (Array[String], Array[String]) raise {
  let awaited = waited(awaits).filter_map(w => {
    if w is Issue(i) {
      Some(i)
    } else {
      None
    }
  })
  guard (next.contains("#") || !awaited.is_empty()) &&
    tx
    .query(
      "SELECT source,observed FROM following WHERE id=? AND source<>'local'",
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
  let home = match issue_ref(row.text(0)) {
    Some((repo, _)) => Some(repo)
    None =>
      match home_checkouts(tx, id) {
        [only] => Some(only)
        _ => None
      }
  }
  let named = issues_in(next, home)
  named.push_iter(awaited.iter().filter(i => !named.contains(i)))
  (
    named.filter(n => observed.contains(n)),
    named.filter(n => !observed.contains(n)),
  )
}

///|
/// What mandate `id` awaits, as its last report named it: "" for nothing.
fn awaits_of(tx : @db.Tx, id : String) -> String raise {
  tx
  .query("SELECT COALESCE(awaits,'') FROM enrollment WHERE id=?", [Text(id)])
  .get(0)
  .map_or("", r => r.text(0))
}

///|
/// Take up what mandate `id` waits for now, its next step `next`: an issue
/// newly named is read at the next pass, for its baseline
/// (docs/adr/0036), and one parked again, for whether it stopped; one that came to something meanwhile, kept to be told
/// with others, is told now (docs/adr/0086).
fn heed(tx : @db.Tx, id : String, next : String) -> Unit raise {
  let awaits = awaits_of(tx, id)
  let (read, unread) = named_issues(tx, id, next, awaits)
  let parked = tx
    .query(
      "SELECT evidence FROM following WHERE id=? AND evidence IS NOT NULL",
      [Text(id)],
    )
    .any(r => {
      whole_lines(r.text(0)).0.any(l => {
        topic(id, head_of(l)).1.has_prefix("parked")
      })
    })
  if !unread.is_empty() || parked {
    tx.execute("UPDATE following SET retry=1 WHERE id=?", [Text(id)])
  }
  let bears : Bears = { awaits, named: read, }
  if gathered(tx, id).0.any(g => bears.on(g.link, g.title)) {
    tx.execute("UPDATE following SET wake=COALESCE(wake,?) WHERE id=?", [
      Int64(@jobs.clock(tx)),
      Text(id),
    ])
  }
}
