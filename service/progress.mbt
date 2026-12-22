///|
/// How many of a mandate's applied reports a result is compared with: one
/// among them told again is no new one.
const RESULTS_COMPARED : Int32 = 20

///|
/// Whether report `json` of turn `number` of mandate `b`, as it was given it, which
/// told that `seen` was installed as `named` awaited, shows that build
/// verified: a check given a reference no recent report gave, or a result
/// measured on that build beside `awaits`, a wait for a later one of the
/// same program. Its next step may stay the same (docs/adr/0067).
fn verified_build(
  tx : @db.Tx,
  b : @core.Brief,
  number : Int32,
  json : Json,
  told : (String, String)?,
  awaits : String?,
) -> Bool raise {
  guard told is Some((named, seen)) else { return false }
  let earlier = tx
    .query(
      "SELECT detail FROM attempts WHERE id=? AND turn<? AND detail IS NOT NULL AND outcome NOT IN ('reviewed','rejected') ORDER BY turn DESC LIMIT \{RESULTS_COMPARED}",
      [Text(b.id), Int(number)],
    )
    .map(r => @json.parse(r.text(0)))
  let reference = field(json, "reference")
  if json is { "check": Number(_, ..), .. } &&
    !b.cites(reference) &&
    earlier.iter().all(e => field(e, "reference") != reference) {
    return true
  }
  guard installed(named) is Some((program, _, _)) &&
    printed_version(seen) is Some(build) &&
    awaits.bind(installed) is Some((later, strict, want)) &&
    later == program &&
    !reaches(build, want, strict) else {
    return false
  }
  let words = fact_words(field(json, "fact"))
  let told = earlier
    .map(e => measures(fact_words(field(e, "fact")), build))
    .flatten()
  words.iter().any(w => word_version(w) == Some(build)) &&
  measures(words, build).iter().any(m => !told.contains(m))
}

///|
/// Units a number of a report's fact is measured in.
let units : Array[String] = [
  "%", "ns", "us", "ms", "s", "sec", "seconds", "min", "minutes", "B", "KB", "MB",
  "GB", "KiB", "MiB", "GiB", "byte", "bytes", "毫秒", "秒", "字节", "分钟",
]

///|
/// How many whole numbers `word` is, with `by` between them, 0 when it is
/// anything else.
fn numbers(word : String, by : String) -> Int32 {
  let parts = word.split(by).to_array()
  if parts.iter().all(p => p != "" && p.iter().all(c => c is ('0'..<='9'))) {
    parts.length()
  } else {
    0
  }
}

///|
/// The words of `text`: runs of ASCII letters, digits and `_-.:#%/`, and
/// runs of other letters, with no punctuation at their ends.
fn fact_words(text : String) -> Array[String] {
  let words = []
  let word = StringBuilder()
  let mut ascii = true
  let close = () => {
    let w = word.to_string().trim(chars=".:/-_").to_owned()
    word.reset()
    // `cksum:28331` is two words, `14:05` one.
    if numbers(w, ":") > 0 {
      words.push(w)
    } else {
      words.append(
        w.split(":").filter(p => p != "").map(p => p.to_owned()).to_array(),
      )
    }
  }
  for c in text {
    let plain = c.is_ascii()
    if plain != ascii {
      close()
      ascii = plain
    }
    if !plain || token_char(c) || c is ('.' | ':' | '#' | '%' | '/') {
      word.write_char(c)
    } else {
      close()
    }
  }
  close()
  words
}

///|
/// The version a word names, `v1.2.0` or `1.2.0`, or None.
fn word_version(word : String) -> Array[Int32]? {
  version_of(word.strip_prefix("v").unwrap_or(word[:]).to_owned())
}

///|
/// What a fact of `words` (`fact_words`) measured, as it wrote it: numbers with a unit, a fraction or
/// a decimal, a count or checksum of 4 digits or more, a digest. The
/// installed `build`, any other version, an issue, a clock time, a date, a
/// commit and a small bare number (a round, a try) are no measurement.
fn measures(words : Array[String], build : Array[Int32]) -> Array[String] {
  let out = []
  for i, w in words {
    let unit = w.trim_start(chars="0123456789.").to_owned()
    if word_version(w) == Some(build) {
      continue
    }
    if numbers(w, ".") is (1 | 2) {
      let measured_in = words
        .get(i + 1)
        .bind(next => {
          units
          .iter()
          .find_first(u => {
            next == u ||
            (!u.iter().all(c => c.is_ascii()) && next.has_prefix(u))
          })
        })
      if measured_in is Some(u) {
        out.push("\{w} \{u}")
      } else if w.contains(".") || w.length() >= 4 {
        out.push(w)
      }
    } else if unit.length() < w.length() && units.contains(unit) {
      out.push("\{w[:w.length() - unit.length()]} \{unit}")
    } else if numbers(w, "/") == 2 ||
      (
        w.length() >= 32 &&
        w.length() != 40 &&
        w.iter().all(c => c is ('0'..<='9' | 'a'..<='f' | 'A'..<='F'))
      ) {
      out.push(w)
    }
  }
  out
}
