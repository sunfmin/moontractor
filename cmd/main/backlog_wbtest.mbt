///|
/// An hour, in clock milliseconds.
const HOUR : Int64 = 3600000L

///|
/// Four criteria none of whose evidence the healthy fixture has: four
/// distinct questions its own evidence grounds.
let four_criteria : Array[String] = [
  "Cross-client check", "Performance", "Cold start", "Upgrade path",
]

///|
/// The exploration status shows for mandate `id`.
async fn Trial::exploration(self : Trial, id : String) -> Json {
  guard self.plan(id) is { "exploration": e, .. } else {
    fail("no exploration: " + self.plan(id).stringify())
  }
  e
}

///|
async test "a healthy proactive mandate with no lead is asked four distinct grounded questions of ordinary benefit 30 minutes apart, then 6 hours on after three found nothing, then none; evidence-only and off are asked none" {
  for policy in ["proactive", "evidence", "off"] {
    trial(t => {
      t.explorer("h", follow=false, policy~, criteria=four_criteria)
      t.reply(merged(nothing, { "await": "owner" }))
      t.once("unchanged") |> ignore
      if policy == "proactive" {
        let mut at = 1000000L
        for i, gap in [HOUR / 2L, HOUR / 2L, HOUR / 2L, 6L * HOUR] {
          assert_eq(t.due_at("h"), at + gap)
          t.reply(nothing)
          t.clock(at + gap - 1L)
          t.once("idle") |> ignore
          t.clock(at + gap)
          t.once("unchanged") |> ignore
          let told = t.queued("thread-a")[i + 1]
          assert_true(
            told.contains("a question from this mandate's own evidence") &&
            told.contains("Criterion \{i + 1}, “\{four_criteria[i]}”") &&
            told.contains("Choose how to look into it"),
            msg=told,
          )
          at = at + gap
        }
        // Every question its evidence grounds is told on that evidence:
        // nothing more, and no stock text in its place.
        assert_true(
          t.exploration("h")
          is {
            "policy": "proactive",
            "quiet": 4,
            "slowed": true,
            "told": 4,
            "found": 0,
            ..
          } &&
          !t.plan("h").stringify().contains("due_ms"),
          msg=t.plan("h").stringify(),
        )
        t.quiet_until(at + 900000L, at + 24L * HOUR)
        assert_eq(t.messages(), 5)
      } else {
        t.quiet_until(1900000L, 1000000L + 13L * HOUR)
        assert_eq(t.messages(), 1)
      }
      assert_eq(t.reviewers(), 0)
      assert_false(@fs.exists(t.db + ".launches"))
    })
  }
}

///|
async test "a question the runner chooses is told in the owner's language, one sentence with its numbers" {
  trial(t => {
    t.explorer(
      "zh",
      follow=false,
      policy="proactive",
      words="验证跨客户端发布",
      criteria=["冷启动时间"],
    )
    t.reply(merged(nothing, { "await": "owner" }))
    t.once("unchanged") |> ignore
    t.clock(1000000L + 2L * HOUR)
    t.reply(merged(nothing, { "fact": "冷启动没有可用的检查" }))
    t.once("unchanged") |> ignore
    let told = t.queued("thread-a")[1]
    assert_true(
      told.contains("从这个任务自己的证据里挑出一个问题") &&
      told.contains(
        "验收标准 1「冷启动时间」经过 1 轮仍没有证据",
      ) &&
      !told.contains("Criterion"),
      msg=told,
    )
  })
}

///|
async test "one answer's leads are ranked by benefit, cost and novelty, a rewording merged, the winner explained; the queue keeps 12, a better one replacing the lowest, and another mandate's stays its own" {
  trial(t => {
    t.explorer("mix", follow=false)
    let lead = (question : String, value : String, cost : String) => {
      Json::object({
        "question": Json::string(question),
        "why": "it costs time on every pass",
        "value": Json::string(value),
        "cost": Json::string(cost),
      })
    }
    t.reply(
      merged(nothing, {
        "await": "owner",
        "lead": "whether the first pass is slow on a cold cache",
        "leads": [
          lead("whether status reads the whole history", "high", "high"),
          lead("whether the poll interval wastes CPU", "ordinary", "low"),
          lead("Does status read all of the history?", "high", "high"),
          lead("whether the disk fills within a year", "high", "low"),
        ],
      }),
    )
    t.once("unchanged") |> ignore
    let e = t.exploration("mix")
    assert_true(
      e
      is {
        "queued_count": 4,
        "selected": {
          "source": "agent",
          "question": "whether the disk fills within a year",
          "reason": String(reason),
          ..
        },
        "queued": [
          { "question": "whether the disk fills within a year", .. },
          { "question": "whether the first pass is slow on a cold cache", .. },
          { "question": "whether status reads the whole history", .. },
          { "question": "whether the poll interval wastes CPU", .. },
        ],
        ..
      } &&
      reason.contains(
        "ranked first of 4: high benefit, low cost to verify, a new subject",
      ),
      msg=e.stringify(),
    )
    assert_eq(t.due_at("mix"), 1000000L + 900000L)
    // Twelve ordinary questions more: the queue keeps 12, the older first.
    let nouns = [
      "parser", "socket", "index", "logger", "scheduler", "encoder", "watcher", "renderer",
      "uploader", "resolver", "compactor", "throttle",
    ]
    t.clock(1000000L + 900000L)
    t.reply(
      merged(nothing, {
        "leads": Json::array(
          nouns.map(n => {
            lead("whether the \{n} allocates per call", "ordinary", "medium")
          }),
        ),
      }),
    )
    t.once("unchanged") |> ignore
    let kept = t.exploration("mix").stringify()
    assert_true(kept.contains("\"queued_count\":12"), msg=kept)
    // A better one replaces the lowest, the newest of the ordinary ones.
    t.clock(t.due_at("mix"))
    t.reply(
      merged(nothing, {
        "leads": [lead("whether reviews time out under load", "high", "low")],
      }),
    )
    t.once("unchanged") |> ignore
    let e = t.exploration("mix")
    assert_true(
      e
      is {
        "queued_count": 12,
        "selected": { "question": "whether reviews time out under load", .. },
        ..
      },
      msg=e.stringify(),
    )
    // Another mandate's backlog is its own.
    t.explorer("other", follow=false)
    assert_false(
      t.exploration("other") is { "queued_count": _, .. },
      msg=t.exploration("other").stringify(),
    )
  })
}

///|
async test "a question told before or about a resolved problem comes back only with new evidence, renewed and first" {
  trial(t => {
    t.explorer("again", follow=false)
    t.reply({
      "fact": "status re-reads its config on each call",
      "problem": "config rereads",
      "resolved": true,
      "next": "run the cross-client check once client B is here",
      "status": "waiting",
      "await": "owner",
      "leads": [
        {
          "question": "whether the config is reread",
          "problem": "config rereads",
        },
        { "question": "whether the poll interval wastes CPU" },
      ],
    })
    t.once("waiting") |> ignore
    // Only the open question is queued.
    assert_true(
      t.exploration("again") is { "queued_count": 1, .. },
      msg=t.exploration("again").stringify(),
    )
    t.clock(t.due_at("again"))
    // The poll lead's investigation names a problem new to the mandate: it
    // found something.
    t.reply(
      merged(nothing, {
        "problem": "poll waste",
        "leads": [
          // Told, the same wording or another: dropped.
          { "question": "does the poll interval waste CPU?" },
          // The resolved problem, on new evidence: renewed.
          {
            "question": "whether the config is reread",
            "problem": "config rereads",
            "evidence": "a profile shows 40 config reads a minute again",
          },
        ],
      }),
    )
    t.once("unchanged") |> ignore
    let e = t.exploration("again")
    assert_true(
      e
      is {
        "queued_count": 1,
        "queued": [
          { "question": "whether the config is reread", "renewed": true, .. },
        ],
        "selected": { "reason": String(reason), .. },
        "found": 1,
        ..
      } &&
      reason.contains("new evidence"),
      msg=e.stringify(),
    )
  })
}

///|
async test "a measured anomaly goes before a slowed lead at once, a turn for another purpose leaves the streak, and the lead keeps its 6 hours" {
  trial(t => {
    t.explorer("b")
    t.reply(
      merged(nothing, {
        "await": "linked",
        "leads": [
          {
            "question": "whether status reads the whole history",
            "value": "high",
          },
        ],
      }),
    )
    t.once("unchanged") |> ignore
    // Three explorations find nothing: slowed.
    for
      q in [
        "whether the follow loop reads its config twice", "whether delivery retries waste typing",
        "whether review prompts exceed their budget",
      ] {
      t.clock(t.due_at("b"))
      t.reply(
        merged(nothing, {
          "await": "linked",
          "leads": [{ "question": Json::string(q), "value": "high" }],
        }),
      )
      t.once("unchanged") |> ignore
    }
    assert_true(t.plan("b") is { "quiet": 3, .. })
    let slowed = t.due_at("b")
    // Evidence wakes that move nothing: no change to the streak; the third
    // opens a stalled episode, due on the next pass, before the lead.
    let at = slowed - 4L * HOUR
    t.clock(at)
    t.woken_in_vain(3)
    assert_true(
      t.plan("b")
      is { "quiet": 3, "due_reason": String(why), "due_ms": String(due), .. } &&
      why.contains("a lead the runner measured: stalled") &&
      due == at.to_string(),
      msg=t.plan("b").stringify(),
    )
    t.reply(merged(nothing, { "await": "linked" }))
    t.once("unchanged") |> ignore
    assert_eq(t.naming("a lead the runner measured"), 1)
    // Then the lead, 6 hours after that turn.
    assert_true(
      t.plan("b") is { "quiet": 4, "due_reason": String(why), .. } &&
      why.contains("review prompts"),
      msg=t.plan("b").stringify(),
    )
    assert_eq(t.due_at("b"), at + 6L * HOUR)
  })
}

///|
async test "an existing mandate is set proactive in place and back, its origin, evidence and await kept" {
  trial(t => {
    t.explorer("place", follow=false)
    t.reply(merged(nothing, { "await": "installed:tool>1.0.0" }))
    t.once("unchanged") |> ignore
    assert_false(t.plan("place").stringify().contains("due_ms"))
    let mandate = async fn() {
      guard invoke(t.exe, t.db, ["show", "place"]) is { "mandate": m, .. } else {
        fail("no mandate")
      }
      m.stringify()
    }
    let shown = mandate()
    t.runner(["explore", "place", "--policy", "proactive"]) |> ignore
    let after = t.plan("place")
    assert_true(
      after
      is {
        "await_named": "installed:tool>1.0.0",
        "exploration": {
          "policy": "proactive",
          "selected": { "source": "runner", "reason": String(reason), .. },
          ..
        },
        ..
      } &&
      reason.contains("nothing is queued"),
      msg=after.stringify(),
    )
    assert_eq(t.due_at("place"), 1000000L + HOUR / 2L)
    assert_eq(mandate(), shown)
    // Back to evidence-only: the question is withdrawn, the wait kept.
    t.runner(["explore", "place", "--policy", "evidence"]) |> ignore
    assert_true(
      t.plan("place")
      is {
        "await_named": "installed:tool>1.0.0",
        "exploration": { "policy": "evidence", .. },
        ..
      } &&
      !t.plan("place").stringify().contains("due_ms"),
      msg=t.plan("place").stringify(),
    )
    t.quiet_until(1900000L, 1000000L + 4L * HOUR)
    assert_eq(t.messages(), 1)
    assert_eq(mandate(), shown)
  })
}

///|
async test "leads answered while an older build drives the runner are queued once after the restart" {
  trial(t => {
    let t = t.with_tool()
    let turn = t.out_under_older("held")
    let report = merged(nothing, {
      "await": "installed:tool>1.0.0",
      "leads": [
        {
          "question": "whether a cold start is as slow, since only a warm one was timed",
          "why": "only a warm start was timed",
        },
      ],
    })
    t.held_then_applied("held", turn, report)
    assert_eq(t.due_at("held"), 1000000L + 1800000L)
    assert_true(
      t.exploration("held") is { "queued_count": 1, .. },
      msg=t.exploration("held").stringify(),
    )
    t.clock(1000000L + 1800000L)
    t.reply(merged(nothing, { "await": "installed:tool>1.0.0" }))
    t.once("unchanged") |> ignore
    assert_eq(t.naming("only a warm start was timed"), 1)
    t.quiet_until(1000000L + 2100000L, 1000000L + 6L * HOUR)
    assert_eq(t.messages(), 2)
    // The installation, once.
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.told_once(1000000L + 6L * HOUR + 60000L)
    assert_eq(t.messages(), 3)
  })
}

///|
async test "after a sleep past several due questions one is asked, and the next waits its full interval from that turn" {
  trial(t => {
    t.explorer(
      "sleep",
      follow=false,
      policy="proactive",
      criteria=four_criteria,
    )
    t.reply(merged(nothing, { "await": "owner" }))
    t.once("unchanged") |> ignore
    // Asleep for 10 hours: due at half an hour, nothing ran since.
    let woke = 1000000L + 10L * HOUR
    t.clock(woke)
    t.reply(nothing)
    t.once("unchanged") |> ignore
    t.once("idle") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    assert_eq(t.due_at("sleep"), woke + HOUR / 2L)
  })
}

///|
async test "a proactive mandate's own calls are measured: a sustained slowdown is told on the next pass, ahead of the question its evidence grounds" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("fast", policy="proactive")
    let chosen = t.due_at("fast")
    assert_eq(chosen, 1000000L + HOUR / 2L)
    // A baseline, then Rex's block inspect slow, every pass at 1000000.
    for _ in 0..<5 {
      t.once("idle") |> ignore
    }
    @fs.write_text(t.db + ".rex-slow", "0.6")
    t.reply(merged(nothing, { "fact": "Rex was swapping: no tool fault" }))
    let turn = t.slowed_until_delivered("fast", 6)
    t.answer_turn("fast", turn.to_int())
    t.once("unchanged") |> ignore
    assert_eq(t.naming("a lead the runner measured"), 1)
    assert_eq(t.naming("own evidence"), 0)
  })
}

///|
async test "an observation tried before stays old after a newer one: replays of A and B in any order add nothing, nor overwrite a fresh C queued between them, under either policy and for no other mandate" {
  for policy in ["evidence", "proactive"] {
    trial(t => {
      t.explorer("rep", follow=false, policy~)
      let lead = (evidence : String) => {
        Json::object({
          "question": "whether the cold start reads the whole history",
          "problem": "cold start",
          "value": "high",
          "cost": "low",
          "evidence": Json::string(evidence),
        })
      }
      let (a, b, c) = (
        lead("a trace shows 3 s in history reads"),
        lead("a profile shows 40 MB read at start"),
        lead("a user report of a 9 s start"),
      )
      t.reply(merged(nothing, { "await": "owner", "leads": [a] }))
      t.once("unchanged") |> ignore
      t.clock(t.due_at("rep"))
      t.reply(merged(nothing, { "leads": [b] }))
      t.once("unchanged") |> ignore
      // A told, B queued on evidence new since.
      assert_true(
        t.exploration("rep") is { "told": 1, "queued_count": 1, .. },
        msg=t.exploration("rep").stringify(),
      )
      // B told; A and B again, alone and in batches either way round: none
      // is new, and a truly new C among them is queued, as C.
      t.clock(t.due_at("rep"))
      t.reply(merged(nothing, { "leads": [a, b, a, b, b, a, c, a, b] }))
      t.once("unchanged") |> ignore
      assert_true(
        t.exploration("rep") is { "told": 2, "queued_count": 1, .. },
        msg=t.exploration("rep").stringify(),
      )
      // C told, once: none of the three comes back.
      t.clock(t.due_at("rep"))
      t.reply(merged(nothing, { "leads": [c, a, b, b, a] }))
      t.once("unchanged") |> ignore
      let e = t.exploration("rep")
      assert_true(
        e is { "told": 3, .. } && !(e is { "queued_count": _, .. }),
        msg=e.stringify(),
      )
      // Another mandate's history is its own: A and B are new there, B
      // replacing A in the one question queued.
      t.explorer("other", follow=false, policy~)
      t.reply(merged(nothing, { "await": "owner", "leads": [a, b] }))
      t.once("unchanged") |> ignore
      assert_true(
        t.exploration("other") is { "queued_count": 1, .. },
        msg=t.exploration("other").stringify(),
      )
      // Told on B, it took A in while queued: A again is not new.
      t.clock(t.due_at("other"))
      t.reply(merged(nothing, { "leads": [a, b] }))
      t.once("unchanged") |> ignore
      let e = t.exploration("other")
      assert_true(
        e is { "told": 1, .. } && !(e is { "queued_count": _, .. }),
        msg=e.stringify(),
      )
    })
  }
}
