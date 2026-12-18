///|
/// One pass, as it answers: nothing done for it.
async fn Trial::pass(self : Trial) -> Json {
  self.runner(["once", "--wait", "--timeout", "15"])
}

///|
/// Mandate `id`, created by the conversation `thread` in block `block`,
/// which it shows, and enrolled.
async fn Trial::bound_to(
  self : Trial,
  id : String,
  block~ : String = "block:a",
  thread~ : String = "thread-a",
) -> Map[String, String] {
  self.conversation(block, thread)
  let here = self.in_rex(block, thread)
  self.create_in(here, id) |> ignore
  here
}

///|
/// Drive bound mandate `id` into its review: two turns that change nothing.
async fn Trial::stall(
  self : Trial,
  here : Map[String, String],
  id : String,
  thread~ : String = "thread-a",
) -> Unit {
  let same : Json = {
    "fact": "same result",
    "next": "retry",
    "status": "ready",
    "unchanged": true,
  }
  for at in [1000000L, 1120000L] {
    self.clock(at)
    assert_true(self.pass() is { "runner": "delivered", .. })
    self.reply_to(here, id, self.queued(thread).last().unwrap(), same) |> ignore
    assert_true(self.pass() is { "runner": "unchanged", .. })
  }
  assert_true(self.plan(id) is { "phase": "review", .. })
}

///|
let review : Json = {
  "fact": "compared samples",
  "review": "same result twice",
  "hypothesis": "cache masks change",
  "experiment": "cold read",
  "falsifier": "same cold timing",
  "status": "ready",
  "next": "measure",
}

///|
async test "an unbound mandate runs no model and queues nothing: it waits, saying how to bind" {
  trial(t => {
    // Outside Rex: no origin.
    t.enroll_outside("index")
    t.clock(1000000L + 2L * 86400000L)
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_true(
      t.plan("index") is { "due_reason": String(why), .. } &&
      !t.plan("index").stringify().contains("due_ms") &&
      why.contains("no origin conversation") &&
      why.contains("runner bind index"),
      msg=t.plan("index").stringify(),
    )
    // An unverified capture binds nothing, and waits the same way.
    let env = t.in_rex("block:b", "thread-b")
    env["REX_WHOAMI_BLOCK"] = "block:other"
    t.create_in(env, "unverified") |> ignore
    assert_true(t.pass() is { "runner": "idle", .. })
    // Bound from its conversation, its turn goes there.
    t.conversation("block:a", "thread-a")
    t.from(t.in_rex("block:a", "thread-a"), ["runner", "bind", "index"])
    |> ignore
    assert_true(t.pass() is { "runner": "delivered", "id": "index", .. })
    assert_eq(t.queued("thread-a").length(), 1)
  })
}

///|
async test "unbind parks a mandate: no headless turn, and a bind brings it back to its conversation" {
  trial(t => {
    let here = t.bound_to("index")
    assert_true(t.pass() is { "runner": "delivered", .. })
    t.reply_to(here, "index", t.queued("thread-a")[0], {
      "fact": "f",
      "next": "n",
      "status": "ready",
    })
    |> ignore
    assert_true(t.pass() is { "runner": "progress", .. })
    let unbound = t.runner(["unbind", "index"])
    assert_true(
      unbound is { "runner": "unbound", "parked": String(how), .. } &&
      how.contains("runner bind index"),
      msg=unbound.stringify(),
    )
    t.clock(1000000L + 86400000L)
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_true(
      t.plan("index") is { "due_reason": String(why), .. } &&
      why.contains("unbound by the owner"),
      msg=t.plan("index").stringify(),
    )
    t.from(here, ["runner", "bind", "index"]) |> ignore
    assert_true(t.pass() is { "runner": "delivered", .. })
    assert_eq(t.queued("thread-a").length(), 2)
  })
}

///|
async test "an independent review runs once in a labelled Rex terminal of its origin's session, and its answer reaches the origin once" {
  trial(t => {
    let here = t.bound_to("index")
    t.stall(here, "index")
    @fs.write_text(t.db + ".review-reply", review.stringify())
    t.clock(1360000L)
    let started = t.pass()
    assert_true(
      started
      is {
        "runner": "reviewing",
        "turn": 3,
        "block": "block:review-1",
        "label": "moontractor review index turn 3",
        ..
      },
      msg=started.stringify(),
    )
    let launched = @fs.read_text(t.db + ".rex-calls")
    assert_true(
      launched.contains(
        "run --session session:trial --label moontractor review index turn 3 --focus=false --shell=none",
      ),
      msg=launched,
    )
    // Fresh, from the evidence alone, review only.
    let prompt = @fs.read_text(t.db + ".review-prompts")
    assert_true(prompt.contains("independent reviewer"), msg=prompt)
    assert_true(prompt.contains("same result"), msg=prompt)
    assert_false(prompt.contains("\"history\""), msg=prompt)
    assert_eq(
      @fs.read_text(t.db + ".review-runs"),
      "\{t.db}.codex-home \{@process.run("pwd", [], stdout=Collect).stdout_text().trim()}\n",
    )
    assert_true(t.pass() is { "runner": "reviewed", "turn": 3, .. })
    // Once, to the origin, with the experiment.
    assert_true(t.pass() is { "runner": "delivered", "turn": 4, .. })
    let message = t.queued("thread-a").last().unwrap()
    assert_true(message.contains("independent review answered"), msg=message)
    assert_true(message.contains("cache masks change"), msg=message)
    t.clock(1400000L)
    assert_true(t.pass() is { "runner": "idle", .. })
    assert_eq(@fs.read_text(t.db + ".reviewers").split("\n").count() - 1, 1)
  })
}

///|
async test "a bound working turn is never told to stay read-only, and a conversation told so before hears that it no longer holds" {
  trial(t => {
    let here = t.bound_to("index")
    assert_true(t.pass() is { "runner": "delivered", .. })
    let first = t.queued("thread-a")[0]
    let details = t.from(here, ["runner", "turn", "index", "--turn", "1"])
    guard details is { "rules": String(rules), .. } else {
      fail(details.stringify())
    }
    for
      word in [
        "read-only", "No side effects", "Perform one bounded", "no-side-effect",
      ] {
      assert_false(first.contains(word), msg=first)
      assert_false(
        rules.contains(word) && !rules.contains("no longer"),
        msg=rules,
      )
    }
    assert_true(rules.contains("own rules"), msg=rules)
    assert_true(rules.contains("tracker"), msg=rules)
    // A conversation bound before, which a turn told to stay read-only.
    t.reply_to(here, "index", first, {
      "fact": "f",
      "next": "n",
      "status": "ready",
    })
    |> ignore
    assert_true(t.pass() is { "runner": "progress", .. })
    let store = @db.open(t.db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE origins SET rules=0", [])
    })
    |> ignore
    store.close()
    assert_true(t.pass() is { "runner": "delivered", .. })
    let told = t.queued("thread-a")[1]
    assert_true(told.contains("no longer holds"), msg=told)
    t.reply_to(here, "index", told, {
      "fact": "g",
      "next": "m",
      "status": "ready",
    })
    |> ignore
    assert_true(t.pass() is { "runner": "progress", .. })
    assert_true(t.pass() is { "runner": "delivered", .. })
    assert_false(t.queued("thread-a")[2].contains("no longer holds"))
  })
}
