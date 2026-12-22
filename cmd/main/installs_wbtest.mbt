///|
/// The next step every report of an installation repeats, by design.
let verify_each : String = "verify each release as it is installed"

///|
/// What the report of the `k`th installation, `version`, gives beside its
/// next step and wait; `raised` when its await is past that version.
priv struct Verdict {
  raised : Bool
  says : (Int32, String) -> Map[String, Json]
}

///|
/// The size and checksum of the `k`th build, no two the same.
fn sized(k : Int32, version : String) -> String {
  "tool \{version} is installed: \{5183104 + k} bytes, cksum \{2833190481L + k.to_int64() * 7919L}"
}

///|
/// Proactive mandate `ship`, as enabling leaves it, with check 1 proven
/// when `proven`, waits for a tool past the 1.0.0 installed: `>` it, or
/// with `least` `>=` the next.
async fn Trial::releases(self : Trial, least : Bool, proven : Bool) -> Trial {
  let t = self.with_tool()
  t.explorer("ship", follow=false, policy="proactive")
  @fs.write_text(t.db + ".tool-version", "1.0.0")
  t.reply(
    merged(
      {
        "fact": "tool 1.0.0 is installed: 5183104 bytes",
        "next": Json::string(verify_each),
        "status": "waiting",
        "await": Json::string(past(0, least)),
      },
      if proven {
        { "check": 1, "validation": "measurement", "reference": "runs/0" }
      } else {
        {}
      },
    ),
  )
  t.once("waiting") |> ignore
  t
}

///|
/// The await of a version past `1.k.0`.
fn past(k : Int32, least : Bool) -> String {
  if least {
    "installed:tool>=1.\{k}.1"
  } else {
    "installed:tool>1.\{k}.0"
  }
}

///|
/// Installation `k`, `1.k.0`, a minute after the last, told once and
/// answered by `v`; the outcome its report was given.
async fn Trial::installs(
  self : Trial,
  k : Int32,
  least : Bool,
  v : Verdict,
) -> String {
  let version = "1.\{k}.0"
  self.probed(k.to_int64(), version)
  self.reply(
    merged(
      {
        "next": Json::string(verify_each),
        "status": "waiting",
        "await": Json::string(past(if v.raised { k } else { 0 }, least)),
      },
      (v.says)(k, version),
    ),
  )
  let told = self.messages()
  guard self.pass() is { "runner": "delivered", "turn": Number(turn, ..), .. } else {
    fail("\{version} woke no one: \{self.plan("ship").stringify()}")
  }
  assert_eq(self.messages(), told + 1)
  assert_eq(self.naming("This host now has tool \{version}"), 1)
  self.answer_turn("ship", turn.to_int())
  self.pass() |> ignore
  self.outcome(turn.to_int())
}

///|
/// The stalls counted, by the evidence that woke them.
async fn Trial::stalled_by(self : Trial) -> Array[(String, Json)] {
  self
  .signals("ship", "stalled")
  .filter_map(s => {
    if s is { "key": String(k), "samples": samples, .. } {
      Some((k, samples))
    } else {
      None
    }
  })
}

///|
async test "three installations verified under one unchanged next step stall nothing when each is measured anew or renews its check; no result, the same one or a report's own word of none is one stall, told once" {
  let nothing_new = (_, _) => {
    let out : Map[String, Json] = { "fact": "installed, nothing measured" }
    out
  }
  let measured = (k, version) => {
    let out : Map[String, Json] = { "fact": Json::string(sized(k, version)) }
    out
  }
  let checked = (k : Int32, reference : String) => {
    let out : Map[String, Json] = {
      "fact": "check round \{k} passed",
      "check": 1,
      "validation": "measurement",
      "reference": Json::string(reference),
    }
    out
  }
  let also = (key : String, value : Json) => {
    (k, version) => merged_map(measured(k, version), key, value)
  }
  let raised = says => { raised: true, says, }
  // What is said, by `>=` or `>`, with check 1 proven before or not, and
  // the stall leads three installations of it give.
  let cases = [
    (raised(measured), false, false, 0),
    (raised(measured), true, false, 0),
    (raised((k, _) => checked(k, "runs/\{k}")), false, true, 0),
    (raised((k, _) => checked(k, "runs/\{k}")), true, true, 0),
    (raised(nothing_new), false, false, 1),
    (raised(nothing_new), true, false, 1),
    ({ raised: false, says: nothing_new, }, false, false, 1),
    // Other words, each naming its version, measure nothing.
    (
      raised((k, version) => {
        "fact": "tool \{version} is installed (look \{k}, 14:0\{k}, #\{137 + k}): no result",
      }),
      false,
      false,
      1,
    ),
    // One result, told of every version.
    (
      raised((_, version) => {
        "fact": "tool \{version} is installed: 5183104 bytes",
      }),
      false,
      false,
      1,
    ),
    (raised((k, _) => checked(k, "runs/0")), false, true, 1),
    (raised(also("unchanged", true)), false, false, 1),
    (raised(also("failed", "the probe failed")), false, false, 1),
    // Measured, but the wait it leaves is the one already met.
    ({ raised: false, says: measured, }, false, false, 1),
  ]
  @async.with_task_group(group => {
    let given = Array::make(cases.length(), -1)
    // The Rex calls and version probes each made, by its stall leads.
    let calls : Array[Array[(Int32, Int32)]] = [[], []]
    let applied = Ref(0)
    for i, c in cases {
      let (verdict, least, proven, stalls) = c
      group.spawn_bg(() => {
        trial(t => {
          let t = t.releases(least, proven)
          t.rex_lines() |> ignore
          t.tool_calls() |> ignore
          let outcomes = []
          for k in 1..<=3 {
            outcomes.push(t.installs(k, least, verdict))
          }
          let samples = t.stalled_by()
          let before = t.messages()
          t.reply(
            merged(nothing, {
              "next": Json::string(verify_each),
              "await": Json::string(past(3, least)),
            }),
          )
          if t.pass() is { "runner": "delivered", "turn": Number(n, ..), .. } {
            t.answer_turn("ship", n.to_int())
            t.pass() |> ignore
          }
          t.once("idle") |> ignore
          given[i] = t.naming("a lead the runner measured")
          assert_eq(t.messages(), before + given[i])
          calls[stalls].push(
            (t.rex_lines().length(), t.tool_calls().get("tool").unwrap_or(0)),
          )
          if stalls == 1 {
            assert_eq(samples, [("installed:tool", [1, 1, 1])], msg="case \{i}")
            assert_eq(t.naming("woken by new evidence (installed:tool)"), 1)
          } else {
            assert_eq(samples, [], msg="case \{i}")
            assert_eq(outcomes, ["waiting", "waiting", "waiting"])
          }
          // The wait kept is met by the fourth build, told once.
          t.installs(4, least, raised(measured)) |> ignore
          t.once("idle") |> ignore
          applied.val += 1
          if applied.val == cases.length() {
            assert_eq(given, cases.map(c => c.3))
            println("CALLS \{ToJson::to_json(calls).stringify()}")
            assert_true(
              calls[0].iter().all(n => calls[1].iter().all(m => n.0 < m.0)),
              msg=ToJson::to_json(calls).stringify(),
            )
          }
        })
      })
    }
  })
}

///|
async test "a new result ends the count of stalls, and results already told, given again in turn, are three stalls and one lead" {
  trial(t => {
    let t = t.releases(false, false)
    let idle = {
      raised: true,
      says: (_, _) => { "fact": "installed, nothing measured" },
    }
    let run = (name : String) => {
      raised: true,
      says: (k, _) => {
        "fact": "check round \{k} passed",
        "check": 1,
        "validation": "test",
        "reference": Json::string(name),
      },
    }
    for
      i, v in [
        idle,
        idle,
        run("runs/a"),
        run("runs/b"),
        run("runs/a"),
        run("runs/b"),
      ] {
      t.installs(i + 1, false, v) |> ignore
      t.once("idle") |> ignore
    }
    assert_eq(t.stalled_by(), [("installed:tool", [1, 1, 0, 0, 1, 1])])
    assert_eq(t.naming("a lead the runner measured"), 0)
    t.installs(7, false, run("runs/a")) |> ignore
    t.reply(merged(nothing, { "await": Json::string(past(7, false)) }))
    t.once("unchanged") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.naming("a lead the runner measured"), 1)
  })
}
