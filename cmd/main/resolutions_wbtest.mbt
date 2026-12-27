///|
/// The three problems explorer `id` names on three explorations while its
/// linked check waits, still open.
let three_problems : Array[String] = [
  "slow status", "config rereads", "lost cursor",
]

///|
/// Explorer `id` waiting on its linked check, with `three_problems` open.
async fn Trial::three_open(self : Trial, id : String) -> Unit {
  self.explorer(id)
  self.reply({
    "fact": "client B is not on this host",
    "next": "run the cross-client check once client B is here",
    "status": "waiting",
    "await": "linked",
    "lead": "where status spends its time",
  })
  self.once("waiting") |> ignore
  for problem in three_problems {
    self.clock(self.due_at(id))
    self.reply({
      "fact": "found \{problem}",
      "problem": problem,
      "next": "run the cross-client check once client B is here",
      "status": "waiting",
      "lead": "what else \{problem} costs",
    })
    self.once("unchanged") |> ignore
  }
}

///|
/// The problems the plan of `id` lists, by name: (status, fact).
async fn Trial::problem_rows(
  self : Trial,
  id : String,
) -> Map[String, (String, String)] {
  let rows : Map[String, (String, String)] = Map([])
  if self.plan(id) is { "problems": Array(named), .. } {
    for p in named {
      if p
        is {
          "problem": String(name),
          "status": String(status),
          "fact": String(fact),
          ..
        } {
        rows[name] = (status, fact)
      }
    }
  }
  rows
}

///|
/// A report of one verification run that resolved each of `names`, with
/// evidence of its own.
fn resolving(names : Array[String]) -> Json {
  merged(nothing, {
    "fact": "one release installed and verified; each problem checked again",
    "unchanged": false,
    "resolved_problems": Json::array(
      names.map(n => {
        Json::object({
          "problem": Json::string(n),
          "fact": Json::string("verified gone after install: \{n}"),
        })
      }),
    ),
  })
}

///|
async test "one report resolves several verified problems in one delivery, keeps the waiting check and writes nothing more" {
  trial(t => {
    t.three_open("multi")
    let before = t.messages()
    let opened = t.problem_rows("multi")
    assert_true(
      three_problems.iter().all(p => opened.get(p) is Some(("open", _))),
      msg=t.plan("multi").stringify(),
    )
    t.clock(t.due_at("multi"))
    t.reply(resolving(three_problems))
    t.once("unchanged") |> ignore
    assert_eq(t.messages(), before + 1)
    let rows = t.problem_rows("multi")
    for p in three_problems {
      assert_eq(
        rows.get(p),
        Some(("resolved", "verified gone after install: \{p}")),
        msg=t.plan("multi").stringify(),
      )
    }
    assert_true(
      t.plan("multi") is { "awaits": String(what), "quiet": 0, .. } &&
      what.contains("app#1"),
      msg=t.plan("multi").stringify(),
    )
    // The next pass, a new runner process, sends, reviews and writes nothing.
    t.once("idle") |> ignore
    assert_eq(t.messages(), before + 1)
    assert_eq(t.reviewers(), 0)
    assert_eq(t.export_tasks(["runner", "status"]), "")
  })
}

///|
async test "the one-problem resolution still works beside the list" {
  trial(t => {
    t.three_open("one")
    t.clock(t.due_at("one"))
    t.reply(
      merged(nothing, {
        "fact": "verified gone after install",
        "unchanged": false,
        "problem": "lost cursor",
        "resolved": true,
      }),
    )
    t.once("unchanged") |> ignore
    let rows = t.problem_rows("one")
    assert_true(
      rows.get("lost cursor") is Some(("resolved", _)),
      msg=t.plan("one").stringify(),
    )
    assert_true(
      rows.get("slow status") is Some(("open", _)),
      msg=t.plan("one").stringify(),
    )
  })
}

///|
async test "an incomplete or conflicting list of resolutions resolves nothing and is corrected" {
  let entry = (n : String, f : String) => {
    Json::object({ "problem": Json::string(n), "fact": Json::string(f) })
  }
  let bad : Array[(String, Map[String, Json])] = [
    ("a blank fact", { "resolved_problems": [entry("slow status", " ")] }),
    ("no fact", { "resolved_problems": [{ "problem": "slow status" }] }),
    ("an empty list", { "resolved_problems": [] }),
    ("not a list", { "resolved_problems": "slow status" }),
    (
      "a name twice",
      {
        "resolved_problems": [
          entry("slow status", "gone: a"),
          entry("slow status", "gone: b"),
        ],
      },
    ),
    (
      "one fact for two",
      {
        "resolved_problems": [
          entry("slow status", "gone"),
          entry("lost cursor", "gone"),
        ],
      },
    ),
    (
      "a problem no turn named",
      { "resolved_problems": [entry("slow status", "a"), entry("typo", "b")] },
    ),
    (
      "a failed attempt beside it",
      {
        "resolved_problems": [entry("slow status", "a")],
        "failed": "the install failed",
      },
    ),
    (
      "the same problem left open",
      {
        "resolved_problems": [entry("slow status", "a")],
        "problem": "slow status",
      },
    ),
  ]
  trials(bad, (t, case) => {
    let (what, fields) = case
    t.three_open("bad")
    t.clock(t.due_at("bad"))
    t.reply(merged(merged(nothing, { "unchanged": false }), fields))
    let out = t.once("rejected")
    let rows = t.problem_rows("bad")
    assert_true(
      rows.values().all(r => r.0 == "open"),
      msg=what + ": " + out.stringify() + " " + t.plan("bad").stringify(),
    )
    assert_true(
      t.plan("bad") is { "phase": "correct", .. },
      msg=what + ": " + t.plan("bad").stringify(),
    )
  })
}

///|
async test "a list resolves beside the report's own problem left open, or its own problem resolved and listed" {
  let entry = (n : String) => {
    Json::object({
      "problem": Json::string(n),
      "fact": Json::string("verified gone after install: \{n}"),
    })
  }
  let beside = async fn(t : Trial) {
    // Another problem still open beside the list.
    t.three_open("beside")
    t.clock(t.due_at("beside"))
    t.reply(
      merged(nothing, {
        "unchanged": false,
        "problem": "lost cursor",
        "resolved_problems": [entry("slow status")],
      }),
    )
    t.once("unchanged") |> ignore
    let rows = t.problem_rows("beside")
    assert_true(
      rows.get("slow status") is Some(("resolved", _)) &&
      rows.get("lost cursor") is Some(("open", _)),
      msg=t.plan("beside").stringify(),
    )
  }
  let own = async fn(t : Trial) {
    // Its own problem resolved, and listed with the others.
    t.three_open("own")
    t.clock(t.due_at("own"))
    t.reply(
      merged(nothing, {
        "unchanged": false,
        "problem": "lost cursor",
        "resolved": true,
        "resolved_problems": [entry("slow status"), entry("lost cursor")],
      }),
    )
    t.once("unchanged") |> ignore
    let rows = t.problem_rows("own")
    assert_true(
      rows.get("slow status") is Some(("resolved", _)) &&
      rows.get("lost cursor") is Some(("resolved", _)) &&
      rows.get("config rereads") is Some(("open", _)),
      msg=t.plan("own").stringify(),
    )
  }
  trials([beside, own], (t, body) => body(t))
}
