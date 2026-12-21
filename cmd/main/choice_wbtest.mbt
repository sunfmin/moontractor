///|
/// What a tested handoff left open: how to show that a handed-off mandate
/// can be resumed, on criterion 1, with `extra`'s fields set.
fn resumable(extra : Map[String, Json]) -> Json {
  let c : Map[String, Json] = {
    "decide": "how a handoff shows that the work can be resumed",
    "options": [
      "a resume command in the handoff message", "a resumable state in status",
    ],
    "criterion": 1,
    "evidence": "handoff test 3 passed; its message names no way to resume",
  }
  for k, v in extra {
    c[k] = v
  }
  Json::object(c)
}

///|
/// A report of a handoff mandate whose one criterion is verified, with no
/// problem, no timing and no lead, naming `choice` unless it is null.
fn handed_off(choice : Json) -> Json {
  let r : Map[String, Json] = {
    "fact": "handoff test 3 passed: a new session picked up the brief",
    "next": "wait for the owner's next request",
    "status": "waiting",
    "check": 1,
    "validation": "test",
    "reference": "tests/handoff.sh",
    "await": "owner",
  }
  if !(choice is Null) {
    r["choice"] = choice
  }
  Json::object(r)
}

///|
/// Handoff mandate `id`, ongoing and proactive with research `research`,
/// made in thread-a's conversation; its first turn reports `first`, every
/// later one `then`, through 24 simulated hours of passes 15 minutes apart,
/// each a process of its own. Answers the messages typed to the origin.
async fn Trial::handoff(
  self : Trial,
  first : Json,
  then : Json,
  research~ : String = "public",
) -> Array[String] {
  self.explorer("handoff", follow=false, policy="proactive", criteria=[
    "A new session resumes the work",
  ])
  self.runner(["explore", "handoff", "--research", research]) |> ignore
  self.reply(first)
  self.once("waiting") |> ignore
  self.reply(then)
  self.through(1000000L + HOUR / 4L, 1000000L + 24L * HOUR)
  self.queued("thread-a")
}

///|
/// Of `messages`, those asking how other products handle a choice left open.
fn choice_asks(messages : Array[String]) -> Array[String] {
  messages.filter(m => m.contains("left a choice open"))
}

///|
async test "a choice the work left open on a criterion asks one comparison on the original conversation, naming the decision it could change, and the same evidence after restarts asks none again" {
  for research in ["public", "local"] {
    trial(t => {
      let told = t.handoff(
        handed_off(resumable({})),
        handed_off(resumable({})),
        research~,
      )
      let asks = choice_asks(told)
      assert_eq(asks.length(), 1, msg=told.join("\n----\n"))
      let m = asks[0]
      assert_true(
        m.contains("criterion 1, “A new session resumes the work”") &&
        m.contains(
          "“a resume command in the handoff message” or “a resumable state in status”",
        ) &&
        m.contains("handoff test 3 passed") &&
        m.contains("How do comparable products handle this choice") &&
        m.contains("A result could change how a handoff shows"),
        msg=m,
      )
      // Public research uses the origin's own tools; local uses none.
      if research == "public" {
        assert_true(m.contains("your own search and reading tools"), msg=m)
      } else {
        assert_true(
          m.contains("Research stays local") &&
          !m.contains("search and reading tools"),
          msg=m,
        )
      }
      // Only the origin's conversation was told; the runner started nothing.
      assert_eq(t.queued("thread-b"), [])
      assert_false(@fs.exists(t.db + ".launches"))
      assert_eq(t.captured("searches"), [])
    })
  }
}

///|
async test "a wish, a choice outside the criteria, one already made and one with no evidence ask nothing" {
  for
    choice in [
      // A wish: one option, or none.
      resumable({ "options": ["make resuming nicer"] }),
      resumable({ "options": [] }),
      resumable({ "options": ["the same", "the same"] }),
      // Not about this mandate's outcome.
      resumable({ "criterion": 2 }),
      resumable({ "criterion": 0 }),
      {
        "decide": "how to show resumability",
        "options": ["a", "b"],
        "evidence": "x",
      },
      // Settled.
      resumable({ "chosen": "a resume command in the handoff message" }),
      // No work exposed it.
      resumable({ "evidence": "" }),
    ] {
    trial(t => {
      let told = t.handoff(handed_off(choice), handed_off(choice))
      assert_eq(choice_asks(told), [], msg=choice.stringify())
    })
  }
  // Settled by a later turn on new evidence: asked once, never again.
  trial(t => {
    let chosen = resumable({
      "chosen": "a resumable state in status",
      "evidence": "handoff test 4 passed with resuming shown in status",
    })
    let told = t.handoff(handed_off(resumable({})), handed_off(chosen))
    assert_eq(choice_asks(told).length(), 1, msg=told.join("\n----\n"))
  })
}

///|
async test "a queued lead goes before the choice's comparison, which still comes once" {
  trial(t => {
    let lead : Json = {
      "question": "does a resumed session reread the whole history?",
      "why": "a long history slows the pickup",
      "value": "high",
      "cost": "low",
    }
    let first = merged(handed_off(resumable({})), { "leads": [lead] })
    let told = t.handoff(first, handed_off(resumable({})))
    let lead_at = told.search_by(m => m.contains("reread the whole history"))
    let choice_at = told.search_by(m => m.contains("left a choice open"))
    assert_true(
      lead_at is Some(l) && choice_at is Some(c) && l < c,
      msg=told.join("\n----\n"),
    )
    assert_eq(choice_asks(told).length(), 1)
  })
}

///|
/// A public source on how products show that work can be resumed, as the
/// origin's own tools would return it: generic terms only.
let resume_source : Json = {
  "url": "https://example.org/sync/resume-banner",
  "published": "2025-02",
  "claim": "Interrupted transfers show a resume action beside the item, because users looked for it there rather than in a status page.",
  "bearing": "supports",
  "basis": "documented",
}

///|
async test "the choice's comparison cites a source, its motivation, trade-off and transfer with a falsifiable experiment; a rejection holds across restarts and new evidence reopens it once" {
  trial(t => {
    t.explorer("handoff", policy="proactive", criteria=[
      "A new session resumes the work",
    ])
    t.reply(handed_off(resumable({})))
    t.once("waiting") |> ignore
    // Chosen by the one selection, research public, deciding the choice.
    let due = t.due_at("handoff")
    assert_eq(due, 1000000L + HOUR / 2L)
    assert_true(
      t.exploration("handoff")
      is {
        "selected": {
          "source": "runner",
          "research": { "decides": String(decides), .. },
          ..
        },
        "research": { "where": "public", .. },
        ..
      } &&
      decides.contains("how a handoff shows that the work can be resumed"),
      msg=t.exploration("handoff").stringify(),
    )
    t.clock(due)
    let queries = ["resume interrupted transfer indicator"]
    t.reply(
      merged(handed_off(resumable({})), {
        "unchanged": true,
        "research": {
          "decision": "rejected",
          "reason": "a resume action beside the item suits a list of transfers; a handoff message has no item to put it beside",
          "access": "public",
          "queries": Json::array(queries.map(q => Json::string(q))),
          "sources": [resume_source],
          "faced": "users could not find how to resume interrupted work",
          "chose_because": "users looked beside the item, not in a status page",
          "costs": "one more action per item; clutter in long lists",
          "transfers": "naming the resume step where the person already looks; the per-item button does not",
          "unknowns": "whether a person reads the handoff message or the status first",
          "experiment": {
            "hypothesis": "a resume command in the handoff message cuts the steps to resume from 3 to 1",
            "counterexample": "a person who resumes from status never reads the message",
            "guard": "status still shows the mandate's state",
            "change": "one line naming the resume command in the handoff message",
          },
          "reopen_when": "a person is seen to miss the resume step",
        },
      }),
    )
    t.once("unchanged") |> ignore
    assert_true(
      t.conclusions("handoff")
      is [
        {
          "decision": "rejected",
          "sources": [{ "bearing": "supports", "published": "2025-02", .. }],
          "reopen_when": String(_),
          ..
        },
      ],
      msg=Json::array(t.conclusions("handoff")).stringify(),
    )
    // The same evidence, every pass a restart: never asked again.
    t.reply(handed_off(resumable({})))
    t.through(due + HOUR / 4L, due + 12L * HOUR)
    assert_eq(choice_asks(t.queued("thread-a")).length(), 1)
    // Material new evidence reopens it once.
    let seen = resumable({
      "evidence": "in handoff test 4 a person looked for the resume step for 40 s",
    })
    t.reply(handed_off(seen))
    t.clock(due + 12L * HOUR + 60000L)
    t.issue(1, comments=[("owner", "someone could not find how to resume")])
    t.briefing(["tick"]) |> ignore
    t.through(due + 12L * HOUR + HOUR / 4L, due + 36L * HOUR)
    assert_eq(
      choice_asks(t.queued("thread-a")).length(),
      2,
      msg=t.queued("thread-a").join("\n----\n"),
    )
  })
}
