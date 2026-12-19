///|
/// What the origin reports on every turn of a cadence mandate: its one
/// criterion verified by measurement, a timing pair from `pair` (before,
/// after and the kind of time it is, any of them absent), and the wait for
/// tool 1.1.0 to be installed.
fn cadence_report(pair : Map[String, Json]) -> Json {
  merged(
    {
      "fact": "the runner's cadence was measured; the fix waits for its release",
      "next": "verify the installed build",
      "status": "waiting",
      "check": 1,
      "validation": "measurement",
      "reference": "scripts/action-bench.sh",
      "quality": "equal",
      "await": "installed:tool>1.0.0",
    },
    pair,
  )
}

///|
/// A timing pair: `before` and `after` seconds, of the kind `timing` names
/// unless it is empty.
fn pair(
  before : String,
  after : String,
  timing~ : String = "",
) -> Map[String, Json] {
  let p : Map[String, Json] = {
    "before": Json::string(before),
    "after": Json::string(after),
  }
  if timing != "" {
    p["timing"] = Json::string(timing)
  }
  p
}

///|
/// An ongoing, proactive cadence mandate with public research that follows the
/// stand-in tracker's one issue and waits for tool 1.1.0. Its first turn reports `first`; the
/// tracker then brings the same comment twice, and the turn it wakes
/// reports `then`, as does every turn after. The runner is let choose
/// through both due points of what that grounds, 4 hours of passes 15
/// minutes apart, each a process of its own; then tool 1.1.0 is installed,
/// told once, and that turn reports `then` too, verified. Answers the messages typed to the origin.
async fn Trial::cadence(
  self : Trial,
  first : Json,
  then : Json,
) -> Array[String] {
  let t = self.with_tool()
  @fs.write_text(t.db + ".tool-version", "1.0.0")
  t.explorer("cadence", policy="proactive", criteria=["Cadence holds"])
  t.runner(["explore", "cadence", "--research", "public"]) |> ignore
  t.reply(first)
  t.once("waiting") |> ignore
  let comment = [("owner", "the cadence change is in review")]
  t.issue(1, comments=comment)
  t.briefing(["tick"]) |> ignore
  t.issue(2, comments=comment)
  t.briefing(["tick"]) |> ignore
  t.clock(1060000L)
  t.reply(then)
  t.settled()
  // The same comment twice woke one turn.
  assert_eq(t.naming("the cadence change is in review"), 1)
  t.through(1000000L + HOUR / 4L, 1000000L + 4L * HOUR)
  @fs.write_text(t.db + ".tool-version", "1.1.0")
  t.clock(1000000L + 4L * HOUR + 60000L)
  // Verified installed, the same pair repeated, the wait over.
  guard then is Object(fields) else { fail("not a report") }
  let verified : Map[String, Json] = Map([])
  for k, v in fields {
    if k != "await" {
      verified[k] = v
    }
  }
  verified["fact"] = "tool 1.1.0 verified: the cadence holds"
  t.reply(Json::object(verified))
  t.settled()
  for _ in 0..<3 {
    t.once("idle") |> ignore
  }
  assert_eq(t.naming("This host now has tool 1.1.0"), 1)
  t.queued("thread-a")
}

///|
/// The turn due now delivered, answered with the report set and applied:
/// waiting, or unchanged when it repeats the evidence.
async fn Trial::settled(self : Trial) -> Unit {
  self.answer_due("cadence")
  let applied = self.pass()
  assert_true(
    applied is { "runner": "unchanged" | "waiting", .. },
    msg=applied.stringify(),
  )
}

///|
/// Of `messages`, those asking to cut a measured time, and those asking
/// how others reach a measured result faster.
fn elapsed_asks(messages : Array[String]) -> (Array[String], Array[String]) {
  (
    messages.filter(m => m.contains("can that time be cut")),
    messages.filter(m => m.contains("how do comparable tools or methods")),
  )
}

///|
async test "a planned interval, a simulated clock step, pickup lag or a pair of unstated kind is kept as evidence and asks neither elapsed-work question nor its research" {
  for
    p in [
      pair("7200", "900", timing="planned"),
      pair("7200", "900", timing="simulated"),
      pair("62", "1.5", timing="lag"),
      pair("7200", "900"),
    ] {
    trial(t => {
      let report = cadence_report(p)
      let told = t.cadence(report, report)
      let (cut, research) = elapsed_asks(told)
      assert_eq(cut.length(), 0, msg=cut.join("\n"))
      assert_eq(research.length(), 0, msg=research.join("\n"))
      // Kept as the evidence the origin gave, its kind with it.
      let shown = invoke(t.exe, t.db, ["show", "cadence"])
      guard shown is { "mandate": { "findings": f, .. }, .. } else {
        fail(shown.stringify())
      }
      assert_true(
        f is { "after_seconds": Number(_, ..), .. },
        msg=f.stringify(),
      )
      match p.get("timing") {
        Some(kind) =>
          assert_true(f is { "timing": k, .. } && k == kind, msg=f.stringify())
        None => assert_false(f is { "timing": _, .. }, msg=f.stringify())
      }
    })
  }
}

///|
async test "measured work, alone or after a planned interval, asks each elapsed-work question once, of the work's time only" {
  for
    case in [
      (
        pair("7200", "900", timing="work"),
        pair("7200", "900", timing="work"),
        "900",
      ),
      (
        pair("1.205", "1.248", timing="work"),
        pair("1.205", "1.248", timing="work"),
        "1.248",
      ),
      (
        pair("1.205", "1.248", timing="work"),
        pair("7200", "900", timing="planned"),
        "1.248",
      ),
    ] {
    let (first, then, after) = case
    trial(t => {
      let told = t.cadence(cadence_report(first), cadence_report(then))
      let (cut, research) = elapsed_asks(told)
      assert_eq(cut.length(), 1, msg=told.join("\n----\n"))
      assert_eq(research.length(), 1, msg=told.join("\n----\n"))
      for m in [..cut, ..research] {
        assert_true(m.contains("took \{after} s"), msg=m)
      }
    })
  }
}

///|
async test "beside a planned interval a sustained Rex slowdown is still one measured lead, and the interval asks no elapsed-work question" {
  trial(t => {
    let t = t.with_tool()
    @fs.write_text(t.db + ".tool-version", "1.0.0")
    t.explorer("cadence", follow=false, policy="proactive", criteria=[
      "Cadence holds",
    ])
    t.reply(cadence_report(pair("7200", "900", timing="planned")))
    t.once("waiting") |> ignore
    t.inspecting(5, 1000000L)
    @fs.write_text(t.db + ".rex-slow", "0.6")
    t.reply(merged(nothing, { "fact": "Rex was swapping: no tool fault" }))
    let turn = t.slowed_until_delivered("cadence", 5)
    t.answer_turn("cadence", turn.to_int())
    t.once("unchanged") |> ignore
    @fs.remove(t.db + ".rex-slow")
    assert_true(
      t.queued("thread-a")[1].contains("a lead the runner measured"),
      msg=t.queued("thread-a")[1],
    )
    t.reply(nothing)
    t.through(1000000L + HOUR / 4L, 1000000L + 4L * HOUR)
    let (cut, research) = elapsed_asks(t.queued("thread-a"))
    assert_eq(cut.length() + research.length(), 0, msg=cut.join("\n"))
    assert_eq(t.naming("a lead the runner measured"), 1)
  })
}

///|
async test "a report names its pair's kind of time beside both timings, one of those the manual lists, and the turn's rules tell the origin how" {
  let exe = binary()
  with_store(db => {
    invoke(exe, db, create()) |> ignore
    let report = [
      ..action("report", 1, "cadence"),
      "--fact",
      "the pass interval moved",
      "--next",
      "Check outcome",
    ]
    invoke(exe, db, [..report, "--timing", "planned"], exit=2) |> ignore
    invoke(
      exe,
      db,
      [..report, "--before", "7200", "--after", "900", "--timing", "wall"],
      exit=2,
    )
    |> ignore
    assert_true(
      invoke(
        exe,
        db,
        [..report, "--before", "7200", "--after", "900", "--timing", "planned"],
      )
      is {
        "mandate": {
          "findings": { "after_seconds": 900, "timing": "planned", .. },
          ..
        },
        ..
      },
    )
  })
  trial(t => {
    t.explorer("cadence", follow=false, policy="proactive")
    t.reply(nothing)
    t.once("unchanged") |> ignore
    for kind in @core.timings {
      assert_true(
        t.last_prompt().contains("\{kind.0} (\{kind.1})"),
        msg=t.last_prompt(),
      )
    }
    assert_true(t.last_prompt().contains("never guess it from a value"))
  })
}

///|
async test "measured work reported before a steer grounds no elapsed-work question after it, as the steer clears its findings" {
  trial(t => {
    t.explorer("cadence", follow=false, policy="proactive", criteria=[
      "Cadence holds",
    ])
    t.reply(
      merged(cadence_report(pair("7200", "900", timing="work")), {
        "await": "owner",
      }),
    )
    t.once("waiting") |> ignore
    guard invoke(t.exe, t.db, ["show", "cadence"])
      is { "mandate": { "revision": Number(r, ..), .. }, .. } else {
      fail("no revision")
    }
    invoke(t.exe, t.db, [
      "steer",
      "cadence",
      "--revision",
      r.to_int().to_string(),
      "--key",
      "redirect",
      "--words",
      "Keep startup fast",
      "--outcome",
      "Fast startup",
      "--scope",
      "Samples",
      "--criterion",
      "Startup holds",
      "--next",
      "Measure startup",
    ])
    |> ignore
    t.reply(merged(nothing, { "await": "owner" }))
    t.through(1000000L, 1000000L + 4L * HOUR)
    let (cut, research) = elapsed_asks(t.queued("thread-a"))
    assert_eq(cut.length() + research.length(), 0, msg=cut.join("\n"))
  })
}
