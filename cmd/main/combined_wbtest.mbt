///|
/// Three leads of ordinary benefit about one problem, each a question of
/// its own on evidence of its own.
let slow_status : Array[Json] = [
  slow_lead(
    "whether status reads the whole history", "a trace shows 40 MB read",
  ),
  slow_lead(
    "does the config parser run for every plan", "a profile shows 312 parses",
  ),
  slow_lead(
    "is the socket reopened between calls", "lsof shows 9 sockets a call",
  ),
]

///|
/// A lead about the problem "slow status".
fn slow_lead(question : String, evidence : String) -> Json {
  {
    "question": Json::string(question),
    "problem": "slow status",
    "why": "people wait for it",
    "value": "ordinary",
    "cost": "low",
    "evidence": Json::string(evidence),
  }
}

///|
/// A wait for the owner whose report leaves `leads`.
fn leaving(leads : Array[Json]) -> Json {
  merged(nothing, { "await": "owner", "leads": Json::array(leads) })
}

///|
/// The details of turn `turn` of mandate `id`, as its conversation in
/// block:a reads them.
async fn Trial::turn(self : Trial, id : String, turn : Int32) -> Json {
  self.runner(["turn", id, "--turn", turn.to_string()])
}

///|
/// The questions turn `turn` of mandate `id` carried together: each its
/// number, by its question.
async fn Trial::together(
  self : Trial,
  id : String,
  turn : Int32,
) -> Map[String, Json] {
  let out = Map([])
  if self.turn(id, turn)
    is { "together": { "questions": Array(questions), .. }, .. } {
    for q in questions {
      guard q is { "number": Number(_, ..) as n, "question": String(text), .. } else {
        fail(q.stringify())
      }
      out[text.to_string()] = n
    }
  }
  out
}

///|
/// What status says of mandate `id`'s questions told and not answered: each
/// one's question.
async fn Trial::unanswered(self : Trial, id : String) -> Array[String] {
  match self.exploration(id) {
    { "unanswered": Array(all), .. } =>
      all.map(q => {
        match q {
          { "question": String(text), "evidence": String(_), .. } =>
            text.to_string()
          _ => q.stringify()
        }
      })
    _ => []
  }
}

///|
/// The number of the turn a pass delivered.
async fn Trial::sends(self : Trial) -> Int32 {
  guard self.once("delivered") is { "turn": Number(n, ..), .. } else {
    fail("nothing delivered")
  }
  n.to_int()
}

///|
fn question_of(lead : Json) -> String {
  match lead {
    { "question": String(q), .. } => q.to_string()
    _ => ""
  }
}

///|
async test "three leads about one problem reach an idle conversation as one message with their common question and all their evidence, none while it is busy, and are never asked one by one after" {
  trial(t => {
    t.explorer("app", follow=false)
    t.reply(leaving(slow_status))
    t.once("unchanged") |> ignore
    assert_true(
      t.exploration("app")
      is {
        "queued_count": 3,
        "selected": { "together": [_, _], "reason": String(why), .. },
        ..
      } &&
      why.contains("2 more question(s) about “slow status”"),
      msg=t.exploration("app").stringify(),
    )
    let due = t.due_at("app")
    assert_eq(due, 1000000L + HOUR / 2L)
    // Busy with other work: nothing typed.
    @fs.write_text(t.db + ".rex-state.block:a", "working")
    t.clock(due)
    t.once("deferred") |> ignore
    assert_eq(t.messages(), 1)
    @fs.write_text(t.db + ".rex-state.block:a", "idle")
    t.clock(t.due_at("app"))
    let turn = t.sends()
    let told = t.queued("thread-a")[1]
    assert_true(told.contains("“slow status”"), msg=told)
    for lead in slow_status {
      assert_true(told.contains(question_of(lead)), msg=told)
    }
    let details = t.turn("app", turn).stringify()
    for text in ["40 MB read", "312 parses", "9 sockets a call"] {
      assert_true(details.contains(text), msg=details)
    }
    // Its answer names none of them: each stays, unanswered, unasked.
    t.reply(merged(nothing, { "await": "owner" }))
    t.answer_turn("app", turn)
    t.once("unchanged") |> ignore
    assert_eq(t.unanswered("app").length(), 3)
    t.quiet_until(due + HOUR, due + 24L * HOUR)
    assert_eq(t.messages(), 2)
  })
}

///|
async test "leads about the problem the next step works on go with that step, no message of their own; an unrelated lead stays queued and an urgent mandate's step goes alone" {
  for urgent in [false, true] {
    trial(t => {
      t.explorer("app", follow=false)
      if urgent {
        invoke(t.exe, t.db, [
          "steer", "app", "--key", "steer", "--revision", "1", "--words", "Hurry",
          "--outcome", "Validated", "--scope", "Samples", "--criterion", "Verify",
          "--next", "Start", "--mode", "ongoing", "--priority", "urgent",
        ])
        |> ignore
      }
      let other : Json = {
        "question": "whether a cold cache slows the first pass",
        "problem": "cold cache",
        "value": "high",
      }
      t.reply({
        "fact": "a status read takes 3.1 s",
        "problem": "slow status",
        "next": "reproduce the slow status on a copy of the store",
        "status": "ready",
        "leads": [..slow_status, other],
      })
      t.once("progress") |> ignore
      let turn = t.sends()
      let told = t.queued("thread-a")[1]
      assert_true(told.contains("reproduce the slow status"), msg=told)
      assert_false(told.contains("cold cache"), msg=told)
      if urgent {
        assert_false(told.contains(question_of(slow_status[0])), msg=told)
        assert_eq(t.together("app", turn).length(), 0)
        return
      }
      for lead in slow_status {
        assert_true(told.contains(question_of(lead)), msg=told)
      }
      let numbers = t.together("app", turn)
      assert_eq(numbers.length(), 3)
      // Two of them answered on evidence of their own.
      t.reply(
        merged(nothing, {
          "await": "owner",
          "answered": [
            {
              "number": numbers[question_of(slow_status[0])],
              "fact": "the read is 40 MB: bounded, 0.4 s",
            },
            {
              "number": numbers[question_of(slow_status[1])],
              "fact": "one parse a call after the cache",
            },
          ],
        }),
      )
      t.answer_turn("app", turn)
      t.once("unchanged") |> ignore
      assert_eq(t.unanswered("app"), [question_of(slow_status[2])])
      // The unrelated one is asked alone, 15 minutes on; the rest never.
      t.clock(t.due_at("app"))
      t.reply(merged(nothing, { "await": "owner" }))
      t.once("unchanged") |> ignore
      let told = t.queued("thread-a")[2]
      assert_true(
        told.contains("cold cache") && !told.contains("slow status"),
        msg=told,
      )
      t.quiet_until(1000000L + 2L * HOUR, 1000000L + 24L * HOUR)
      assert_eq(t.messages(), 3)
      assert_eq(t.unanswered("app"), [question_of(slow_status[2])])
    })
  }
}

///|
async test "an answer that covers part of a group leaves the rest kept and unasked; new evidence asks that one once more, and an answer that claims what it may not is refused" {
  trial(t => {
    t.explorer("app", follow=false)
    t.reply(leaving(slow_status))
    t.once("unchanged") |> ignore
    t.clock(t.due_at("app"))
    let turn = t.sends()
    let numbers = t.together("app", turn)
    let first = numbers[question_of(slow_status[0])]
    let second = numbers[question_of(slow_status[1])]
    // One fact for two, or a number that is none of its own: nothing kept.
    t.reply(
      merged(nothing, {
        "await": "owner",
        "answered": [
          { "number": first, "fact": "one fix" },
          { "number": second, "fact": "one fix" },
        ],
      }),
    )
    t.answer_turn("app", turn)
    t.once("rejected") |> ignore
    assert_eq(t.unanswered("app").length(), 3)
    // Corrected: one answered; the rest said again on the same evidence.
    let kept = merged(leaving(slow_status), {
      "answered": [{ "number": first, "fact": "bounded: 0.4 s" }],
    })
    t.reply(kept)
    t.once("unchanged") |> ignore
    let left = [question_of(slow_status[1]), question_of(slow_status[2])]
    assert_eq(t.unanswered("app"), left)
    let messages = t.messages()
    t.quiet_until(1000000L + 2L * HOUR, 1000000L + 8L * HOUR)
    assert_eq(t.messages(), messages)
    // Genuinely new evidence for one, found by other work: asked once.
    let again = slow_lead(
      question_of(slow_status[1]),
      "a new trace: 900 parses",
    )
    t.reply(leaving([again]))
    t.runner(["explore", "app"]) |> ignore
    t.once("unchanged") |> ignore
    assert_eq(t.unanswered("app"), [question_of(slow_status[2])])
    t.clock(t.due_at("app"))
    t.once("unchanged") |> ignore
    let told = t.queued("thread-a").last().unwrap()
    assert_true(told.contains(question_of(again)), msg=told)
    assert_false(told.contains(question_of(slow_status[2])), msg=told)
    let messages = t.messages()
    t.quiet_until(1000000L + 10L * HOUR, 1000000L + 30L * HOUR)
    assert_eq(t.messages(), messages)
    assert_eq(t.unanswered("app"), [question_of(slow_status[2])])
  })
}

///|
async test "two mandates of disjoint scopes in one conversation never share a message, though both name the same problem" {
  trial(t => {
    for id in ["app", "lib"] {
      t.explorer(id, follow=false)
      t.reply(
        leaving(
          slow_status[:2]
          .to_owned()
          .map(l => {
            merged(l, { "question": Json::string("\{id}: " + question_of(l)) })
          }),
        ),
      )
      t.once("unchanged") |> ignore
    }
    t.clock(1000000L + HOUR)
    t.reply(merged(nothing, { "await": "owner" }))
    t.once("unchanged") |> ignore
    t.once("unchanged") |> ignore
    let told = t.queued("thread-a")[2:].to_owned()
    assert_eq(told.length(), 2)
    for m in told {
      assert_true(m.contains("app: ") != m.contains("lib: "), msg=m)
    }
    t.quiet_until(1000000L + 2L * HOUR, 1000000L + 12L * HOUR)
    assert_eq(t.messages(), 4)
  })
}

///|
async test "a refused or deferred delivery keeps the whole group for the next try, one maybe typed is never sent again, and a switched or closed origin loses none of it" {
  // Another conversation in front, then a refusal: sent once, whole.
  trial(t => {
    t.explorer("app", follow=false)
    t.reply(leaving(slow_status))
    t.once("unchanged") |> ignore
    t.clock(t.due_at("app"))
    @fs.write_text(t.db + ".rex-thread.block:a", "thread-z")
    t.once("deferred") |> ignore
    @fs.write_text(t.db + ".rex-thread.block:a", "thread-a")
    t.clock(t.due_at("app"))
    @fs.write_text(t.db + ".deliver-fail", "")
    t.once("undelivered") |> ignore
    @fs.remove(t.db + ".deliver-fail")
    assert_true(t.exploration("app") is { "queued_count": 3, .. })
    t.clock(t.due_at("app"))
    let turn = t.sends()
    assert_eq(t.together("app", turn).length(), 3)
    assert_eq(t.messages(), 2)
    // Taken over by another conversation before it answered: kept.
    t.conversation("block:b", "thread-b")
    t.from(t.in_rex("block:b", "thread-b"), ["runner", "bind", "app"]) |> ignore
    assert_eq(t.unanswered("app").length(), 3)
    t.quiet_until(1000000L + 2L * HOUR, 1000000L + 12L * HOUR)
    assert_eq(t.messages(), 2)
    // Its block closed: the mandate stops, its questions still kept.
    t.close_block("block:b")
    t.once("idle") |> ignore
    assert_eq(t.shown("app"), "stopped")
    assert_eq(t.rows("SELECT COUNT(*) FROM backlog WHERE state='shown'"), "3\n")
  })
  // Typed, but Rex never said so: resolved by hand, asked no more.
  trial(t => {
    t.explorer("app", follow=false)
    t.reply(leaving(slow_status))
    t.once("unchanged") |> ignore
    t.clock(t.due_at("app"))
    @fs.write_text(t.db + ".deliver-silent", "")
    guard t.once("uncertain") is { "turn": Number(turn, ..), .. } else {
      fail("no turn")
    }
    @fs.remove(t.db + ".deliver-silent")
    t.runner(["resolve", turn.to_int().to_string()]) |> ignore
    t.quiet_until(1000000L + 2L * HOUR, 1000000L + 12L * HOUR)
    assert_eq(t.messages(), 2)
    assert_eq(t.unanswered("app").length(), 3)
  })
}

///|
async test "a runner killed while it types a group sends none of it again: after a restart and the turn given up by hand, each question stays unanswered with its evidence" {
  trial(t => {
    t.explorer("app", follow=false)
    t.reply(leaving(slow_status))
    t.once("unchanged") |> ignore
    t.clock(t.due_at("app"))
    @fs.remove(t.db + ".deliver-calls")
    @fs.write_text(t.db + ".deliver-hang", "")
    let job = queued_id(t.runner(["once"]))
    @async.with_timeout(10000, () => {
      while !@fs.exists(t.db + ".deliver-calls") {
        @async.sleep(10)
      }
    })
    let pid = t
      .rows("SELECT runner FROM jobs WHERE id='\{job}'")
      .trim()
      .to_owned()
    @process.run("kill", ["-KILL", pid]) |> ignore
    @fs.remove(t.db + ".deliver-hang")
    @async.with_timeout(10000, () => {
      while t.queued("thread-a").length() < 2 {
        @async.sleep(10)
      }
    })
    t.clock(1000000L + HOUR)
    t.once("idle") |> ignore
    let turn = t
      .rows("SELECT turn FROM attempts WHERE outcome='uncertain'")
      .trim()
      .to_owned()
    assert_eq(t.unanswered("app").length(), 3)
    t.runner(["resolve", turn]) |> ignore
    t.quiet_until(1000000L + 2L * HOUR, 1000000L + 12L * HOUR)
    assert_eq(t.messages(), 2)
    assert_eq(t.unanswered("app").length(), 3)
  })
}

///|
async test "an installation that comes while a group is out is told once, right after its answer, and the group not again" {
  trial(t => {
    let t = t.with_tool()
    t.explorer("app", follow=false)
    @fs.write_text(t.db + ".tool-version", "1.0.0")
    let wait = merged(nothing, { "await": "installed:tool>1.0.0" })
    t.reply(merged(wait, { "leads": Json::array(slow_status) }))
    t.once("unchanged") |> ignore
    let due = t.due_at("app")
    t.clock(due)
    let turn = t.sends()
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.clock(due + 60000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    t.reply(wait)
    t.answer_turn("app", turn)
    t.clock(due + 120000L)
    t.once("unchanged") |> ignore
    t.told_once(due + 120000L)
    assert_eq(t.messages(), 3)
    assert_eq(t.naming("“slow status”"), 1)
  })
}
