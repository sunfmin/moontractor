///|
/// What `runner compare` reads of mandate `id`'s outcomes: the store and
/// the calls made of Rex the same after it as before.
async fn Trial::outcomes(self : Trial, id : String) -> Json {
  self.rex_lines() |> ignore
  let before = self.dump()
  guard self.runner(["compare", id]) is { "outcomes": out, .. } else {
    fail("no outcomes")
  }
  assert_true(before == self.dump())
  assert_eq(self.rex_lines(), [])
  out
}

///|
/// Part `name` of `section`, as "count of how many", "unknown" for a count
/// not known.
fn part_of(out : Json, section : String, name : String) -> String {
  guard out is Object(sections) &&
    sections.get(section) is Some(Object(parts)) &&
    parts.get(name) is Some({ "count": count, "of": of, .. }) else {
    return "none"
  }
  let count = if count is Null { "unknown" } else { count.stringify() }
  "\{count} of \{of.stringify()}"
}

///|
async test "two projects on the shared defaults read apart: three leads in one message, partly then wholly verified once installed, against a direction research declined" {
  trial(t => {
    let t = t.with_tool()
    @fs.write_text(t.db + ".tool-version", "1.0.0")
    t.explorer("app", follow=false, policy="proactive")
    assert_eq(
      part_of(t.outcomes("app"), "reliability", "missed"),
      "unknown of 0",
    )
    t.reply(
      merged(leaving(slow_status), {
        "await": "installed:tool>1.0.0",
        "problem": "slow status",
        "unchanged": false,
      }),
    )
    t.once("waiting") |> ignore
    t.clock(t.due_at("app"))
    let turn = t.sends()
    let numbers = t.together("app", turn)
    assert_eq(numbers.length(), 3)
    // Partial: one question of three settled, the problem still open.
    t.reply(
      merged(nothing, {
        "await": "installed:tool>1.0.0",
        "problem": "slow status",
        "answered": [
          { "number": numbers[question_of(slow_status[0])], "fact": "bounded" },
        ],
      }),
    )
    t.answer_turn("app", turn)
    t.once("unchanged") |> ignore
    let partly = t.outcomes("app")
    assert_eq(part_of(partly, "exploration", "questions_answered"), "1 of 3")
    assert_eq(part_of(partly, "verified", "installed_and_verified"), "0 of 1")
    assert_eq(part_of(partly, "verified", "pending"), "1 of 1")
    // Installed, the rest is settled and the problem verified on it.
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.clock(1000000L + HOUR)
    t.reply({
      "fact": "tool 1.1.0 answers status in 0.4 s",
      "next": "watch",
      "status": "waiting",
      "await": "owner",
      "check": 2,
      "validation": "measurement",
      "reference": "runs/1.1.0",
      "problem": "slow status",
      "resolved": true,
      "answered": [
        { "number": numbers[question_of(slow_status[1])], "fact": "one parse" },
        { "number": numbers[question_of(slow_status[2])], "fact": "one socket" },
      ],
    })
    t.once("waiting") |> ignore
    let app = t.outcomes("app")
    for
      (section, name, want) in [
        ("reliability", "missed", "0 of 3"),
        ("reliability", "answered", "3 of 3"),
        ("human_time", "moved_nothing", "1 of 3"),
        ("verified", "installed_and_verified", "1 of 1"),
        ("verified", "criteria_attested", "1 of 2"),
        ("exploration", "turns", "1 of 3"),
        ("exploration", "questions_answered", "3 of 3"),
      ] {
      assert_eq(part_of(app, section, name), want, msg=name)
    }
    // The other project, whose research declined its one direction.
    let due = t.researcher("lib", research="local")
    t.clock(due)
    t.reply(
      merged(nothing, {
        "research": {
          "decision": "rejected",
          "reason": "no grouping keeps an ask apart",
          "access": "local",
          "unknowns": "how others do it",
          "reopen_when": "bursts carry asks",
        },
      }),
    )
    t.once("unchanged") |> ignore
    let lib = t.outcomes("lib")
    assert_eq(part_of(lib, "verified", "declined"), "1 of 1")
    assert_eq(part_of(lib, "reliability", "answered"), "2 of 2")
    assert_eq(t.outcomes("app"), app)
  })
}
