///|
/// What a round's report gives beside its fact, and the step it names.
priv struct Round {
  next : String
  more : Map[String, Json]
}

///|
let install_step : String = "装上新版后验证"

///|
/// A round whose report gives `more`, its next step the one before's.
fn round(more : Map[String, Json], next~ : String = install_step) -> Round {
  { next, more, }
}

///|
/// Ongoing mandate `ship` follows a goal of two working issues of `fixes`
/// and waits for a tool newer than the 1.0.0 installed.
async fn Trial::two_followed(self : Trial) -> Trial {
  let t = self.with_tool()
  @fs.write_text(t.db + ".tool-version", "1.0.0")
  for n in 1..<=2 {
    t.seed(n, "Work number \{n}", status="working")
  }
  t.goal_of(0, [("fixes#1", "under_way"), ("fixes#2", "under_way")])
  t.explorer("ship", follow=false)
  t.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
  |> ignore
  t.briefing(["tick"]) |> ignore
  t.reports(0, round({}))
  t.once("waiting") |> ignore
  t
}

///|
/// The conversation answers the turn of round `k` with `r`, still waiting
/// for the installation, its fact its own.
async fn Trial::reports(self : Trial, k : Int32, r : Round) -> Unit {
  self.reply(
    merged(
      {
        "fact": "round \{k}: tool 1.0.0 is still installed",
        "next": Json::string(r.next),
        "status": "waiting",
        "await": "installed:tool>1.0.0",
      },
      r.more,
    ),
  )
}

///|
/// The owner writes one new request on issue `n`, read by one tick.
async fn Trial::owner_adds(self : Trial, n : Int32, k : Int32) -> Unit {
  self.owner_says(n, "REQ0\{k}")
  self.repair_moves(n, "working", "k\{k}")
  self.briefing(["tick"]) |> ignore
}

///|
/// One pass that delivers and applies the turn due, whatever its outcome.
async fn Trial::round_turn(self : Trial) -> Unit {
  let out = self.pass()
  guard out
    is { "runner": "delivered", "turn": Number(n, ..), "id": String(id), .. } else {
    fail(out.stringify())
  }
  self.answer_turn(id.to_string(), n.to_int())
  self.pass() |> ignore
}

///|
/// Rounds `from` on, one new request on the first issue each.
async fn Trial::rounds(self : Trial, from : Int32, rs : Array[Round]) -> Unit {
  for i, r in rs {
    self.owner_adds(1, from + i)
    self.reports(from + i, r)
    self.round_turn()
  }
  let plan = self.plan("ship")
  assert_true(
    plan is { "await_named": "installed:tool>1.0.0", .. },
    msg=plan.stringify(),
  )
}

///|
/// Answer the stall lead when there is one: how many were ever told. A
/// further pass is idle.
async fn Trial::stall_leads(self : Trial) -> Int32 {
  self.reports(90, round({ "handled": [] }))
  let told = self.messages()
  if self.pass() is { "runner": "delivered", "turn": Number(n, ..), .. } {
    self.answer_turn("ship", n.to_int())
    self.pass() |> ignore
    assert_eq(self.messages(), told + 1)
  }
  self.once("idle") |> ignore
  self.naming("叫醒却没有进展")
}

///|
async test "three requests in a row under one unchanged wait: settling any by name ends the stall streak, and an empty list, another issue, no list or a bare 。 does not" {
  @async.with_task_group(group => {
    let mine : Map[String, Json] = { "handled": ["fixes#1"] }
    let none : Map[String, Json] = { "handled": [] }
    let other : Map[String, Json] = { "handled": ["fixes#2"] }
    let same = merged_map(mine, "unchanged", true)
    let failed = merged_map(mine, "failed", "the probe failed")
    let dotted = install_step + "。"
    // The rounds, the stall leads they give and the requests left open.
    // One lead after three kinds of stall says none of them ended the streak.
    let cases = [
      ([round(mine), round(mine), round(mine)], 0, 0),
      ([round(none), round(mine), round(none)], 0, 1),
      ([round(other), round({}), round(same)], 1, 0),
      ([round(none), round(none, next=dotted), round(failed)], 1, 0),
      ([round(none), round(none, next="先查日志"), round(none)], 0, 3),
    ]
    let given = Array::make(cases.length(), -1)
    // The Rex calls each made, by whether it gave a lead.
    let calls : Array[Array[Int32]] = [[], []]
    let applied = Ref(0)
    for i, c in cases {
      let (rounds, _, left) = c
      group.spawn_bg(() => {
        trial(t => {
          let t = t.two_followed()
          let before = t.messages()
          t.rounds(1, rounds)
          let leads = t.stall_leads()
          given[i] = leads
          calls[leads].push(t.rex_lines().length())
          if leads == 1 {
            // Counted by what woke them, not by the installation awaited.
            assert_eq(t.stalled_by().map(s => s.0), ["linked"])
          }
          assert_eq(t.messages(), before + 3 + leads)
          assert_eq(t.open_requests().length(), left)
          for k in 1..<=3 {
            assert_eq(t.naming("REQ0\{k}"), 1)
          }
          // Three that truly move nothing after it are one episode's lead.
          if i == 0 {
            t.rounds(4, [round(none), round(none), round(none)])
            assert_eq(t.stall_leads(), 1)
          }
          // The installation is told once, after a lead or none.
          if i is (0 | 2) {
            @fs.write_text(t.db + ".tool-version", "1.1.0")
            t.clock(5100000L)
            let told = t.messages()
            t.reports(91, round({ "await": "linked", "handled": [] }))
            t.round_turn()
            t.once("idle") |> ignore
            assert_eq(t.messages(), told + 1)
          }
          assert_false(@fs.exists(t.db + ".launches"))
          applied.val += 1
          // Every case ran: what each gave, at once.
          if applied.val == cases.length() {
            assert_eq(given, cases.map(c => c.1))
            assert_true(
              calls[0].iter().all(n => calls[1].iter().all(m => n < m)),
              msg=ToJson::to_json(calls).stringify(),
            )
          }
        })
      })
    }
  })
}

///|
/// `base` with `key` set to `value`.
fn merged_map(
  base : Map[String, Json],
  key : String,
  value : Json,
) -> Map[String, Json] {
  let out = base.copy()
  out[key] = value
  out
}

///|
async test "a report naming an issue whose only request came after its turn was prepared settles none and keeps the stall streak, its step's wording kept" {
  trial(t => {
    let t = t.two_followed()
    t.owner_adds(2, 1)
    guard t.once("delivered") is { "turn": Number(n, ..), .. } else {
      fail("nothing delivered")
    }
    t.owner_adds(1, 2)
    t.reports(1, round({ "handled": ["fixes#1"] }, next=install_step + "。"))
    t.answer_turn("ship", n.to_int())
    t.pass() |> ignore
    assert_eq(t.open_requests().length(), 2)
    assert_true(
      t.briefing(["show", "ship"]).stringify().contains(install_step + "。"),
    )
    // The later one wakes its own turn.
    t.reports(2, round({ "handled": [] }))
    t.round_turn()
    t.rounds(3, [round({ "handled": [] })])
    assert_eq(t.stall_leads(), 1)
    assert_eq(t.open_requests().length(), 3)
  })
}
