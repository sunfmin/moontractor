///|
/// Ongoing mandate `id`, made in block:a's conversation with `criteria`,
/// enrolled under `policy`, and with `follow` following the stand-in
/// tracker's one issue from a read baseline.
async fn Trial::explorer(
  self : Trial,
  id : String,
  words~ : String = "Validate the release across clients",
  next~ : String = "Start",
  follow~ : Bool = true,
  policy~ : String = "evidence",
  criteria~ : Array[String] = ["Cross-client check", "Performance"],
) -> Unit {
  self.issue(0)
  self.conversation("block:a", "thread-a")
  let args = [
    "mandate", "create", id, "--key", "open", "--words", words, "--outcome", words,
    "--scope", "Samples",
  ]
  for c in criteria {
    args.push("--criterion")
    args.push(c)
  }
  self.from(
    self.in_rex("block:a", "thread-a"),
    [..args, "--next", next, "--mode", "ongoing"],
  )
  |> ignore
  self.runner(["enable", id]) |> ignore
  // Enrolled proactive; these trials of what ADR 0020 decided run
  // evidence-only unless they ask (docs/adr/0027).
  if policy != "proactive" {
    self.runner(["explore", id, "--policy", policy]) |> ignore
  }
  if follow {
    self.briefing(["follow", id, "--source", "app#1", "--revision", "1"])
    |> ignore
    self.briefing(["tick"]) |> ignore
  }
}

///|
/// When mandate `id` is next due, in clock milliseconds.
async fn Trial::due_at(self : Trial, id : String) -> Int64 {
  guard self.plan(id) is { "due_ms": String(ms), .. } else {
    fail("not due: " + self.plan(id).stringify())
  }
  @string.parse_int64(ms)
}

///|
/// `base` with `extra`'s fields set.
fn merged(base : Json, extra : Map[String, Json]) -> Json {
  guard base is Object(fields) else { return base }
  let out : Map[String, Json] = Map([])
  for k, v in fields {
    out[k] = v
  }
  for k, v in extra {
    out[k] = v
  }
  Json::object(out)
}

///|
/// An exploration that found nothing.
let nothing : Json = {
  "fact": "disk I/O of a status read: nothing wasted",
  "next": "run the cross-client check once client B is here",
  "status": "waiting",
  "unchanged": true,
}

///|
async test "an existing mandate opted in explores while its check waits, keeps that check, and takes late evidence once" {
  trial(t => {
    t.explorer("self")
    // As every enrollment from before: it waits quietly.
    t.runner(["explore", "self", "--off"]) |> ignore
    t.reply({
      "fact": "client B is not on this host",
      "next": "run the cross-client check once client B is here",
      "status": "waiting",
      "await": "linked",
    })
    t.once("waiting") |> ignore
    for at in [4600000L, 1000000L + 2L * 86400000L] {
      t.clock(at)
      t.once("idle") |> ignore
    }
    assert_eq(t.messages(), 1)
    // Opted in: the check keeps its await, and other work goes on now.
    let now = 1000000L + 2L * 86400000L
    t.runner(["explore", "self"]) |> ignore
    assert_true(
      t.plan("self")
      is {
        "explore": true,
        "awaits": String(what),
        "due_ms": String(due),
        "phase": "explore",
        ..
      } &&
      what.contains("app#1") &&
      due == now.to_string(),
      msg=t.plan("self").stringify(),
    )
    t.reply({
      "fact": "status reads the whole history: 3.1 s",
      "problem": "slow status",
      "next": "reproduce it on a copy of the store",
      "status": "ready",
    })
    t.once("progress") |> ignore
    let explored = t.queued("thread-a")[1]
    assert_true(explored.contains("another direction"), msg=explored)
    assert_true(explored.contains("news on the tracker"), msg=explored)
    assert_false(explored.contains("The last result"), msg=explored)
    // The finding is pursued now, verified and resolved; the first check
    // is not retired by it.
    t.reply({
      "fact": "reproduced, fixed, installed: status takes 0.2 s",
      "problem": "slow status",
      "resolved": true,
      "check": 2,
      "validation": "measurement",
      "reference": "status bench",
      "next": "run the cross-client check once client B is here",
      "status": "waiting",
      "lead": "whether a cold start is as slow, since only a warm one was timed",
    })
    t.once("waiting") |> ignore
    assert_true(
      t.plan("self")
      is {
        "awaits": String(what),
        "problems": [{ "problem": "slow status", "status": "resolved", .. }],
        "quiet": 0,
        ..
      } &&
      what.contains("app#1"),
      msg=t.plan("self").stringify(),
    )
    assert_eq(t.due_at("self"), now + 900000L)
    // Late evidence, twice before a pass: it returns once, ahead of the
    // exploration, and a restart repeats nothing.
    t.issue(1, comments=[("owner", "client B is installed")])
    t.briefing(["tick"]) |> ignore
    t.issue(2, comments=[
      ("owner", "client B is installed"),
      ("owner", "and configured"),
    ])
    t.clock(now + 60000L)
    t.reply({
      "fact": "the cross-client check passes",
      "check": 1,
      "validation": "test",
      "reference": "cross-client run",
      "next": "watch for a regression",
      "status": "waiting",
    })
    t.once("waiting") |> ignore
    let back = t.queued("thread-a")[3]
    assert_true(back.contains("and configured"), msg=back)
    // Woken for it and not naming it again, the check no longer waits;
    // the lead it went before stays queued, due 15 minutes after this turn
    // (docs/adr/0027).
    assert_false(
      t.plan("self").stringify().contains("await_named"),
      msg=t.plan("self").stringify(),
    )
    assert_true(
      t.plan("self")
      is {
        "due_reason": String(why),
        "exploration": { "selected": { "source": "agent", .. }, .. },
        ..
      } &&
      why.contains("cold start"),
      msg=t.plan("self").stringify(),
    )
    assert_eq(t.due_at("self"), now + 60000L + 900000L)
    t.clock(now + 120000L)
    t.once("idle") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), 4)
    assert_true(
      invoke(t.exe, t.db, ["show", "self"])
      is { "mandate": { "evidence": [_, _], .. }, .. },
    )
    // Off again: the exploration due is withdrawn, the rest kept.
    t.runner(["explore", "self", "--off"]) |> ignore
    assert_true(
      t.plan("self") is { "explore": false, .. } &&
      !t.plan("self").stringify().contains("due_ms") &&
      !t.plan("self").stringify().contains("problems"),
      msg=t.plan("self").stringify(),
    )
    t.clock(now + 2L * 86400000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 4)
  })
}

///|
async test "queued leads are explored 15 or 30 minutes after a turn, 6 hours after three found nothing, a finding ends the streak, a lead runs once, and a timer holds" {
  trial(t => {
    t.explorer("perf", follow=false)
    assert_true(t.plan("perf") is { "explore": true, .. })
    // Each answer proposes the next question, rated, with why.
    let leads = [
      ("whether status latency grows with the history", "ordinary"),
      ("whether the follow loop reads its config twice", "high"),
      ("whether delivery retries waste typing", "ordinary"),
      ("whether review prompts exceed their budget", "high"),
      ("whether a cold cache slows the first pass", "high"),
    ]
    let proposing = (i : Int32) => {
      let (question, value) = leads[i]
      Json::array([
        {
          "question": Json::string(question),
          "why": "it would show where the time goes",
          "value": Json::string(value),
          "cost": "low",
        },
      ])
    }
    t.reply({
      "fact": "client B is not on this host",
      "next": "run the cross-client check once client B is here",
      "status": "waiting",
      "await": "owner",
      "leads": proposing(0),
    })
    t.once("waiting") |> ignore
    let mut at = 1000000L
    // Ordinary 30 minutes, high 15, ordinary 30; then three found nothing:
    // the next, rated high, waits 6 hours.
    for i, gap in [1800000L, 900000L, 1800000L, 21600000L] {
      assert_eq(t.due_at("perf"), at + gap)
      t.reply(merged(nothing, { "leads": proposing(i + 1) }))
      t.clock(at + gap - 1L)
      t.once("idle") |> ignore
      t.clock(at + gap)
      t.once("unchanged") |> ignore
      let told = t.queued("thread-a")[i + 1]
      assert_true(told.contains(leads[i].0), msg=told)
      assert_true(told.contains("where the time goes"), msg=told)
      at = at + gap
    }
    assert_eq(t.messages(), 5)
    assert_eq(t.reviewers(), 0)
    assert_true(
      t.plan("perf")
      is {
        "quiet": 4,
        "exploration": {
          "policy": "evidence",
          "slowed": true,
          "selected": { "reason": String(reason), .. },
          ..
        },
        ..
      } &&
      reason.contains("slowed to 6 h"),
      msg=t.plan("perf").stringify(),
    )
    assert_eq(t.due_at("perf"), at + 21600000L)
    // A new problem is a finding: the streak ends, a high lead in 15.
    at = at + 21600000L
    t.clock(at)
    t.reply({
      "fact": "status re-reads its config on each call",
      "problem": "config rereads",
      "next": "run the cross-client check once client B is here",
      "status": "waiting",
      "lead": "whether the config is cached across calls",
    })
    t.once("unchanged") |> ignore
    assert_true(t.plan("perf") is { "quiet": 0, .. })
    assert_eq(t.due_at("perf"), at + 900000L)
    // A rewording of a lead already explored runs no turn.
    at = at + 900000L
    t.clock(at)
    t.reply({
      "fact": "read the config path again",
      "next": "run the cross-client check, once client B is installed here",
      "status": "waiting",
      "lead": "is the config cached across the calls?",
    })
    t.once("waiting") |> ignore
    assert_false(
      t.plan("perf").stringify().contains("due_ms"),
      msg=t.plan("perf").stringify(),
    )
    let told = t.queued("thread-a")[6]
    assert_true(told.contains("the lead you named"), msg=told)
    assert_true(told.contains("config is cached"), msg=told)
    // The agent's own timer holds, and nothing comes before it.
    t.runner(["explore", "perf"]) |> ignore
    t.reply(merged(nothing, { "wake_seconds": 300 }))
    t.once("unchanged") |> ignore
    assert_eq(t.due_at("perf"), at + 300000L)
    t.clock(at + 299999L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 8)
  })
}

///|
async test "an exploring mandate's installed await keeps what the runner last saw of it across explorations" {
  trial(t => {
    let t = t.with_tool()
    t.explorer("tool", follow=false)
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.reply(
      merged(nothing, {
        "await": "installed:tool>=1.2",
        "lead": "the tool's startup time, never measured",
      }),
    )
    t.once("unchanged") |> ignore
    t.clock(1060000L)
    t.once("idle") |> ignore
    let seen = "last seen: tool 1.1.0"
    assert_true(
      t.plan("tool") is { "awaits": String(what), .. } && what.contains(seen),
      msg=t.plan("tool").stringify(),
    )
    t.clock(t.due_at("tool"))
    t.reply(nothing)
    t.once("unchanged") |> ignore
    assert_true(
      t.plan("tool") is { "awaits": String(what), .. } && what.contains(seen),
      msg=t.plan("tool").stringify(),
    )
  })
}

///|
async test "work that does not explore waits quietly, and a parked or revoked explorer starts no turn and writes nothing" {
  trial(t => {
    // Finite work: no exploration, and explore refuses it.
    let here = t.bound_waiter("finite")
    assert_true(t.plan("finite") is { "explore": false, .. })
    let refused = t.refused(["explore", "finite"])
    assert_true(
      refused.stringify().contains("only an ongoing validation mandate"),
      msg=refused.stringify(),
    )
    t.reply({ "fact": "f", "next": "n", "status": "waiting" })
    t.once("waiting") |> ignore
    t.clock(1000000L + 2L * 86400000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 1)
    t.runner(["disable", "finite"]) |> ignore
    // An explorer, unbound: never due on its own.
    t.clock(1000000L)
    t.from(here, [
      "mandate", "create", "parked", "--key", "open", "--words", "Review", "--outcome",
      "Validated", "--scope", "Samples", "--criterion", "Verify", "--next", "Start",
      "--mode", "ongoing",
    ])
    |> ignore
    t.runner(["enable", "parked"]) |> ignore
    t.runner(["grant", "parked", "--checkout", "fixes", "--revision", "1"])
    |> ignore
    t.reply(
      merged(nothing, { "await": "owner", "lead": "the review's sample size" }),
    )
    t.once("unchanged") |> ignore
    t.runner(["unbind", "parked"]) |> ignore
    t.clock(1000000L + 900000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    // Bound again with its grant revoked, an exploration's tracker write is
    // refused.
    t.from(here, ["runner", "bind", "parked"]) |> ignore
    t.runner(["revoke", "parked"]) |> ignore
    t.reply(merged(opening(), { "problem": "lost cursor" }))
    let out = t.once("waiting")
    assert_true(
      out
      is { "tracker": { "status": "refused", "detail": String(why), .. }, .. } &&
      why.contains("no live tracker grant"),
      msg=out.stringify(),
    )
    assert_eq(t.effects(), "")
  })
}

///|
async test "fruitless explorations and failures of different problems start no review; two failures of one start one, and its fruitless experiment moves on" {
  trial(t => {
    t.explorer("rev", follow=false)
    t.reply(merged(nothing, { "await": "owner", "lead": "lead 0" }))
    t.once("unchanged") |> ignore
    // Two explorations that find nothing.
    for i in 1..<=2 {
      t.reply(merged(nothing, { "lead": Json::string("lead \{i}") }))
      t.clock(t.due_at("rev"))
      t.once("unchanged") |> ignore
    }
    assert_eq(t.reviewers(), 0)
    // Failed attempts at two different problems.
    for problem in ["slow status", "slow disk"] {
      t.clock(t.due_at("rev"))
      t.reply({
        "fact": "tried a cache for \{problem}",
        "problem": problem,
        "failed": "no faster",
        "next": "try another way",
        "status": "ready",
      })
      t.once("unchanged") |> ignore
    }
    assert_eq(t.reviewers(), 0)
    // A second failed attempt at the same one.
    t.clock(t.due_at("rev"))
    t.reply({
      "fact": "tried batching the disk reads",
      "problem": "slow disk",
      "failed": "no faster",
      "next": "try another way",
      "status": "ready",
    })
    t.once("unchanged") |> ignore
    assert_true(
      t.plan("rev") is { "phase": "review", "due_reason": String(why), .. } &&
      why.contains("slow disk"),
      msg=t.plan("rev").stringify(),
    )
    @fs.write_text(t.db + ".review-reply", review.stringify())
    t.once("reviewed") |> ignore
    assert_eq(t.reviewers(), 1)
    // Its experiment changes nothing: the problem waits for new evidence,
    // and exploration moves on.
    t.reply({
      "fact": "cold read",
      "observation": "the same timing",
      "problem": "slow disk",
      "failed": "no change",
      "next": "run the cross-client check once client B is here",
      "status": "waiting",
      "lead": "whether the write path is as slow",
    })
    t.once("unchanged") |> ignore
    assert_true(
      t.plan("rev")
      is {
        "phase": "explore",
        "problems": [
          { "problem": "slow disk", "review_waits_for_new_evidence": true, .. },
          ..,
        ],
        ..
      },
      msg=t.plan("rev").stringify(),
    )
    for _ in 0..<2 {
      t.clock(t.due_at("rev"))
      t.reply({
        "fact": "tried again",
        "problem": "slow disk",
        "failed": "no faster",
        "next": "try another way",
        "status": "ready",
      })
      t.once("unchanged") |> ignore
    }
    assert_eq(t.reviewers(), 1)
    // The review started the count of failed attempts afresh: its
    // experiment's and the two since.
    assert_true(
      t.plan("rev")
      is {
        "problems": [
          {
            "problem": "slow disk",
            "failures": 3,
            "review_waits_for_new_evidence": true,
            ..
          },
          ..,
        ],
        ..
      },
      msg=t.plan("rev").stringify(),
    )
    // New evidence: the next failed attempt at it is reviewed again.
    t.issue(0)
    t.briefing([
      "follow",
      "rev",
      "--source",
      "app#1",
      "--revision",
      t.revision("rev"),
    ])
    |> ignore
    t.briefing(["tick"]) |> ignore
    t.issue(1, comments=[("owner", "the disk was swapped")])
    t.briefing(["tick"]) |> ignore
    t.reply({
      "fact": "tried once more",
      "problem": "slow disk",
      "failed": "no faster",
      "next": "try another way",
      "status": "ready",
    })
    t.once("unchanged") |> ignore
    assert_true(
      t.plan("rev") is { "phase": "review", "due_reason": String(why), .. } &&
      why.contains("slow disk"),
      msg=t.plan("rev").stringify(),
    )
  })
}

///|
async test "an exploration is told in the owner's language, briefly, and a lead says only itself" {
  trial(t => {
    t.explorer(
      "zh",
      words="验证跨客户端发布",
      next="等客户端 B 到了再做跨客户端检查",
      follow=false,
    )
    t.reply({
      "fact": "本机没有客户端 B",
      "next": "等客户端 B 到了再做跨客户端检查",
      "status": "waiting",
      "await": "owner",
    })
    t.once("unchanged") |> ignore
    // Turned on by the owner: where to look.
    t.runner(["explore", "zh"]) |> ignore
    t.reply(
      merged(nothing, {
        "fact": "看了磁盘读写，没有浪费",
        "lead": "冷启动是否同样慢：只量过热启动",
      }),
    )
    t.once("unchanged") |> ignore
    t.clock(t.due_at("zh"))
    t.reply(merged(nothing, { "fact": "冷启动一样快" }))
    t.once("unchanged") |> ignore
    let first = t.queued("thread-a")[1]
    let second = t.queued("thread-a")[2]
    assert_true(first.contains("换个方向"), msg=first)
    assert_true(first.contains("对方"), msg=first)
    assert_false(first.contains("最近的结果"), msg=first)
    assert_false(first.contains("等客户端 B 到了"), msg=first)
    assert_true(second.contains("去查你提到的线索"), msg=second)
    assert_true(second.contains("冷启动是否同样慢"), msg=second)
    assert_false(second.contains("最近的结果"), msg=second)
    // Brief: the update before the command that reads its details, whose
    // paths depend on where it runs.
    let update = second.split("\n\n↳").next().unwrap()
    assert_true(@utf8.encode(update).length() < 200, msg=second)
    // Its lead explored and none named: nothing is due.
    assert_false(
      t.plan("zh").stringify().contains("due_ms"),
      msg=t.plan("zh").stringify(),
    )
  })
}

///|
/// Explorer `id` failing at "slow read" at 1000000 ms, then reporting
/// `second` on its exploration at 1900000 ms.
async fn Trial::failed_again(self : Trial, id : String, second : Json) -> Unit {
  self.explorer(id)
  self.reply({
    "fact": "a read takes 4 s",
    "problem": "slow read",
    "failed": "a cache did not help",
    "next": "try batching",
    "status": "waiting",
    "lead": "whether batching the reads helps",
  })
  self.once("unchanged") |> ignore
  assert_eq(self.due_at(id), 1900000L)
  self.clock(1900000L)
  self.reply(second)
  self.once("unchanged") |> ignore
}

///|
/// A second failure at `problem`, waiting with `timer`'s fields.
fn second_failure(problem : String, timer : Map[String, Json]) -> Json {
  merged(
    {
      "fact": "batching did not help either",
      "problem": problem,
      "failed": "still 4 s",
      "next": "measure again after the nightly build",
      "status": "waiting",
    },
    timer,
  )
}

///|
async test "a review a second failure makes due keeps its not-before across restarts and evidence, and a fallback yields to evidence" {
  let not_before : Map[String, Json] = {
    "wake_seconds": 3600,
    "not_before": true,
  }
  // The hard wait holds the review: nothing at the report time, nor 1 ms
  // before, linked evidence and new runners between; exactly one when due.
  trial(t => {
    t.failed_again("hard", second_failure("slow read", not_before))
    assert_true(
      t.plan("hard") is { "phase": "review", "hold": true, .. },
      msg=t.plan("hard").stringify(),
    )
    assert_eq(t.due_at("hard"), 5500000L)
    let told = t.messages()
    t.once("idle") |> ignore
    t.issue(1, comments=[("owner", "nightly build started")])
    t.briefing(["tick"]) |> ignore
    t.clock(5499999L)
    for _ in 0..<2 {
      t.once("idle") |> ignore
    }
    assert_eq(t.due_at("hard"), 5500000L)
    assert_eq(t.reviewers(), 0)
    assert_eq(t.messages(), told)
    t.clock(5500000L)
    @fs.write_text(t.db + ".review-reply", review.stringify())
    t.once("reviewed") |> ignore
    assert_eq(t.reviewers(), 1)
    assert_eq(t.messages(), told)
    // The evidence the not-before held comes next, remembered.
    assert_true(
      t.plan("hard") is { "phase": "unblock", .. },
      msg=t.plan("hard").stringify(),
    )
  })
  // A fallback check waits for its time, with no evidence before it.
  trial(t => {
    t.failed_again(
      "soft",
      second_failure("slow read", { "wake_seconds": 3600 }),
    )
    assert_true(
      t.plan("soft") is { "phase": "review", "hold": false, .. },
      msg=t.plan("soft").stringify(),
    )
    assert_eq(t.due_at("soft"), 5500000L)
    t.clock(5499999L)
    t.once("idle") |> ignore
    assert_eq(t.reviewers(), 0)
    t.clock(5500000L)
    @fs.write_text(t.db + ".review-reply", review.stringify())
    t.once("reviewed") |> ignore
    assert_eq(t.reviewers(), 1)
  })
  // Material evidence comes before a fallback check.
  trial(t => {
    t.failed_again(
      "early",
      second_failure("slow read", { "wake_seconds": 3600 }),
    )
    t.clock(2000000L)
    t.issue(1, comments=[("owner", "nightly build started")])
    t.briefing(["tick"]) |> ignore
    assert_true(t.due_at("early") <= 2000000L, msg=t.plan("early").stringify())
    @fs.write_text(t.db + ".review-reply", review.stringify())
    t.once("reviewed") |> ignore
    assert_eq(t.reviewers(), 1)
  })
  // With no timer the review is due at once.
  trial(t => {
    t.failed_again("now", second_failure("slow read", {}))
    assert_true(t.plan("now") is { "phase": "review", .. })
    assert_eq(t.due_at("now"), 1900000L)
    @fs.write_text(t.db + ".review-reply", review.stringify())
    t.once("reviewed") |> ignore
    assert_eq(t.reviewers(), 1)
  })
  // Failures of two problems start no review; the not-before holds.
  trial(t => {
    t.failed_again("two", second_failure("slow write", not_before))
    assert_true(
      t.plan("two") is { "phase": "unblock", "hold": true, .. },
      msg=t.plan("two").stringify(),
    )
    assert_eq(t.due_at("two"), 5500000L)
    t.clock(5499999L)
    t.once("idle") |> ignore
    assert_eq(t.reviewers(), 0)
  })
}
