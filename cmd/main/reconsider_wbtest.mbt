///|
const DAY : Int64 = 86400000L

///|
/// Mandate `self`, proactive, following the stand-in issue and waiting for `awaited`, by
/// default the tool past 1.0.0, which never comes: its first turn reports an optimization of the
/// case `reference`, 2.0 s to 1.4 s, its criterion verified, the
/// compatibility path left untested; every later answer says nothing new,
/// after the landing `says` when given. App#1 lands at `landing` ms, unless
/// None; passes every 15 minutes, each a process of its own, until day 2,
/// then hourly to day 9. Answers the messages typed to the origin.
async fn Trial::optimized(
  self : Trial,
  reference~ : String = "app bench healthy, 37 turns",
  landing? : Int64,
  says? : String,
  awaited~ : String = "installed:tool>1.0.0",
) -> Array[String] {
  let t = self.with_tool()
  t.explorer("self", policy="proactive", criteria=["The batch is faster"])
  @fs.write_text(t.db + ".tool-version", "1.0.0")
  let waits = merged(nothing, { "await": Json::string(awaited) })
  t.reply(
    merged(waits, {
      "fact": "batched the reads: 2.0 s to 1.4 s at equal quality",
      "check": 1,
      "validation": "measurement",
      "reference": Json::string(reference),
      "before": "2.0",
      "after": "1.4",
      "timing": "work",
      "quality": "equal",
      "unknowns": "the fallback path without rex do",
      "unchanged": false,
    }),
  )
  t.once("waiting") |> ignore
  t.reply(waits)
  let mut at = 1000000L + 900000L
  let mut landed = false
  while at <= 1000000L + 9L * DAY {
    if !landed && landing is Some(l) && at >= l {
      t.app(1, "landing")
      t.clock(at)
      t.once("idle") |> ignore
      t.app(2, "closed", reason="landed as 96ed321c7cc8")
      if says is Some(fact) {
        t.reply(merged(waits, { "fact": Json::string(fact) }))
      }
      landed = true
    }
    t.through(at, at)
    at = at + (if at < 1000000L + 2L * DAY { 900000L } else { 3600000L })
  }
  assert_false(@fs.exists(t.db + ".launches"))
  t.queued("thread-a")
}

///|
/// Of `messages`, those reconsidering the last optimization.
fn reconsidered(messages : Array[String]) -> Array[String] {
  messages.filter(m => m.contains("Its last optimization took"))
}

///|
async test "a change that lands after an optimization, present at exhaustion, after a long quiet spell or waking a turn that does not name it, gets one concrete question in nine days" {
  for
    case in [
      (1000000L + HOUR, "installed:tool>1.0.0"),
      (1000000L + 4L * DAY, "installed:tool>1.0.0"),
      (1000000L + HOUR, "linked"),
    ] {
    trial(t => {
      let told = t.optimized(landing=case.0, awaited=case.1)
      let asks = reconsidered(told)
      assert_eq(asks.length(), 1, msg=told.join("\n----\n"))
      assert_true(
        asks[0].contains("app#1 (96ed321)") &&
        asks[0].contains("the fallback path without rex do") &&
        asks[0].contains("Rerun the same case"),
        msg=asks[0],
      )
    })
  }
}

///|
async test "no landing, a covered one, one in a checkout neither granted nor named, nine days of the same evidence: no question" {
  trial(t => assert_eq(reconsidered(t.optimized()), []))
  trial(t => {
    assert_eq(
      reconsidered(
        t.optimized(
          landing=1000000L + HOUR,
          awaited="linked",
          says="checked app#1: 1.4 s still",
        ),
      ),
      [],
    )
  })
  trial(t => {
    assert_eq(
      reconsidered(
        t.optimized(landing=1000000L + HOUR, reference="web bench healthy"),
      ),
      [],
    )
  })
}
