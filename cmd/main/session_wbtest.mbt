///|
/// The engine's sessions as the stand-in saw them, a line a call: `start`,
/// `resume` or `review`, and the session's id.
async fn Trial::sessions(self : Trial) -> String {
  @fs.read_text(self.db + ".sessions")
}

///|
/// A reply on `engine` carrying report `json`.
async fn Trial::answer(self : Trial, engine : String, json : Json) -> Unit {
  if engine == "claude-code" {
    @fs.write_text(self.db + ".claude", "")
    self.claude_reply(json)
  } else {
    self.reply(json)
  }
}

///|
/// The id of `index`'s live main session.
async fn Trial::live(self : Trial) -> String {
  let state = self.runner(["status"])
  guard state
    is { "sessions": [{ "live": true, "session": String(id), .. }, ..], .. } else {
    fail("no live session: " + state.stringify())
  }
  id.to_string()
}

///|
async test "a new signal wakes the same main session once with a delta, on either engine" {
  for engine in ["codex", "claude-code"] {
    trial(t => {
      t.linked_waiter()
      t.comment(1, "first build queued")
      t.answer(engine, {
        "fact": "build queued",
        "next": "await the build",
        "status": "waiting",
      })
      t.once("waiting") |> ignore
      let first = @fs.read_text(t.db + ".prompt")
      assert_true(first.contains("Perform one bounded read-only step"))
      assert_true(first.contains("main session of mandate index"))
      let id = t.live()
      // Nothing new for two days: no call, no process.
      t.clock(1000000L + 2L * 86400000L)
      t.once("idle") |> ignore
      assert_eq(t.calls(), 1)
      t.comment(2, "build R17 published")
      t.answer(engine, {
        "fact": "build published",
        "next": "verify the release",
        "status": "waiting",
      })
      t.once("waiting") |> ignore
      let delta = @fs.read_text(t.db + ".prompt")
      assert_true(delta.contains("R17 published"), msg=delta)
      assert_true(delta.contains("in its main session"), msg=delta)
      assert_false(delta.contains("Perform one bounded read-only step"))
      assert_false(delta.contains("\"history\""), msg=delta)
      assert_true(delta.length() < first.length())
      assert_eq(t.sessions(), "start \{id}\nresume \{id}\n")
      t.once("idle") |> ignore
      assert_eq(t.calls(), 2)
      let state = t.runner(["status"])
      assert_true(
        state
        is {
          "attempts": [
            {
              "session": Number(s, ..),
              "wake": String(why),
              "prompt_bytes": Number(_, ..),
              ..
            },
            ..,
          ],
          ..
        } &&
        why.contains("new linked evidence") &&
        s == 1.0,
        msg=state.stringify(),
      )
    })
  }
}

///|
async test "the main session keeps context beyond six requests and three attempts" {
  trial(t => {
    t.enroll("index")
    for i in 0..<9 {
      t.clock(1000000L + i.to_int64() * 1000L)
      t.reply({
        "fact": "marker-\{i} measured",
        "next": "step \{i + 1}",
        "status": "ready",
      })
      t.once("progress") |> ignore
    }
    let id = t.live()
    let kept = @fs.read_text(t.db + ".session." + id)
    // The engine's own conversation holds the first turn's evidence; the
    // ninth prompt is a delta that repeats none of it.
    assert_true(kept.contains("Start"), msg=kept)
    assert_eq(kept.split("-- end of turn --").count() - 1, 9)
    let last = @fs.read_text(t.db + ".prompt")
    assert_false(last.contains("marker-0"), msg=last)
    assert_true(last.contains("marker-7"), msg=last)
    assert_eq(
      t.sessions().split("\n").filter(l => l.has_prefix("start")).count(),
      1,
    )
  })
}

///|
async test "an independent review returns to its own main session once, never another" {
  trial(t => {
    t.enroll("index")
    t.reply({
      "fact": "same result",
      "next": "retry",
      "status": "ready",
      "unchanged": true,
    })
    t.once("unchanged") |> ignore
    let main = t.live()
    t.clock(1120000L)
    t.once("unchanged") |> ignore
    t.enroll("other")
    t.reply({ "fact": "other step", "next": "other next", "status": "waiting" })
    assert_true(t.once("waiting") is { "id": "other", .. })
    t.clock(1360000L)
    t.reply({
      "fact": "compared samples",
      "review": "same result twice",
      "hypothesis": "cache masks change",
      "experiment": "cold read",
      "falsifier": "same cold timing",
      "status": "ready",
      "next": "measure",
    })
    assert_true(t.once("reviewed") is { "id": "index", .. })
    let asked = @fs.read_text(t.db + ".prompt")
    assert_true(asked.contains("independent reviewer"), msg=asked)
    assert_false(asked.contains("main session of"), msg=asked)
    assert_false(asked.contains("\"history\""), msg=asked)
    t.reply({
      "fact": "cold read differs",
      "observation": "cold read 2x slower",
      "status": "ready",
      "next": "explain the gap",
    })
    assert_true(t.once("progress") is { "id": "index", .. })
    let back = @fs.read_text(t.db + ".prompt")
    assert_true(back.contains("independent_review"), msg=back)
    assert_true(back.contains("cache masks change"), msg=back)
    t.reply({ "fact": "gap explained", "next": "verify", "status": "ready" })
    t.once("progress") |> ignore
    assert_false(@fs.read_text(t.db + ".prompt").contains("independent_review"))
    let lines = t.sessions().split("\n").map(l => l.to_owned()).to_array()
    assert_eq(lines.filter(l => l == "review ").length(), 1)
    assert_eq(lines.filter(l => l == "resume \{main}").length(), 3)
    // The other mandate's conversation never heard any of it.
    let other = lines.filter(l => l.has_prefix("start ") && l != "start \{main}")
    assert_eq(other.length(), 1)
    let theirs = @fs.read_text(t.db + ".session." + other[0][6:].to_owned())
    assert_false(theirs.contains("cache masks change"))
    assert_false(theirs.contains("mandate index"))
  })
}

///|
async test "a steer, a reset and a missing session each start a new one from the store" {
  trial(t => {
    t.enroll("index")
    t.runner(["enable", "index", "--budget", "6", "--seconds", "120"]) |> ignore
    t.reply({ "fact": "first", "next": "second", "status": "ready" })
    t.once("progress") |> ignore
    let first = t.live()
    // The engine lost it: no turn ran, nothing is charged, and the next
    // pass starts again from the checkpoint.
    @fs.remove(t.db + ".session." + first)
    t.reply({ "fact": "again", "next": "third", "status": "ready" })
    t.once("missing") |> ignore
    assert_eq(t.calls(), 1)
    assert_true(
      t.runner(["status"]) is { "plans": [{ "remaining": 5, .. }], .. },
    )
    t.once("progress") |> ignore
    let second = t.live()
    assert_true(second != first)
    assert_true(@fs.read_text(t.db + ".prompt").contains("\"history\""))
    t.runner(["reset", "index"]) |> ignore
    t.reply({ "fact": "after reset", "next": "fourth", "status": "ready" })
    t.once("progress") |> ignore
    let third = t.live()
    assert_true(third != second)
    guard invoke(t.exe, t.db, ["show", "index"])
      is { "mandate": { "revision": Number(r, ..), .. }, .. } else {
      fail("no mandate")
    }
    invoke(t.exe, t.db, [
      "steer",
      "index",
      "--revision",
      r.to_int().to_string(),
      "--key",
      "steer",
      "--words",
      "local",
      "--outcome",
      "sample validated",
      "--scope",
      "local sample",
      "--criterion",
      "sample passes",
      "--next",
      "test sample",
    ])
    |> ignore
    t.reply({ "fact": "on the new way", "next": "test", "status": "ready" })
    t.once("progress") |> ignore
    let fourth = t.live()
    assert_true(fourth != third)
    assert_true(@fs.read_text(t.db + ".prompt").contains("local sample"))
    let state = t.runner(["status"])
    let why = state.stringify()
    assert_true(
      why.contains("its engine no longer holds it") &&
      why.contains("the owner reset it") &&
      why.contains("the owner steered the mandate"),
      msg=why,
    )
  })
}

///|
async test "a lost reply holds its turn and the next starts a new session" {
  trial(t => {
    t.enroll("index")
    t.reply({ "fact": "first", "next": "second", "status": "ready" })
    t.once("progress") |> ignore
    let first = t.live()
    t.reply({ "fact": "lost", "next": "third", "status": "ready" })
    @fs.write_text(t.db + ".exit", "1")
    t.once("uncertain") |> ignore
    @fs.remove(t.db + ".exit")
    t.once("idle") |> ignore
    t.runner(["resolve", "2"]) |> ignore
    t.once("progress") |> ignore
    let second = t.live()
    assert_true(second != first)
    assert_eq(t.calls(), 3)
    assert_true(t.runner(["status"]).stringify().contains("a reply was lost"))
  })
}

///|
async test "a session past half its context window rolls over to a new one" {
  trial(t => {
    t.enroll("index")
    @fs.write_text(t.db + ".claude", "")
    let event : Json = {
      "type": "result",
      "subtype": "success",
      "is_error": false,
      "result": Json::string(
        Json::object({ "fact": "big read", "next": "more", "status": "ready" }).stringify(),
      ),
      "usage": {
        "input_tokens": 2,
        "output_tokens": 5,
        "cache_read_input_tokens": 400,
        "cache_creation_input_tokens": 200,
        "iterations": [
          {
            "input_tokens": 2,
            "cache_read_input_tokens": 400,
            "cache_creation_input_tokens": 200,
          },
        ],
      },
      "modelUsage": { "opus": { "contextWindow": 1000 } },
    }
    @fs.write_text(t.db + ".reply", event.stringify() + "\n")
    @fs.write_text(t.db + ".exit", "0")
    t.once("progress") |> ignore
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "sessions": [{ "live": false, "context_tokens": 602, .. }],
        "attempts": [{ "usage": { "cached_input_tokens": 400, .. }, .. }, ..],
        ..
      } &&
      state.stringify().contains("half its window"),
      msg=state.stringify(),
    )
    t.claude_reply({ "fact": "fresh", "next": "on", "status": "ready" })
    t.once("progress") |> ignore
    assert_eq(
      t.sessions().split("\n").filter(l => l.has_prefix("start")).count(),
      2,
    )
    assert_true(@fs.read_text(t.db + ".prompt").contains("big read"))
  })
}

///|
async test "evidence that arrives during a turn wakes the next one once, in the same session" {
  trial(t => {
    t.linked_waiter()
    t.comment(1, "first build queued")
    t.reply({
      "fact": "build queued",
      "next": "await the build",
      "status": "waiting",
    })
    @fs.write_text(t.db + ".hold", "")
    let job = queued_id(t.runner(["once"]))
    @async.with_timeout(10000, () => {
      while !@fs.exists(t.db + ".effects") {
        @async.sleep(10)
      }
    })
    // Two changes while the call is in flight: one wake after it.
    t.comment(2, "build R17 published")
    t.briefing(["tick"]) |> ignore
    t.comment(3, "build R18 published")
    t.briefing(["tick"]) |> ignore
    @fs.remove(t.db + ".hold")
    @async.with_timeout(10000, () => {
      while status(t.db, job) != "done" {
        @async.sleep(20)
      }
    })
    t.reply({ "fact": "R18 out", "next": "verify R18", "status": "waiting" })
    t.once("waiting") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("R18 published"))
    t.once("idle") |> ignore
    assert_eq(t.calls(), 2)
    let id = t.live()
    assert_eq(t.sessions(), "start \{id}\nresume \{id}\n")
  })
}

///|
async test "a revoked grant reaches the resumed session as none and its request stays local" {
  trial(t => {
    t.enroll("index")
    t.runner(["grant", "index", "--checkout", "fixes", "--revision", "1"])
    |> ignore
    t.reply({
      "fact": "looked",
      "next": "file the repair",
      "status": "waiting",
      "wake_seconds": 60,
    })
    t.once("waiting") |> ignore
    assert_true(
      @fs.read_text(t.db + ".prompt").contains("The owner granted this mandate"),
    )
    t.runner(["revoke", "index"]) |> ignore
    t.clock(1060000L)
    t.reply(opening())
    t.once("waiting") |> ignore
    let delta = @fs.read_text(t.db + ".prompt")
    assert_true(delta.contains("no grant now"), msg=delta)
    assert_false(delta.contains("The owner granted this mandate"), msg=delta)
    assert_eq(t.effects(), "")
    let id = t.live()
    assert_eq(t.sessions(), "start \{id}\nresume \{id}\n")
  })
}
