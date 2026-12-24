///|
/// The owner's own report of mandate `id` at its current revision, its
/// fact `fact` and status `status`, written by hand under key `key`.
async fn Trial::owner_reports(
  self : Trial,
  id : String,
  key : String,
  fact : String,
  status~ : String = "waiting",
  extra~ : Array[String] = [],
) -> Unit {
  invoke(
    self.exe,
    self.db,
    [
      "report",
      id,
      "--key",
      key,
      "--revision",
      self.revision(id),
      "--fact",
      fact,
      "--next",
      "verify the rollout",
      "--status",
      status,
      ..extra,
    ],
  )
  |> ignore
}

///|
async test "an origin awaiting the owner beside a followed goal says the goal still wakes it, and only a member that lands does, once" {
  trial(t => {
    t.api(comments=[])
    let here = t.beside_goal("verify the rollout", awaited="owner")
    t.owner_reports("ship", "rollout", "rollout verification waits")
    let plan = t.plan("ship")
    assert_true(
      plan
      is {
        "awaits": String(awaits),
        "wakes_on": String(wakes),
        "await_named": "owner",
        ..
      } &&
      !awaits.contains("nothing it follows can end this wait") &&
      awaits.contains("the owner") &&
      awaits.contains("goal:7") &&
      wakes.contains("goal:7"),
      msg=plan.stringify(),
    )
    t.quiet_at(1)
    // A member entering landing is no news; one landed awaiting its cut is.
    t.app(1, "landing")
    t.goal_of(1, [("app#1", "under_way"), ("api#2", "waiting")])
    t.quiet_at(1)
    t.app(2, "closed", reason="landed as abc")
    t.goal_of(2, [("app#1", "cut"), ("api#2", "waiting")])
    // Nothing waits for it: told within the hour.
    t.quiet_at(1)
    @process.run("sqlite3", [t.db, "UPDATE gathered SET at=at-3600000"])
    |> ignore
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    // Answered, then every pass a restart: still one.
    t.answer_next(here, 1, "verify the rollout on the cut", awaited="owner")
    t.quiet_at(2)
  })
  // With no source followed, the owner alone ends it.
  trial(t => {
    t.explorer("alone", follow=false)
    t.reply(rollout("rollout verification needs the owner"))
    t.once("waiting") |> ignore
    assert_true(
      t.plan("alone")
      is { "awaits": "the owner: nothing it follows can end this wait", .. },
      msg=t.plan("alone").stringify(),
    )
  })
}

///|
/// Of `messages`, those asking about an extra step the owner took by hand.
fn friction_asks(messages : Array[String]) -> Array[String] {
  messages.filter(m => m.contains("its handoff by hand"))
}

///|
/// The store as text, to show a read wrote nothing.
async fn Trial::dump(self : Trial) -> String {
  @process.run("sqlite3", [self.db, ".dump"], stdout=Collect).stdout_text()
}

///|
/// The agent's report of a rollout that waits for the owner, its fact `fact`
/// and next step `next`.
fn rollout(fact : String, next~ : String = "verify the rollout") -> Json {
  {
    "fact": Json::string(fact),
    "next": Json::string(next),
    "status": "waiting",
    "await": "owner",
  }
}

///|
/// What the owner writes by hand, ready, right after one of the agent's
/// accepted waits.
priv enum Hand {
  /// A report with no check: an ordinary update.
  Plain
  /// A new passing check of criterion n: a milestone.
  Milestone(Int32)
  /// Two new passing checks, of criteria n and m, back to back.
  Milestones(Int32, Int32)
  /// The withdrawal of criterion n's check, which the agent's wait just
  /// before attested.
  Withdraw(Int32)
  /// The owner's own check of criterion n, then its withdrawal.
  OwnWithdrawn(Int32)
}

///|
/// Mandate `hand`, ongoing under `policy`, following nothing, in thread-a,
/// with two criteria: each of `hands` follows an accepted wait of the
/// agent's (ready instead with `ready`), and the agent's next turn waits
/// again. Then 24 simulated hours of passes, each a process of its own.
/// Answers the messages typed to the origin.
async fn Trial::handed(
  self : Trial,
  hands : Array[Hand],
  ready~ : Bool = false,
  policy~ : String = "proactive",
) -> Array[String] {
  self.explorer("hand", follow=false, policy~, criteria=[
    "The rollout is verified", "The cut is installed",
  ])
  // The agent's wait, ready with `ready`, attesting the check the owner
  // then withdraws.
  let agent = (fact : String, next : String, hand : Hand?) => {
    let base : Json = if ready {
      {
        "fact": Json::string(fact),
        "next": Json::string(next),
        "status": "ready",
      }
    } else {
      rollout(fact, next~)
    }
    match hand {
      Some(Withdraw(n)) =>
        merged(base, {
          "check": Json::number(n.to_double()),
          "validation": "test",
          "reference": "check-\{n}.log",
        })
      _ => base
    }
  }
  self.reply(
    agent("rollout verification waits", "verify the rollout", hands.get(0)),
  )
  self.once(if ready { "progress" } else { "waiting" }) |> ignore
  for i, hand in hands {
    let by_hand = (key : String, extra : Array[String]) => {
      self.owner_reports(
        "hand",
        key,
        "the cut is out: verify it",
        status="ready",
        extra~,
      )
    }
    let checked = (n : Int32) => {
      [
        "--check",
        n.to_string(),
        "--validation",
        "test",
        "--reference",
        "check-\{n}.txt",
      ]
    }
    match hand {
      Plain => by_hand("fix-\{i}", [])
      Milestone(n) => by_hand("fix-\{i}", checked(n))
      Milestones(n, m) => {
        by_hand("fix-\{i}", checked(n))
        by_hand("fix-\{i}b", checked(m))
      }
      Withdraw(n) =>
        by_hand("fix-\{i}", [
          "--withdraw",
          n.to_string(),
          "--failed",
          "check \{n} passed on a stale build",
        ])
      OwnWithdrawn(n) => {
        by_hand("own-\{i}", checked(n))
        by_hand("fix-\{i}", [
          "--withdraw",
          n.to_string(),
          "--failed",
          "my check \{n} read the wrong log",
        ])
      }
    }
    self.reply(
      agent(
        "cut \{i} is not out yet",
        "wait for cut \{i}, then verify",
        hands.get(i + 1),
      ),
    )
    self.once(if ready { "progress" } else { "waiting" }) |> ignore
  }
  let start = 1000000L + HOUR / 4L
  self.reply(agent("nothing new on the rollout", "verify the rollout", None))
  self.through(start + 2L * HOUR, start + 26L * HOUR)
  self.queued("thread-a")
}

///|
/// How many of mandate `hand`'s two criteria its checks still stand for, told
/// as so now or, once old, as to settle (docs/adr/0087), and its status.
async fn Trial::kept(self : Trial) -> (Int32, String) {
  guard invoke(self.exe, self.db, ["show", "hand"])
    is {
      "mandate": { "missing": Array(missing), "status": String(status), .. },
      ..
    } else {
    fail("no mandate")
  }
  (2 - missing.length(), status)
}

///|
async test "two checks the agent attested and the owner withdrew ask one question on the origin, naming those turns, the step, its count and the comparison, and restarts and status reads add nothing" {
  trial(t => {
    let told = t.handed([Withdraw(1), Withdraw(2)])
    let asks = friction_asks(told)
    assert_eq(asks.length(), 1, msg=told.join("\n----\n"))
    assert_true(
      asks[0].contains("corrected its handoff by hand 2 times") &&
      asks[0].contains("turns 1 and 2") &&
      asks[0].contains("`mandate report --withdraw`") &&
      asks[0].contains("before and after"),
      msg=asks[0],
    )
    // Status reads write nothing; passes, each a restart, ask nothing more.
    let before = t.dump()
    for _ in 0..<3 {
      t.runner(["status"]) |> ignore
    }
    assert_eq(t.dump(), before)
    t.through(1000000L + 27L * HOUR, 1000000L + 40L * HOUR)
    assert_eq(friction_asks(t.queued("thread-a")).length(), 1)
    assert_eq(t.queued("thread-b"), [])
    assert_false(@fs.exists(t.db + ".launches"))
  })
}

///|
async test "new checks, ordinary updates, ready progress, the owner's own withdrawals or one withdrawal ask nothing, nor two withdrawals with exploration evidence-only, and the checks and the owner's wait stay" {
  // (what the owner does, ready progress, the policy, the checks and the
  // status kept, where the case says)
  let cases : Array[(Array[Hand], Bool, String, Int32?, String?)] = [
    ([Milestone(1), Milestone(2)], false, "proactive", Some(2), Some("waiting")),
    ([Milestones(1, 2)], false, "proactive", Some(2), Some("waiting")),
    ([Plain, Plain], false, "proactive", None, None),
    ([Milestone(1), Milestone(2)], true, "proactive", Some(2), None),
    ([OwnWithdrawn(1), OwnWithdrawn(2)], false, "proactive", None, None),
    ([Withdraw(1), Milestone(2)], false, "proactive", None, None),
    ([Plain], false, "proactive", None, None),
    ([Withdraw(1), Withdraw(2)], false, "evidence", None, None),
  ]
  trials(cases, (t, case) => {
    let (hands, ready, policy, checks, status) = case
    assert_eq(friction_asks(t.handed(hands, ready~, policy~)), [])
    let kept = t.kept()
    if checks is Some(n) {
      assert_eq(kept.0, n)
    }
    if status is Some(s) {
      assert_eq(kept.1, s)
    }
  })
}

///|
/// Mandate `hand`, proactive, following nothing: its handoff is lost
/// `lost` times, each given up by the owner with `runner resolve`, then it
/// waits for the owner; 24 simulated hours of passes follow. Answers the
/// messages typed to the origin.
async fn Trial::recovered(self : Trial, lost : Int32) -> Array[String] {
  self.explorer("hand", follow=false, policy="proactive", criteria=[
    "The rollout is verified",
  ])
  for i in 0..<lost {
    @fs.write_text(self.db + ".deliver-silent", "")
    self.clock(1000000L + i.to_int64() * HOUR)
    guard self.pass() is { "turn": Number(n, ..), .. } else { fail("no turn") }
    @fs.remove(self.db + ".deliver-silent")
    self.clock(1000000L + i.to_int64() * HOUR + HOUR / 2L)
    self.runner(["resolve", n.to_int().to_string()]) |> ignore
  }
  let start = 1000000L + lost.to_int64() * HOUR
  self.clock(start)
  self.reply(rollout("rollout verification waits"))
  self.once("waiting") |> ignore
  self.through(start + HOUR / 4L, start + 24L * HOUR)
  self.queued("thread-a")
}

///|
async test "two handoffs the owner recovered by hand ask one question, naming the step, its count, the time lost and the comparison; one asks nothing" {
  trial(t => {
    let told = t.recovered(2)
    let asks = friction_asks(told)
    assert_eq(asks.length(), 1, msg=told.join("\n----\n"))
    assert_true(
      asks[0].contains("recovered its handoff by hand 2 times") &&
      asks[0].contains("turns 1 and 2") &&
      asks[0].contains("`runner resolve`") &&
      asks[0].contains("median 30 min"),
      msg=asks[0],
    )
  })
  trial(t => assert_eq(friction_asks(t.recovered(1)), []))
}
