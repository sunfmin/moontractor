///|
fn research(id : String) -> Array[String] {
  [
    "mandate", "create", id, "--key", "open", "--words", "Which index is faster?",
    "--outcome", "Compare lookup latency", "--scope", "Read local samples", "--criterion",
    "Measure both", "--criterion", "Check accuracy", "--next", "Run baseline",
  ]
}

///|
async test "a fresh process picks up a research mandate without a ticket" {
  with_store(db => {
    let created = answered([..research("index"), "--db", db])
    let shown = answered(["mandate", "show", "index", "--db", db])
    guard shown
      is {
        "mandate": {
          "revision": 1,
          "words": "Which index is faster?",
          "next": "Run baseline",
          "status": "ready",
          "order": "validate",
          ..
        },
        ..
      } else {
      fail(shown.stringify())
    }
    assert_true(created is { "changed": true, .. })
  })
}

///|
async fn invoke(
  exe : String,
  db : String,
  args : Array[String],
  exit~ : Int32 = 0,
) -> Json {
  let (code, out, err) = run(["--db", db, "mandate", ..args], exe~)
  assert_eq((code, err), (exit, ""), msg=out)
  let json = @json.parse(out)
  let answer : @core.Answer = @json.from_json(json)
  assert_eq(answer.exit_code().get(), exit)
  assert_eq(ToJson::to_json(answer), json)
  json
}

///|
fn create() -> Array[String] {
  research("index")[1:].to_owned()
}

///|
fn action(verb : String, revision : Int32, key : String) -> Array[String] {
  [verb, "index", "--revision", revision.to_string(), "--key", key]
}

///|
fn measured(revision~ : Int32 = 1) -> Array[String] {
  [
    ..action("report", revision, "sample"),
    "--fact",
    "B is faster on sample A",
    "--check",
    "1",
    "--validation",
    "measurement",
    "--reference",
    "times.csv",
    "--before",
    "3.2",
    "--after",
    "2",
    "--resources",
    "4 MiB",
    "--quality",
    "same recall",
    "--unknowns",
    "larger samples",
    "--failed",
    "Cold runs varied due to caching",
    "--hypothesis",
    "B uses less memory",
    "--status",
    "waiting",
    "--next",
    "New sample arrives",
  ]
}

///|
async test "a retry never appends twice and a dry run consumes no key or change" {
  with_no_store(db => {
    let exe = binary()
    let preview = invoke(exe, db, [..create(), "--dry-run"])
    assert_true(
      invoke(exe, db, ["list"]) is { "mandates": [], "cursor": "0", .. },
    )
    assert_eq(invoke(exe, db, create()), preview)
    assert_true(invoke(exe, db, create()) is { "changed": false, .. })
    invoke(exe, db, [..create(), "--notify-only"], exit=20) |> ignore
    let written = invoke(exe, db, measured())
    assert_true(
      written
      is {
        "mandate": {
          "status": "waiting",
          "missing": ["Check accuracy"],
          "findings": {
            "before_seconds": 3.2,
            "after_seconds": 2,
            "resources": "4 MiB",
            "quality": "same recall",
            "unknowns": "larger samples",
            "failed": "Cold runs varied due to caching",
            "hypothesis": "B uses less memory",
            ..
          },
          ..
        },
        ..
      },
      msg=written.stringify(),
    )
    assert_true(invoke(exe, db, measured()) is { "changed": false, .. })
    assert_true(
      invoke(exe, db, ["history", "index", "--since", "1"])
      is { "history": [{ "stale": false, .. }], "after": 2, "cursor": "2", .. },
    )
  })
}

///|
async test "steering invalidates evidence and stale reports only enter history" {
  with_store(db => {
    let exe = binary()
    invoke(exe, db, create()) |> ignore
    invoke(exe, db, measured()) |> ignore
    let steer = [
      ..action("steer", 2, "change"),
      "--words",
      "Only notify on new samples",
      "--outcome",
      "Report arrivals",
      "--scope",
      "Observe",
      "--priority",
      "high",
      "--notify-only",
      "--criterion",
      "Observe a new sample",
      "--next",
      "Read directory",
    ]
    invoke(exe, db, steer) |> ignore
    let old = [
      ..action("report", 2, "late"),
      "--fact",
      "A is faster",
      "--check",
      "1",
      "--validation",
      "test",
      "--reference",
      "late.log",
      "--next",
      "Build A",
    ]
    let late = invoke(exe, db, old)
    assert_true(
      late
      is {
        "stale": true,
        "mandate": {
          "revision": 3,
          "words": "Which index is faster?",
          "direction": "Only notify on new samples",
          "order": "notify-only",
          "priority": "high",
          "next": "Read directory",
          "evidence": [],
          ..
        },
        ..
      },
    )
    assert_true(invoke(exe, db, old) is { "stale": true, "changed": false, .. })
    invoke(exe, db, action("finish", 2, "stale"), exit=20) |> ignore
    invoke(exe, db, action("finish", 3, "close"), exit=21) |> ignore
    assert_true(
      invoke(exe, db, ["history", "index", "--since", "3"])
      is {
        "history": [
          { "stale": true, "request": { "reference": "late.log", .. }, .. },
        ],
        ..
      },
    )
    assert_true(
      invoke(exe, db, ["list"])
      is { "mandates": [{ "revision": 3, "status": "ready", .. }], .. },
    )
  })
}

///|
async test "two writers can never pause and stop the same revision" {
  with_store(db => {
    let exe = binary()
    invoke(exe, db, create()) |> ignore
    let exits = []
    @async.with_task_group(group => {
      for op in ["pause", "stop"] {
        group.spawn_bg(() => {
          let (code, _, _) = run(
            ["--db", db, "mandate", ..action(op, 1, op)],
            exe~,
          )
          exits.push(code)
        })
      }
    })
    exits.sort()
    assert_eq(exits, [0, 20])
    assert_true(
      invoke(exe, db, ["history", "index"])
      is { "history": [_, _], "after": 2, .. },
    )
  })
}

///|
async test "pause and resume preserve the blocker and stop makes no success claim" {
  with_store(db => {
    let exe = binary()
    invoke(exe, db, create()) |> ignore
    let blocked = [
      ..action("report", 1, "issue"),
      "--fact",
      "Ticket closed",
      "--status",
      "blocked",
      "--next",
      "Need read access",
    ]
    invoke(exe, db, blocked) |> ignore
    assert_true(
      invoke(exe, db, action("pause", 2, "hold"))
      is { "mandate": { "status": "paused", .. }, .. },
    )
    invoke(exe, db, action("finish", 3, "done"), exit=21) |> ignore
    assert_true(
      invoke(exe, db, action("resume", 3, "continue"))
      is {
        "mandate": { "status": "blocked", "next": "Need read access", .. },
        ..
      },
    )
    assert_true(
      invoke(exe, db, action("stop", 4, "end"))
      is { "mandate": { "status": "stopped", "rounds": 0, .. }, .. },
    )
    invoke(exe, db, action("resume", 5, "restart"), exit=20) |> ignore
  })
}

///|
async test "every criterion needs evidence and ongoing success starts another round" {
  let exe = binary()
  for mode in ["finite", "ongoing"] {
    with_store(db => {
      invoke(exe, db, [..create(), "--mode", mode]) |> ignore
      let ticket = [
        ..action("report", 1, "ticket"),
        "--fact",
        "Ticket closed",
        "--next",
        "Check outcome",
        "--reference",
        "status",
      ]
      invoke(
        exe,
        db,
        [..ticket, "--check", "1", "--validation", "ticket"],
        exit=2,
      )
      |> ignore
      invoke(exe, db, [..ticket, "--before", "1"], exit=2) |> ignore
      invoke(exe, db, [..ticket, "--before=-1", "--after", "2"], exit=2)
      |> ignore
      invoke(exe, db, ticket) |> ignore
      invoke(exe, db, action("finish", 2, "done"), exit=21) |> ignore
      invoke(exe, db, measured(revision=2)) |> ignore
      invoke(exe, db, action("finish", 3, "done"), exit=21) |> ignore
      let accuracy = [
        ..action("report", 3, "accuracy"),
        "--check",
        "2",
        "--validation",
        "test",
        "--fact",
        "Recall matched",
        "--next",
        "Test larger inputs",
      ]
      invoke(exe, db, accuracy, exit=2) |> ignore
      invoke(exe, db, [..accuracy, "--reference", "accuracy.log"]) |> ignore
      let result = invoke(exe, db, action("finish", 4, "done"))
      if mode == "finite" {
        assert_true(
          result
          is {
            "mandate": {
              "status": "completed",
              "findings": {
                "failed": "Cold runs varied due to caching",
                "hypothesis": "B uses less memory",
                ..
              },
              "evidence": [_, _],
              "missing": [],
              "rounds": 1,
              ..
            },
            ..
          },
        )
      } else {
        assert_true(
          result
          is {
            "mandate": { "status": "ready", "evidence": [], "rounds": 1, .. },
            ..
          },
        )
        invoke(exe, db, action("finish", 5, "again"), exit=21) |> ignore
      }
    })
  }
}

///|
async test "a time box expires unfinished even if no agent was watching" {
  with_store(db => {
    let exe = binary()
    let box = [..create(), "--mode", "time-boxed"]
    invoke(exe, db, box, exit=2) |> ignore
    invoke(exe, db, [..box, "--deadline", "1"]) |> ignore
    assert_true(
      invoke(exe, db, ["show", "index"])
      is {
        "mandate": {
          "status": "expired",
          "rounds": 0,
          "missing": ["Measure both", "Check accuracy"],
          ..
        },
        ..
      },
    )
    invoke(exe, db, action("finish", 1, "late"), exit=20) |> ignore
  })
}

///|
async test "steer preserves omitted constraints and requires explicit relaxation even on retry" {
  with_store(db => {
    let exe = binary()
    invoke(
      exe,
      db,
      [
        ..create(),
        "--notify-only",
        "--priority",
        "high",
        "--mode",
        "time-boxed",
        "--deadline",
        "4102444800",
      ],
    )
    |> ignore
    let direction = [
      "--words", "Reply in Chinese, everything else unchanged", "--outcome", "Compare lookup latency",
      "--scope", "Read local samples", "--criterion", "Measure both", "--criterion",
      "Check accuracy", "--next", "Run baseline",
    ]
    let partial = [..action("steer", 1, "language"), ..direction]
    let kept = invoke(exe, db, partial)
    assert_true(
      kept
      is {
        "mandate": {
          "order": "notify-only",
          "priority": "high",
          "mode": "time-boxed",
          "deadline": "4102444800",
          "revision": 2,
          ..
        },
        ..
      },
      msg=kept.stringify(),
    )
    assert_true(invoke(exe, db, partial) is { "changed": false, .. })
    let replace = [
      ..action("steer", 2, "replace"),
      ..direction,
      "--allow-validation",
      "--priority",
      "normal",
      "--mode",
      "finite",
      "--clear-deadline",
    ]
    invoke(exe, db, [..replace, "--notify-only"], exit=2) |> ignore
    invoke(exe, db, [..replace, "--deadline", "4102444800"], exit=2) |> ignore
    invoke(
      exe,
      db,
      [..action("steer", 2, "unsafe"), ..direction, "--clear-deadline"],
      exit=2,
    )
    |> ignore
    let relaxed = invoke(exe, db, replace)
    guard relaxed is { "mandate": Object(fields), .. } else {
      fail("missing mandate")
    }
    assert_eq(fields.get("deadline"), None)
    assert_true(
      relaxed
      is {
        "mandate": {
          "order": "validate",
          "priority": "normal",
          "mode": "finite",
          "revision": 3,
          ..
        },
        ..
      },
    )
    assert_true(invoke(exe, db, replace) is { "changed": false, .. })
    assert_true(
      invoke(exe, db, partial)
      is { "changed": false, "mandate": { "revision": 3, .. }, .. },
    )
    invoke(exe, db, [..partial, "--allow-validation"], exit=20) |> ignore
    assert_true(
      invoke(exe, db, ["history", "index"]) is { "history": [_, _, _], .. },
    )
  })
}
