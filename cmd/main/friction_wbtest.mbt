///|
/// The owner's own report of mandate `id` at its current revision, its
/// fact `fact` and status `status`, written by hand under key `key`.
async fn Trial::owner_reports(
  self : Trial,
  id : String,
  key : String,
  fact : String,
  status~ : String = "waiting",
) -> Unit {
  invoke(self.exe, self.db, [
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
  ])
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
    t.once("delivered") |> ignore
    assert_eq(t.messages(), 2)
    // Answered, then every pass a restart: still one.
    t.answer_next(here, 1, "verify the rollout on the cut", awaited="owner")
    t.quiet_at(2)
  })
  // With no source followed, the owner alone ends it.
  trial(t => {
    t.explorer("alone", follow=false)
    t.reply({
      "fact": "rollout verification needs the owner",
      "next": "verify the rollout",
      "status": "waiting",
      "await": "owner",
    })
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
/// Mandate `hand`, ongoing under `policy`, following nothing, in thread-a:
/// its first turn waits for the owner, who corrects it by hand, handing the
/// work back, and the agent's next turn waits again; with `again`, twice.
/// Then 24 simulated hours of passes, each a process of its own. Answers
/// the messages typed to the origin.
async fn Trial::corrected(
  self : Trial,
  again : Bool,
  policy~ : String = "proactive",
) -> Array[String] {
  self.explorer("hand", follow=false, policy~, criteria=[
    "The rollout is verified",
  ])
  self.reply(rollout("rollout verification waits"))
  self.once("waiting") |> ignore
  // The owner sees the cut is out and hands the work back: corrected.
  let fixes = if again { 2 } else { 1 }
  for i in 0..<fixes {
    self.owner_reports(
      "hand",
      "fix-\{i}",
      "the cut is out: verify it",
      status="ready",
    )
    self.reply(
      rollout("cut \{i} is not out yet", next="wait for cut \{i}, then verify"),
    )
    self.once("waiting") |> ignore
  }
  let start = 1000000L + HOUR / 4L
  self.reply(rollout("nothing new on the rollout"))
  self.through(start + 2L * HOUR, start + 26L * HOUR)
  self.queued("thread-a")
}

///|
async test "the owner correcting accepted reports twice asks one question on the origin, naming the step, its count and the comparison, and restarts and status reads add nothing" {
  trial(t => {
    let told = t.corrected(true)
    let asks = friction_asks(told)
    assert_eq(asks.length(), 1, msg=told.join("\n----\n"))
    assert_true(
      asks[0].contains("corrected its handoff by hand 2 times") &&
      asks[0].contains("`mandate report`") &&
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
async test "one correction, or two with exploration evidence-only, ask nothing" {
  trial(t => assert_eq(friction_asks(t.corrected(false)), []))
  trial(t => assert_eq(friction_asks(t.corrected(true, policy="evidence")), []))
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
