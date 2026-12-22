///|
/// What only a proactive mandate's rules say (docs/adr/0071).
let architecture_direction : String = "edits to the same rule in several places"

///|
/// A lead a report leaves: one export rule kept in three places.
fn rounding(
  value : String,
  evidence~ : String = "csv, json and pdf each round half up; adding JPY edits all three",
) -> Json {
  {
    "question": "give the export rounding rule one home",
    "kind": "architecture",
    "problem": "rounding rule",
    "why": "a new currency is three edits, and one missed goes unseen",
    "evidence": Json::string(evidence),
    "verify": "add a currency in one place and run the three export tests",
    "value": Json::string(value),
    "cost": "low",
  }
}

///|
async test "a proactive mandate's next turn holds the architecture direction, bound long before or new, in two projects, its origin never bound again; evidence-only and off get none" {
  trial(t => {
    t.reply(nothing)
    for
      id, policy in {
        "export": "proactive",
        "site": "proactive",
        "narrow": "evidence",
        "quiet": "off",
      } {
      t.explorer(id, follow=false, policy~)
      // Bound, and told the rules, by an earlier build.
      if id == "export" {
        t.sql("UPDATE origins SET turns=7,rules=1 WHERE id='export'")
      }
      let bound = t.rows("SELECT serial,bound FROM origins WHERE id='\{id}'")
      t.once("unchanged") |> ignore
      assert_eq(
        t.last_prompt().contains(architecture_direction),
        policy == "proactive",
        msg=id,
      )
      assert_eq(
        t.rows("SELECT serial,bound FROM origins WHERE id='\{id}'"),
        bound,
      )
      t.runner(["disable", id]) |> ignore
    }
  })
}

///|
async test "an ordinary architecture lead goes with the step that works on its problem, in one message, and else asks nothing" {
  trials([true, false], (t, related) => {
    t.explorer("app", follow=false)
    t.reply(
      merged(nothing, {
        "unchanged": false,
        "await": if related {
          Json::null()
        } else {
          "owner"
        },
        "status": if related {
          "ready"
        } else {
          "waiting"
        },
        "next": "add JPY to the rounding rule of the exports",
        "leads": [rounding("ordinary"), rounding("ordinary")],
      }),
    )
    t.once(if related { "progress" } else { "waiting" }) |> ignore
    if related {
      let turn = t.sends()
      let details = t.turn("app", turn)
      assert_true(
        details
        is {
          "together": {
            "questions": [{ "verify": String(_), "evidence": String(_), .. }],
            ..
          },
          ..
        },
        msg=details.stringify(),
      )
      t.reply(merged(nothing, { "await": "owner" }))
      t.answer_turn("app", turn)
      t.once("unchanged") |> ignore
    }
    t.quiet_until(1000000L + HOUR, 1000000L + 8L * HOUR)
    assert_eq(t.messages(), if related { 2 } else { 1 })
  })
}

///|
async test "a high architecture lead is asked alone once, when its block is free and nothing else is queued, with its cost, evidence and check; again only on fresh evidence, and the installation awaited is told once" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("app", state="working")
    let wait = (leads : Array[Json]) => {
      merged(nothing, {
        "await": "installed:tool>1.0.0",
        "leads": Json::array(leads),
      })
    }
    // The owner asks for a look, whose answer leaves both leads.
    @fs.write_text(t.db + ".rex-state.block:a", "idle")
    t.runner(["explore", "app"]) |> ignore
    t.clock(t.due_at("app"))
    t.reply(
      wait([
        rounding("high"),
        { "question": "whether a cold start is slow", "value": "ordinary" },
      ]),
    )
    t.once("unchanged") |> ignore
    // Rated lower, the other question still goes first.
    t.clock(t.due_at("app"))
    t.reply(wait([]))
    t.once("unchanged") |> ignore
    assert_eq(t.naming("cold start is slow"), 1)
    assert_eq(t.naming("rounding rule"), 0)
    @fs.write_text(t.db + ".rex-state.block:a", "working")
    t.clock(t.due_at("app"))
    t.once("deferred") |> ignore
    assert_eq(t.naming("rounding rule"), 0)
    @fs.write_text(t.db + ".rex-state.block:a", "idle")
    t.clock(t.due_at("app"))
    // The same lead again, reworded evidence and all, asks nothing more.
    t.reply(
      wait([
        rounding(
          "high",
          evidence="adding JPY edits all three: csv, json and pdf each round half up",
        ),
      ]),
    )
    t.once("unchanged") |> ignore
    let asked = t.queued("thread-a").last().unwrap()
    for part in ["one home", "three edits", "adding JPY edits", "in one place"] {
      assert_true(asked.contains(part), msg=asked)
    }
    let told = t.messages()
    t.quiet_until(1000000L + 4L * HOUR, 1000000L + 12L * HOUR)
    assert_eq(t.messages(), told)
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.clock(1000000L + 13L * HOUR)
    t.reply(
      merged(nothing, {
        "await": "owner",
        "leads": [
          rounding("high", evidence="invoice 12 was off by one yen in the pdf"),
        ],
      }),
    )
    t.once("unchanged") |> ignore
    assert_eq(t.naming("This host now has tool"), 1)
    t.clock(t.due_at("app"))
    t.reply(merged(nothing, { "await": "owner" }))
    t.once("unchanged") |> ignore
    assert_eq(t.naming("off by one yen"), 1)
    t.quiet_until(1000000L + 20L * HOUR, 1000000L + 22L * HOUR)
    assert_eq(t.messages(), told + 2)
  })
}

///|
async test "an architecture follow-up is filed only under a live grant and never twice; its kind grants nothing, and one that waits for the owner's decision writes nothing" {
  trials(["granted", "none", "revoked", "duplicate", "owner"], (t, case) => {
    t.seed(
      1,
      if case == "duplicate" {
        "Give the export rounding rule one home"
      } else {
        "Old work"
      },
    )
    t.explorer("app", follow=false, policy="proactive")
    if case != "none" {
      t.runner(["grant", "app", "--checkout", "fixes", "--revision", "1"])
      |> ignore
    }
    if case == "revoked" {
      t.runner(["revoke", "app"]) |> ignore
    }
    t.reply(
      if case == "owner" {
        {
          "fact": "one home for the rule changes the csv others parse",
          "next": "wait for the decision on the csv",
          "status": "waiting",
          "await": "owner",
          "leads": [rounding("ordinary")],
        }
      } else {
        merged(opening(title="Give the export rounding rule one home"), {
          "leads": [rounding("ordinary")],
        })
      },
    )
    t.once("waiting") |> ignore
    assert_eq(
      t.effects(),
      if case == "granted" {
        "added 2\n"
      } else {
        ""
      },
      msg=case,
    )
  })
}
