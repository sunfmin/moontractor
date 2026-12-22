///|
/// Each pair is one complete execution of the referenced workload.
/// Keep bad pairs in the exported series so a comparison cannot silently
/// improve when a slower run failed its quality check.
fn compare(tx : @db.Tx, id : String) -> @core.Answer raise {
  let samples : Array[Json] = []
  let mut reference = None
  let mut equal = 0
  let mut work = 0
  let mut low_a = 0.0
  let mut high_a = 0.0
  let mut low_b = 0.0
  let mut high_b = 0.0
  for
    row in tx.query(
      "SELECT request FROM history WHERE id=? AND brief IS NOT NULL ORDER BY seq",
      [Text(id)],
    ) {
    let report = @json.parse(row.text(0))
    if report is { "verb": "steer", .. } {
      samples.clear()
      reference = None
      equal = 0
      work = 0
    }
    guard report
      is { "verb": "report", "before": String(a), "after": String(b), .. } else {
      continue
    }
    let a = @string.parse_double(a)
    let b = @string.parse_double(b)
    if samples.is_empty() {
      low_a = a
      low_b = b
      high_a = a
      high_b = b
      reference = Some(field(report, "reference"))
    }
    let ok = field(report, "quality") == "equal" &&
      field(report, "failed") == "" &&
      field(report, "reference") != "" &&
      Some(field(report, "reference")) == reference
    if ok {
      equal = equal + 1
      if field(report, "timing") == "work" {
        work = work + 1
      }
    }
    low_a = low_a.min(a)
    high_a = high_a.max(a)
    low_b = low_b.min(b)
    high_b = high_b.max(b)
    for (side, value) in [("A", a), ("B", b)] {
      samples.push({
        "side": Json::string(side),
        "value": Json::number(value),
        "work": 1,
        "errors": if ok {
          0
        } else {
          1
        },
      })
    }
  }
  let pairs = samples.length() / 2
  let verdict = if equal < pairs || pairs < 5 {
    "insufficient"
  } else if low_b > high_a {
    "regression"
  } else if low_a > high_b {
    "improvement"
  } else {
    "noise"
  }
  handoff({
    "runner": "comparison",
    "cursor": Json::string(tx.cursor()),
    "reference": ToJson::to_json(reference),
    "verdict": Json::string(verdict),
    "runs": {
      "metric": "elapsed",
      "unit": "seconds",
      "better": "lower",
      "samples": Json::array(samples),
    },
    "outcomes": outcomes(tx, id, {
      pairs,
      equal,
      work,
      before: (low_a, high_a),
      after: (low_b, high_b),
      verdict,
    }),
  })
}

///|
fn totals(tx : @db.Tx) -> Json raise {
  let at = @jobs.clock(tx)
  Json::array(
    tx
    .query(tallies, [Int64(at), Int64(at)])
    .map(r => {
      let metrics : Map[String, Json] = { "id": Json::string(r.text(0)) }
      for
        i, k in [
          "calls", "verified", "progress", "unchanged", "deferred", "experiments",
          "wait_ms", "elapsed_ms", "retries", "end_to_end_ms",
        ] {
        metrics[k] = Json::number(r.int64(i + 1).to_double())
      }
      Json::object(metrics)
    }),
  )
}

///|
/// Every attempt's exact totals per mandate, read from the `tallied` index
/// alone, never the attempts' rows: the clock for unfinished ones, twice.
let tallies : String =
  #|SELECT id,COUNT(pid),SUM(outcome='verified'),SUM(outcome='progress'),
  #| SUM(outcome='unchanged'),SUM(outcome='deferred'),SUM(phase='experiment'),
  #| SUM(CASE WHEN pid IS NOT NULL OR outcome NOT IN ('deferred','unlaunched','superseded','interrupted','checking') THEN started-due ELSE 0 END),
  #| SUM(COALESCE(ended,?)-started), SUM(retry), MAX(COALESCE(ended,?))-MIN(due)
  #|FROM attempts GROUP BY id ORDER BY id
