///|
/// Mandate `id`'s exploration rule, as status says it.
async fn Trial::rule(self : Trial, id : String) -> String {
  guard self.plan(id) is { "explore_rule": String(rule), .. } else {
    fail("no rule: " + self.plan(id).stringify())
  }
  rule
}

///|
/// Takes the store back to before the step of docs/adr/0056, each mandate
/// of `levels` holding the level an earlier build kept; the next command,
/// of this build, upgrades it.
fn Trial::earlier(self : Trial, levels : Map[String, Int32]) -> Unit raise {
  for undo in before_rules {
    self.sql(undo)
  }
  for id, level in levels {
    self.sql("UPDATE enrollment SET explore=\{level} WHERE id='\{id}'")
  }
  let step = @core.migrations
    .search_by(m => m.contains("left_choices"))
    .unwrap()
  self.sql("PRAGMA user_version = \{step}")
}

///|
async test "an upgrade gives the shared default to every ongoing mandate nobody restricted, keeps the owner's choices and an unexplained restriction, and status says which rule applied" {
  trial(t => {
    for
      id in ["plain", "off", "evidence", "bare", "pruned", "paused", "stopped"] {
      t.explorer(id, follow=false, policy="proactive")
    }
    t.explorer("left", follow=false, policy="off")
    t.enroll("bounded")
    t.runner(["explore", "off", "--off"]) |> ignore
    // Two policies at once are refused: it stays off, as asserted below.
    let both = t.refused(["explore", "off", "--off", "--policy", "proactive"])
    assert_true(
      both.stringify().contains("give --off or --policy, not both"),
      msg=both.stringify(),
    )
    t.runner(["explore", "evidence", "--policy", "evidence"]) |> ignore
    t.runner(["explore", "evidence", "--research", "local"]) |> ignore
    t.runner(["explore", "bare"]) |> ignore
    t.runner(["disable", "left"]) |> ignore
    for verb in ["pause", "stop"] {
      let id = if verb == "pause" { "paused" } else { "stopped" }
      invoke(t.exe, t.db, [verb, id, "--key", verb, "--revision", "1"])
      |> ignore
    }
    // The log no longer reaches the day this one was made.
    t.sql("DELETE FROM changes WHERE id='pruned'")
    t.earlier({
      "plain": 0,
      "off": 0,
      "evidence": 1,
      "bare": 1,
      "pruned": 1,
      "paused": 0,
      "stopped": 0,
      "bounded": 0,
    })
    for
      id, says in {
        "plain": "proactive: inherited",
        "off": "off: the owner's choice",
        "evidence": "evidence: the owner's choice",
        "bare": "evidence: kept from an earlier build",
        "pruned": "evidence: kept from an earlier build",
        "paused": "nothing is asked while the mandate is paused",
        "stopped": "off: inherited",
        "bounded": "none: finite work explores nothing",
      } {
      assert_true(t.rule(id).contains(says), msg="\{id}: \{t.rule(id)}")
    }
    assert_true(t.rule("bare").contains("--policy proactive` lifts it"))
    assert_true(
      t.exploration("evidence") is { "research": { "where": "local", .. }, .. },
    )
    // Disabled under the earlier build, enabled under this one: still off.
    t.runner(["enable", "left"]) |> ignore
    assert_true(t.rule("left").contains("off: the owner's choice"))
    // Nothing enrolled that was not, and nothing typed by upgrading.
    assert_eq(t.messages(), 0)
  })
}

///|
async test "enabled again a mandate keeps its owner's policy and local research and else inherits; a finite one inherits only once steered to ongoing, and finished is asked nothing" {
  trial(t => {
    t.explorer("chosen", follow=false, policy="evidence")
    t.runner(["explore", "chosen", "--research", "local"]) |> ignore
    t.explorer("plain", follow=false, policy="proactive")
    for id in ["chosen", "plain"] {
      t.runner(["enable", id]) |> ignore
      t.runner(["disable", id]) |> ignore
      t.runner(["enable", id]) |> ignore
    }
    assert_true(t.rule("chosen").contains("evidence: the owner's choice"))
    assert_true(
      t.exploration("chosen") is { "research": { "where": "local", .. }, .. },
    )
    assert_true(t.rule("plain").contains("proactive: inherited"))
    t.runner(["disable", "chosen"]) |> ignore
    t.runner(["disable", "plain"]) |> ignore
    // A bounded task keeps to its own work, and ends with it.
    t.enroll("bounded")
    t.reply(
      merged(needed(3), {
        "status": "ready",
        "check": 1,
        "validation": "test",
        "reference": "trial.log",
        "finish": true,
      }),
    )
    t.once("verified") |> ignore
    t.through(1000000L + HOUR, 1000000L + 12L * HOUR)
    assert_eq(t.queued("thread-main").length(), 1)
    assert_true(
      invoke(t.exe, t.db, ["show", "bounded"])
      is { "mandate": { "status": "completed", .. }, .. },
    )
    // Another, steered to ongoing by its owner, takes the default.
    t.enroll("grown")
    invoke(t.exe, t.db, [
      "steer", "grown", "--key", "steer", "--revision", "1", "--words", "Keep reviewing",
      "--outcome", "Validated", "--scope", "Samples", "--criterion", "Verify", "--next",
      "Start", "--mode", "ongoing",
    ])
    |> ignore
    assert_true(t.rule("grown").contains("proactive: inherited"))
  })
}

///|
/// A need a mandate's report shows: the owner asked `times` times whether
/// the work is still followed.
fn need(times : Int32) -> Json {
  {
    "question": "How do people see that handed-off work is still followed?",
    "kind": "product",
    "why": "the owner stops to ask instead of trusting the wait",
    "decides": "what a waiting mandate shows its owner",
    "evidence": Json::string("asked for progress \{times} times this week"),
    "times": Json::number(times.to_double()),
    "criterion": 1,
    "value": "ordinary",
    "cost": "medium",
  }
}

///|
/// A wait whose report names the need.
fn needed(times : Int32) -> Json {
  merged(nothing, { "leads": [need(times)] })
}

///|
/// Three technical leads of high benefit, each ranked ahead of the need.
let internals : Array[Json] = [
  {
    "question": "whether the pass rereads its config",
    "value": "high",
    "cost": "low",
  },
  {
    "question": "whether delivery retries waste typing",
    "value": "high",
    "cost": "low",
  },
  {
    "question": "whether an index covers the outcome scan",
    "value": "high",
    "cost": "low",
  },
]

///|
/// Mandate `id`, enrolled with no policy given, whose first report leaves
/// `leads`, after two more turns: the first two of `internals`, the second
/// answered `last`.
async fn Trial::inward(
  self : Trial,
  id : String,
  leads : Array[Json],
  last~ : Json = nothing,
) -> Unit {
  self.explorer(id, follow=false, policy="proactive", criteria=[
    "People trust the handoff",
  ])
  self.reply(merged(nothing, { "leads": Json::array([..internals, ..leads]) }))
  self.once("unchanged") |> ignore
  for i in 0..<2 {
    self.reply(if i == 1 { last } else { nothing })
    self.clock(self.due_at(id))
    self.once("unchanged") |> ignore
    let told = self.queued("thread-a")
    let question = internals[i]
    assert_true(
      question is { "question": String(q), .. } &&
      told[told.length() - 1].contains(q),
      msg=told[told.length() - 1],
    )
  }
}

///|
/// The question mandate `id`'s selection holds, and why it won.
async fn Trial::winner(self : Trial, id : String) -> (String, String) {
  guard self.exploration(id)
    is { "selected": { "question": String(q), "reason": String(why), .. }, .. } else {
    fail(self.exploration(id).stringify())
  }
  (q, why)
}

///|
async test "after two technical explorations a need that recurred goes before a third technical lead, whose turn follows; another project's explorations count for none" {
  trial(t => {
    t.inward("app", [need(2)])
    let (question, why) = t.winner("app")
    assert_true(
      question.contains("still followed") &&
      why.contains("after 2 technical explorations in a row"),
      msg="\{question}: \{why}",
    )
    // Ordinary, it waits as long as any ordinary question.
    let due = t.due_at("app")
    t.clock(due - 1L)
    t.once("idle") |> ignore
    t.clock(due)
    t.reply(nothing)
    t.once("unchanged") |> ignore
    let told = t.queued("thread-a")
    assert_true(
      told[told.length() - 1].contains("still followed") &&
      told[told.length() - 1].contains("See how others solved it"),
      msg=told[told.length() - 1],
    )
    // The turn's details say why it was chosen.
    assert_true(t.last_prompt().contains("after 2 technical explorations"))
    // The streak ended: the third technical lead is next.
    assert_true(t.winner("app").0.contains("outcome scan"))
    // An unrelated project beside it starts its own count.
    t.explorer("other", follow=false, policy="proactive")
    t.reply(merged(nothing, { "leads": [internals[0], need(2)] }))
    t.runner(["disable", "app"]) |> ignore
    t.once("unchanged") |> ignore
    assert_true(t.winner("other").0.contains("rereads its config"))
  })
}

///|
async test "a severe failure and a measured slowdown go before the need, and with no need that recurred technical work goes on" {
  // A high lead on a problem whose last attempt failed.
  trial(t => {
    let broken : Json = {
      "question": "why a restart loses the queue",
      "value": "high",
      "cost": "low",
      "problem": "lost queue",
    }
    t.inward(
      "app",
      [need(2)],
      last=merged(nothing, {
        "problem": "lost queue",
        "failed": "a restart still loses 2 of 5 entries",
        "leads": [broken],
      }),
    )
    let (question, why) = t.winner("app")
    assert_true(
      question.contains("loses the queue") &&
      why.contains("a severe failure, ahead of a product question"),
      msg="\{question}: \{why}",
    )
  })
  // Measured: Rex slows while the need is queued and not yet due.
  trial(t => {
    t.inward("app", [need(2)])
    assert_true(t.winner("app").0.contains("still followed"))
    t.sql(
      "INSERT INTO signals(id,kind,key,samples,base,opened,episodes,observed) VALUES('app','latency','rex block inspect ~2^3B','[900,900,900,900,900]',100,1,1,'{\"kind\":\"latency\",\"key\":\"rex block inspect ~2^3B\",\"in_a_row\":5,\"median_ms\":900,\"baseline_ms\":100}')",
    )
    t.once("unchanged") |> ignore
    let told = t.queued("thread-a")
    assert_true(
      told[told.length() - 1].contains("a lead the runner measured"),
      msg=told[told.length() - 1],
    )
  })
  // Once is no need: dropped, and the third technical lead goes on.
  trial(t => {
    t.inward("app", [need(1), merged(need(2), { "criterion": 2 })])
    assert_true(t.winner("app").0.contains("outcome scan"))
  })
}

///|
async test "a status read, a routine update or a queue left empty with no need asks nothing" {
  trial(t => {
    t.explorer("quiet", follow=false, policy="proactive", criteria=[
      "People trust the handoff",
    ])
    let kept : Json = {
      "fact": "the handoff was trusted",
      "next": "wait for the owner",
      "status": "waiting",
      "await": "owner",
      "check": 1,
      "validation": "observation",
      "reference": "handoff.log",
      "leads": [need(1)],
    }
    t.reply(kept)
    t.once("waiting") |> ignore
    t.runner(["status"]) |> ignore
    t.owner_reports("quiet", "routine", "still on it")
    t.through(1000000L + HOUR, 1000000L + 24L * HOUR)
    assert_eq(t.messages(), 1)
  })
}

///|
async test "a need's research, local or public, holds its rejection over a replay, reopens once on new evidence, and only a supported local experiment proposes one follow-up, itself no success" {
  trials(["local", "public"], (t, research) => {
    t.explorer("app", follow=false, policy="proactive", criteria=[
      "People trust the handoff",
    ])
    t.runner(["explore", "app", "--research", research]) |> ignore
    t.in_project()
    let wait = merged(nothing, { "await": "owner" })
    t.reply(merged(wait, { "leads": [need(2)] }))
    t.once("unchanged") |> ignore
    let queries = ["alert grouping burst"]
    let looked = async fn() -> Map[String, Json] {
      if research == "public" {
        {
          "access": "public",
          "queries": Json::array(queries.map(q => Json::string(q))),
          "sources": t.researched(queries),
        }
      } else {
        {
          "access": "local",
          "unknowns": "how other products show it: no public source was read",
        }
      }
    }
    // Rejected, with what would reopen it; the need said again on the
    // same evidence asks nothing.
    t.clock(t.due_at("app"))
    t.reply(
      merged(wait, {
        "leads": [need(2)],
        "research": merged(Json::object(looked()), {
          "decision": "rejected",
          "reason": "a heartbeat message interrupts more than it reassures",
          "reopen_when": "the owner asks again with status in place",
        }),
      }),
    )
    t.once("unchanged") |> ignore
    assert_eq(t.naming("still followed"), 1)
    assert_false(t.exploration("app") is { "queued_count": _, .. })
    // Asked again since: reopened once, and worth a local test.
    t.clock(t.due_at("app"))
    t.reply(merged(wait, { "leads": [need(4)] }))
    t.once("unchanged") |> ignore
    assert_true(t.winner("app").0.contains("still followed"))
    t.clock(t.due_at("app"))
    let file = opening(title="Show in status when a wait was last checked")
    t.reply(
      merged(file, {
        "wake_seconds": Json::null(),
        "await": "owner",
        "unchanged": true,
        "leads": [need(4)],
        "research": merged(Json::object(looked()), {
          "decision": "experiment",
          "reason": "a line read on demand interrupts no one",
          "experiment": {
            "hypothesis": "a last-checked line in status answers the question without a message",
            "counterexample": "a mandate that waits for the owner",
            "guard": "no message is added",
            "change": "one line of status, behind a flag",
          },
        }),
      }),
    )
    t.once("unchanged") |> ignore
    assert_eq(t.naming("still followed"), 2)
    // Untested, it proposes nothing.
    assert_eq(t.export_tasks(["runner", "status"]), "")
    t.clock(t.due_at("app"))
    t.reply(
      merged(file, {
        "fact": "the line answered every ask of the replayed week",
        "next": "verify the installed build",
        "wake_seconds": Json::null(),
        "await": "owner",
        "leads": [need(4)],
        "research": {
          "decision": "accepted",
          "reason": "the line answered it",
          "access": "local",
          "result": {
            "outcome": "supported",
            "before": "4 asks",
            "after": "0 asks",
            "observed": "the replayed week, the owner's wait included",
          },
        },
      }),
    )
    t.once("waiting") |> ignore
    assert_eq(plan_names(t.export_tasks(["runner", "status"])).length(), 1)
    // The plan verifies nothing: the criterion has no evidence yet.
    assert_true(
      invoke(t.exe, t.db, ["show", "app"])
      is { "mandate": { "evidence": [], "rounds": 0, .. }, .. },
    )
    t.reply(merged(wait, { "leads": [need(4)] }))
    t.through(1000000L + 6L * HOUR, 1000000L + 30L * HOUR)
    assert_eq(plan_names(t.export_tasks(["runner", "status"])).length(), 1)
    assert_eq(t.naming("still followed"), 2)
    // Nothing private left, and nothing at all under local.
    assert_eq(
      t.captured("searches"),
      if research == "public" {
        [..queries, ..queries]
      } else {
        []
      },
    )
  })
}
