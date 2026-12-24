///|
/// Mandate `ship` following goal 7 of the app and api issues, both under way and
/// titled, whose first turn answered `next` and awaits `awaited`.
async fn Trial::two_under_way(
  self : Trial,
  next : String,
  awaited~ : String = "linked",
) -> Map[String, String] {
  self.outside()
  self.landing(0, [])
  self.conversation("block:a", "thread-a")
  let here = self.in_rex("block:a", "thread-a")
  self.create_in(here, "ship") |> ignore
  self.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
  |> ignore
  self.briefing(["tick"]) |> ignore
  self.once("delivered") |> ignore
  self.answer_next(here, 0, next, awaited~)
  here
}

///|
/// The goal's issues at event `n`: those of `landed` landed, the others
/// worked on.
async fn Trial::landing(
  self : Trial,
  n : Int32,
  landed : Array[String],
) -> Unit {
  let members = []
  for
    issue in [
      ("app", 1, "issue", "Faster tables"),
      ("api", 2, "api", "QA trial of v2"),
    ] {
    let (repo, number, file, title) = issue
    let link = "\{repo}#\{number}"
    let done = landed.contains(link)
    members.push((link, if done { "cut" } else { "under_way" }))
    let shown : Json = {
      "checkout": Json::string(repo),
      "number": ToJson::to_json(number),
      "title": Json::string(title),
      "status": Json::string(if done { "closed" } else { "working" }),
      "reason": if done {
        "landed as abc"
      } else {
        Json::null()
      },
      "comments": [],
      "waits": [],
    }
    @fs.write_text("\{self.db}.\{file}", shown.stringify())
  }
  self.goal_of(n, members)
}

///|
/// The app issue parked at event `n`, its worker's `status` and `why` as
/// `issue show --brief` answers them.
async fn Trial::parked(
  self : Trial,
  n : Int32,
  status : String,
  why : String,
) -> Unit {
  self.app(n, "parked")
  let brief : Json = {
    "checkout": "app",
    "number": 1,
    "status": "parked",
    "waits": [],
    "doing": {
      "status": Json::string(status),
      "why": Json::string(why),
      "since": 1,
    },
  }
  @fs.write_text(self.db + ".brief", brief.stringify())
  @fs.write_text(
    self.db + ".events",
    "{\"changes\":[{\"kind\":\"worker\",\"event\":\"WorkerLimited\",\"checkout\":\"app\",\"number\":1}],\"cursor\":\"p\{n}\"}",
  )
}

///|
/// The last message, `n` in all, delivered by the next pass.
async fn Trial::message(self : Trial, n : Int32) -> String {
  self.once("delivered") |> ignore
  assert_eq(self.messages(), n)
  self.queued("thread-a")[n - 1]
}

///|
async test "a landing the next step does not name waits an hour, then is told with its number and title, once" {
  trial(t => {
    let here = t.two_under_way("Read app#1 when it lands")
    t.landing(1, ["api#2"])
    t.quiet_at(1)
    t.clock(1000000L + 3540000L)
    t.quiet_at(1)
    t.clock(1000000L + 3700000L)
    let told = t.message(2)
    for part in ["api#2", "QA trial of v2", "has landed"] {
      assert_true(told.contains(part), msg=told)
    }
    t.answer_next(here, 1, "Read app#1 when it lands", outcome="unchanged")
    t.clock(1000000L + 9000000L)
    t.quiet_at(2)
  })
}

///|
async test "a landing the next step names is told at once, and what landed before goes with it" {
  trial(t => {
    let here = t.two_under_way("Read app#1 when it lands")
    t.landing(1, ["api#2"])
    t.quiet_at(1)
    t.landing(2, ["api#2", "app#1"])
    let told = t.message(2)
    for part in ["app#1", "api#2", "QA trial of v2"] {
      assert_true(told.contains(part), msg=told)
    }
    t.answer_next(here, 1, "verify the migration")
    t.clock(1000000L + 9000000L)
    t.quiet_at(2)
  })
}

///|
async test "a wait named as data wakes at once: a next issue by its title before it is filed, one by number though the step names others, or each" {
  for
    case in [
      ("next:api:QA trial", "Look at the next trial", true),
      ("next:api:Soak", "Look at the next soak", false),
      ("api#2", "Then read app#1", true),
      ("app#1", "Then read api#2", false),
      ("each", "Read on", true),
    ] {
    let (awaited, next, at_once) = case
    trial(t => {
      t.two_under_way(next, awaited~) |> ignore
      t.landing(1, ["api#2"])
      if at_once {
        let told = t.message(2)
        assert_true(told.contains("api#2"), msg=told)
      } else {
        t.quiet_at(1)
      }
    })
  }
}

///|
async test "a named issue stopped at a usage limit wakes once, with why; one parked behind the heavy queue, or that nothing names, does not" {
  let limit = "its engine is at its limit, parked until it resets at 12:30"
  trial(t => {
    let here = t.two_under_way("Read app#1 when it lands")
    t.parked(1, "waiting", limit)
    let told = t.message(2)
    assert_true(told.contains("app#1") && told.contains(limit), msg=told)
    t.answer_next(here, 1, "Read app#1 when it lands", outcome="unchanged")
    t.parked(2, "waiting", limit)
    t.quiet_at(2)
    // Kept once, and as told (docs/adr/0088).
    let kept = t.store.read(tx => {
      tx
      .query("SELECT id,told>=at FROM stops", [])
      .map(r => (r.text(0), r.int(1)))
    })
    assert_eq(kept.length(), 1)
    assert_eq(kept[0].1, 1)
  })
  for
    case in [
      ("Read app#1 when it lands", "working"),
      ("verify the migration", "waiting"),
    ] {
    trial(t => {
      t.two_under_way(case.0) |> ignore
      t.parked(1, case.1, "its heavy command waits in the queue")
      t.quiet_at(1)
    })
  }
}

///|
async test "a person's word on a member nothing names wakes at once" {
  trial(t => {
    t.two_under_way("Read app#1 when it lands") |> ignore
    t.api(comments=[said("owner", "stop the trial")])
    t.goal_of(1, [("app#1", "under_way"), ("api#2", "under_way")])
    let told = t.message(2)
    assert_true(told.contains("stop the trial"), msg=told)
  })
}

///|
async test "what waits to be told outlives a delivery refused" {
  trial(t => {
    t.two_under_way("Read app#1 when it lands") |> ignore
    t.landing(1, ["api#2"])
    t.quiet_at(1)
    t.clock(1000000L + 3700000L)
    @fs.write_text(t.db + ".deliver-fail", "")
    t.once("undelivered") |> ignore
    t.once("idle") |> ignore
    @fs.remove(t.db + ".deliver-fail")
    t.clock(1000000L + 3900000L)
    let told = t.message(2)
    assert_true(told.contains("QA trial of v2"), msg=told)
  })
}

///|
async test "an owner's report whose next step names what already landed has it told at once" {
  trial(t => {
    let here = t.two_under_way("Read app#1 when it lands")
    t.landing(1, ["api#2"])
    t.quiet_at(1)
    t.from(here, [
      "mandate", "report", "ship", "--key", "turn", "--revision", "2", "--fact",
      "the trial matters first", "--next", "Read api#2 when it lands", "--status",
      "waiting",
    ])
    |> ignore
    let told = t.message(2)
    assert_true(told.contains("QA trial of v2"), msg=told)
  })
}

///|
async test "an exploration says nothing of what landed meanwhile, which is told at its hour" {
  trial(t => {
    t.explorer("ship", follow=false)
    t.outside()
    t.landing(0, [])
    t.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
    |> ignore
    t.briefing(["tick"]) |> ignore
    let waits : Json = {
      "fact": "both issues are under way",
      "next": "Read app#1 when it lands",
      "status": "waiting",
      "await": "linked",
    }
    t.reply(merged(waits, { "lead": "whether status reads its config twice" }))
    t.once("waiting") |> ignore
    t.landing(1, ["api#2"])
    t.quiet_at(1)
    t.reply(merged(waits, { "unchanged": true }))
    t.clock(t.due_at("ship"))
    t.once("unchanged") |> ignore
    let explores = t.queued("thread-a")[1]
    assert_true(explores.contains("reads its config twice"), msg=explores)
    assert_false(explores.contains("api#2"), msg=explores)
    t.clock(1000000L + 3700000L)
    t.once("unchanged") |> ignore
    let told = t.queued("thread-a")[2]
    assert_true(told.contains("QA trial of v2"), msg=told)
  })
}

///|
async test "what waits to be told keeps its place in evidence too long for the room, read again before its hour" {
  trial(t => {
    t.finished_beside(String::make(510, 'w')) |> ignore
    let members = [("app#1", "under_way")]
    // The goal's last in order, and too long for the room the others leave.
    t.seed(7, "Work number 7", status="closed")
    @fs.write_text(
      t.db + ".fixes.7.reason",
      "landed as " + String::make(450, 'a'),
    )
    for n in 1..<=7 {
      members.push(("fixes#\{n}", "finished"))
    }
    let told = t.messages()
    for n in 1..<=2 {
      t.goal_of(n, members)
      t.briefing(["tick"]) |> ignore
    }
    t.clock(1000000L + 3700000L)
    t.once("unchanged") |> ignore
    assert_eq(t.messages(), told + 1)
    let kept = t.last_evidence()
    assert_true(kept.contains("left out here"), msg=kept)
    assert_true(kept.contains("fixes#7 finished in tracker"), msg=kept)
  })
}
