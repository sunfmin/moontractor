///|
/// Goal 7 at event `n`, its member the app issue's worker at `status` since `landing`,
/// started at `started`, stuck as `stuck` gives its `cause` and `why`
/// (not at all, where `None`), its member the api issue waiting.
async fn Trial::landing_stuck(
  self : Trial,
  n : Int32,
  stuck : (Json, String)?,
  started~ : Int64 = 1798106000000L,
  landing~ : Int64 = 1798133672157L,
  status~ : String = "landing",
) -> Unit {
  self.app(n, status)
  let doing : Json = {
    "checkout": "app",
    "number": 1,
    "status": Json::string(status),
    "doing": {
      "status": Json::string(status),
      "why": Json::null(),
      "since": Json::number(landing.to_double()),
    },
  }
  @fs.write_text(self.db + ".brief", doing.stringify())
  let goal : Json = {
    "goal": 7,
    "of": 2,
    "name": "migration",
    "state": "open",
    "under_way": [
      {
        "issue": "app#1",
        "at": Json::string(status),
        "since": Json::number(started.to_double()),
      },
    ],
    "waiting": [{ "issue": "api#2", "for": ["app#1"] }],
    "stuck": Json::array(
      stuck
      .map(s => {
        let row : Json = {
          "issue": "app#1",
          "cause": s.0,
          "why": Json::string(s.1),
        }
        row
      })
      .iter()
      .collect(),
    ),
  }
  @fs.write_text(self.db + ".goal", goal.stringify())
  @fs.write_text(
    self.db + ".events",
    "{\"changes\":[{\"kind\":\"goal\",\"data\":{\"goal\":7}}],\"cursor\":\"l\{n}\"}",
  )
}

///|
/// Under way `minutes`, as factorium gives its cause and says it.
fn long(minutes : Int32) -> (Json, String) {
  (
    {
      "long": {
        "ms": Json::number(minutes.to_double() * 60000.0),
        "longest": 21768053,
        "landings": 40,
      },
    },
    "under way \{minutes} min, longer than any of its checkout's last 40 landings took (362 min at most)",
  )
}

///|
/// Mandate `ship`, awaiting each landing of goal 7, told nothing yet of the app issue,
/// whose landing is under way.
async fn Trial::landing_waiter(self : Trial) -> Map[String, String] {
  self.api()
  self.landing_stuck(0, None)
  self.conversation("block:a", "thread-a")
  let here = self.in_rex("block:a", "thread-a")
  self.create_in(here, "ship") |> ignore
  self.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
  |> ignore
  self.briefing(["tick"]) |> ignore
  self.told_of(here, 1, "ship", awaited="each")
  here
}

///|
async test "an issue stuck by a long landing wakes its mandate once however its minutes grow, and again for another cause, in a later landing, by another worker or once freed and stuck again" {
  trial(t => {
    let here = t.landing_waiter()
    t.landing_stuck(1, Some(long(418)))
    t.told_of(here, 2, "under way 418 min", awaited="each")
    for i, minutes in [433, 480, 836] {
      t.landing_stuck(2 + i, Some(long(minutes)))
      t.once("idle") |> ignore
      assert_eq(t.messages(), 2, msg="\{minutes} min")
    }
    // The sentence is shown as it reads now.
    let shown = t.briefing(["show", "ship"]).stringify()
    assert_true(shown.contains("under way 836 min"), msg=shown)
    let later = 1798160000000L
    t.landing_stuck(5, Some(long(840)), landing=later)
    t.told_of(here, 3, "under way 840 min", awaited="each")
    let cut : Json = {
      "uncut": { "checkout": "app", "why": "cutting 1.2 failed" },
    }
    t.landing_stuck(
      6,
      Some((cut, "app makes no cut as things are: cutting 1.2 failed")),
      landing=later,
    )
    t.told_of(here, 4, "cutting 1.2 failed", awaited="each")
    t.landing_stuck(7, Some(long(860)), landing=later)
    t.told_of(here, 5, "under way 860 min", awaited="each")
    t.landing_stuck(8, None, landing=later)
    t.once("idle") |> ignore
    t.landing_stuck(9, Some(long(870)), landing=later)
    t.told_of(here, 6, "under way 870 min", awaited="each")
    t.landing_stuck(10, Some(long(880)), started=1798110000000L, landing=later)
    t.told_of(here, 7, "under way 880 min", awaited="each")
  })
}

///|
async test "an issue stuck by a long landing, told by a build that knew it by its sentence, is not told once more; one it knew stuck for another cause is" {
  for
    known in [
      long(418).1,
      "it waits for api#2, which waits for a person: under way 5 min at most",
    ] {
    trial(t => {
      let here = t.landing_waiter()
      // With no cause given, a stuck is known by its sentence, as every
      // stuck was by the builds before.
      t.landing_stuck(1, Some((Json::null(), known)))
      t.told_of(here, 2, known, awaited="each")
      t.landing_stuck(2, Some(long(433)))
      if known == long(418).1 {
        t.once("idle") |> ignore
        assert_eq(t.messages(), 2)
        t.landing_stuck(3, Some(long(480)))
        t.once("idle") |> ignore
        assert_eq(t.messages(), 2)
        t.landing_stuck(4, Some(long(490)), landing=1798160000000L)
        t.told_of(here, 3, "under way 490 min", awaited="each")
      } else {
        t.told_of(here, 3, "under way 433 min", awaited="each")
      }
    })
  }
}

///|
async test "an issue stuck by how long its work takes is told once while its worker waits and goes on" {
  trial(t => {
    let here = t.landing_waiter()
    t.landing_stuck(1, Some(long(418)), status="working")
    t.told_of(here, 2, "under way 418 min", awaited="each")
    for i, status in ["waiting", "working"] {
      let since = 1798140000000L + i.to_int64()
      t.landing_stuck(2 + i, Some(long(433 + i)), landing=since, status~)
      t.once("idle") |> ignore
      assert_eq(t.messages(), 2, msg=status)
    }
  })
}
