///|
let timed : Json = {
  "fact": "still settling",
  "next": "Start",
  "status": "waiting",
  "wake_seconds": 5,
}

///|
async test "a repeated next step keeps its first timed wake and backs off into review" {
  trial(t => {
    t.enroll("index")
    t.reply(timed)
    t.once("unchanged") |> ignore
    t.clock(1004999L)
    t.once("idle") |> ignore
    t.clock(1005000L)
    t.once("unchanged") |> ignore
    t.once("idle") |> ignore
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "plans": [
          {
            "phase": "review",
            "stalls": 2,
            "due_ms": "1245000",
            "due_reason": String(reason),
            ..
          },
        ],
        ..
      } &&
      reason.contains("backoff"),
      msg=state.stringify(),
    )
    t.clock(1244999L)
    t.once("idle") |> ignore
    t.clock(1245000L)
    t.reply({
      "fact": "compared samples",
      "review": "no change twice",
      "hypothesis": "cache masks change",
      "experiment": "cold read",
      "falsifier": "same cold timing",
      "status": "ready",
      "next": "measure",
    })
    t.once("reviewed") |> ignore
    t.reply({
      "fact": "cold read failed",
      "failed": "sample unavailable",
      "observation": "no response",
      "status": "blocked",
      "next": "retry cold read",
      "wake_seconds": 900,
    })
    t.once("unchanged") |> ignore
    // Its experiment moved nothing: its own timer still calls, as ordinary
    // work, never straight into a second review.
    t.clock(2144999L)
    t.once("idle") |> ignore
    t.clock(2145000L)
    t.once("unchanged") |> ignore
    assert_true(
      @fs.read_text(t.db + ".prompt").contains("\"phase\":\"unblock\""),
    )
    t.once("idle") |> ignore
  })
}

///|
async test "a failed timed wait survives a restarted watcher and spends one remaining call" {
  trial(t => {
    t.enroll("index")
    t.runner(["enable", "index", "--budget", "2", "--seconds", "120"]) |> ignore
    t.reply({
      "fact": "no sample",
      "failed": "read failed",
      "next": "read sample",
      "status": "waiting",
      "wake_seconds": 5,
    })
    defer @async.protect_from_cancel(() => t.runner(["stop"]) |> ignore)
    t.runner(["start"]) |> ignore
    t.await_outcome("unchanged")
    t.runner(["stop"]) |> ignore
    t.reply(checked)
    t.clock(1004999L)
    let job = queued_id(t.runner(["start"]))
    @async.with_timeout(5000, () => {
      while status(t.db, job) != "running" {
        @async.sleep(20)
      }
    })
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\n")
    t.clock(1005000L)
    t.await_outcome("verified")
    t.once("idle") |> ignore
    assert_eq(@fs.read_text(t.db + ".effects"), "effect\neffect\n")
  })
}

///|
/// Wait until the last attempt ends as `outcome`, answering each turn a
/// watching runner delivers meanwhile, once, as its conversation would.
async fn Trial::await_outcome(self : Trial, outcome : String) -> Unit {
  let answered : Array[Int32] = []
  @async.with_timeout(10000, () => {
    for ;; {
      let state = self.runner(["status"])
      match state {
        { "attempts": [{ "outcome": String(s), .. }, ..], .. } if s == outcome =>
          break
        {
          "attempts": [
            {
              "outcome": "delivered",
              "turn": Number(n, ..),
              "id": String(id),
              ..
            },
            ..,
          ],
          ..
        } if !answered.contains(n.to_int()) => {
          answered.push(n.to_int())
          self.answer_turn(id.to_string(), n.to_int())
        }
        _ => ()
      }
      @async.sleep(100)
    }
  })
}

///|
async test "explicit unchanged keeps the wake but an external signal alone spends no calls" {
  trial(t => {
    t.enroll("index")
    t.reply({
      "fact": "no signal",
      "unchanged": true,
      "next": "read sample",
      "status": "waiting",
      "wake_seconds": 5,
    })
    t.once("unchanged") |> ignore
    t.reply({
      "fact": "no signal",
      "next": "await delivery",
      "status": "waiting",
    })
    t.clock(1005000L)
    t.once("unchanged") |> ignore
    t.clock(100000000L)
    t.once("idle") |> ignore
  })
}
