///|
/// A report that moves nothing, past `tool` 1.`k`.0.
fn vain(k : Int32) -> Json {
  {
    "fact": "nothing measured",
    "next": Json::string(verify_each),
    "status": "waiting",
    "await": Json::string(past(k, false)),
  }
}

///|
/// Wake `k` of mandate `ship`, told once and answered with nothing: a
/// later build installed for `i`, a person's comment for any other `kind`.
async fn Trial::wakes_in_vain(
  self : Trial,
  k : Int32,
  kind : Char,
  installed : Int32,
) -> Unit {
  if kind == 'i' {
    self.probed(k.to_int64(), "1.\{k}.0")
  } else {
    self.clock(1000000L + k.to_int64() * 60000L)
    self.issue(k, comments=[("owner", "is the release out yet? \{k}")])
    self.briefing(["tick"]) |> ignore
  }
  self.reply(vain(installed))
  self.once("unchanged") |> ignore
}

///|
/// The store as 0.1.58 left it: each stall under `linked`, told or not, and
/// this build's steps to run again.
async fn Trial::counted_as_linked(self : Trial, told : Bool) -> Unit {
  self.sql(
    "UPDATE signals SET key='linked' WHERE kind='stalled' AND key='installed:tool'",
  )
  assert_eq(
    self.rows("SELECT count(*) FROM signals WHERE offered IS NOT NULL"),
    if told {
      "1\n"
    } else {
      "0\n"
    },
  )
  self.sql("DROP TABLE recounts")
  let step = @core.migrations.search_by(m => m.contains("TABLE recounts"))
  self.sql("PRAGMA user_version = \{step.unwrap()}")
}

///|
async test "stalls an earlier build counted as linked go on under what woke them: a comment after two installations is told of none, a third installation once, and an episode told before the upgrade never again" {
  // The wakes before the upgrade, those after, the leads told before and in
  // all, and the stalls then counted.
  let cases : Array[(String, String, Int32, Int32, Array[(String, Json)])] = [
    ("ii", "c", 0, 0, [("installed:tool", [1, 1]), ("linked", [1])]),
    ("ii", "i", 0, 1, [("installed:tool", [1, 1, 1])]),
    ("iii", "i", 1, 1, [("installed:tool", [1, 1, 1, 1])]),
  ]
  trials(cases, (t, case) => {
    let (before, after, told, leads, stalls) = case
    let t = t.with_tool()
    t.explorer("ship", policy="proactive")
    @fs.write_text(t.db + ".tool-version", "1.0.0")
    t.reply(merged(vain(0), { "fact": "tool 1.0.0 is installed" }))
    t.once("waiting") |> ignore
    let mut k = 0
    let mut installed = 0
    let wakes = async fn(kinds : String) {
      for kind in kinds {
        k += 1
        if kind == 'i' {
          installed = k
        }
        t.wakes_in_vain(k, kind, installed)
        // A lead it opens is told by the next pass and answered.
        t.reply(vain(installed))
        for _ in 0..<3 {
          t.pass() |> ignore
        }
      }
    }
    wakes(before)
    assert_eq(t.naming("a lead the runner measured"), told, msg=before)
    t.counted_as_linked(told > 0)
    wakes(after)
    let says = "\{before} then \{after}"
    let kept = t.stalled_by()
    kept.sort_by_key(s => s.0)
    assert_eq(kept, stalls, msg=says)
    assert_eq(t.naming("a lead the runner measured"), leads, msg=says)
    assert_eq(
      t.naming("woken by new evidence (installed:tool)"),
      leads,
      msg=says,
    )
    // The wait is kept: a later build is told once.
    let sent = t.messages()
    k += 1
    t.wakes_in_vain(k, 'i', k)
    assert_eq(t.naming("This host now has tool 1.\{k}.0"), 1, msg=says)
    assert_true(t.messages() == sent + 1, msg=says)
  })
}
