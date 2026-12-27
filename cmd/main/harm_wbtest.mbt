///|
/// An open on Moon Tractor's checkout, titled `title`, that says it lessens
/// `whose` harm.
fn lessening(title : String, whose : String?, fact : String) -> Json {
  let reply = opening(title~, fact~, next="then \{fact}")
  if reply is Object(fields) && whose is Some(w) {
    fields["tracker_lessens"] = Json::string(w)
  }
  reply
}

///|
async test "a proposed repair on Moon Tractor says whose harm it lessens and stays separate from issues already filed" {
  trial(t => {
    t.enroll("index")
    t.in_project(name="moontractor")
    let mut at = 1000000L
    let opens = async fn(title : String, whose : String?) {
      t.reply(lessening(title, whose, "looked at \{at}"))
      let answer = t.once("waiting")
      at = at + 100000L
      t.clock(at)
      guard answer is { "tracker": [write], .. } else {
        fail(answer.stringify())
      }
      write
    }
    for whose in [None, Some("nobody lost"), Some("index speed")] {
      let refused = opens("Sort one time fewer", whose)
      assert_true(
        refused is { "status": "refused", "detail": String(why), .. } &&
        why.contains("tracker_lessens"),
        msg=refused.stringify(),
      )
    }
    for
      write in [
        ("Tell each lost question", "index lost"),
        ("Tell a stopped trial at once", "index stopped_late"),
      ] {
      assert_true(opens(write.0, Some(write.1)) is { "status": "planned", .. })
    }
    assert_true(
      opens("Sort one time fewer", Some("none")) is { "status": "planned", .. },
    )
    let plan = t.export_tasks(["runner", "status"])
    assert_eq(plan_names(plan).length(), 3)
    for
      note in [
        "to a mandate: index lost.", "to a mandate: index stopped_late.", "to no mandate.",
      ] {
      assert_true(plan.contains("Lessens the harm " + note), msg=plan)
    }
    assert_true(t.runner(["harms"]) is { "filed": { "issues": 0, .. }, .. })
    // Receipts from the old writer still count in the historical totals.
    t.sql(
      "UPDATE actions SET status='done',issue=rowid,ended=prepared WHERE status='planned'",
    )
    assert_true(
      t.runner(["harms"])
      is {
        "filed": { "issues": 3, "lessen_a_harm": 2, "lessen_none": 1, .. },
        ..
      },
    )
    // Its turns are given the list, and how a repair names one.
    let prompt = @fs.read_text(t.db + ".prompt")
    assert_true(prompt.contains("tracker_lessens"), msg=prompt)
  })
}

///|
async test "a conversation is asked once in 14 days, with routine news and after 20 messages, what of Moon Tractor got in its way; its answer stays with it but for the way" {
  trial(t => {
    t.explorer("busy")
    t.in_project()
    let quiet = merged(nothing, { "await": "linked" })
    let mut at = 1000000L
    let news = async fn(k : Int32, report : Json) {
      at = at + MINUTE
      t.clock(at)
      t.stirs(k)
      t.reply(report)
      t.once("unchanged") |> ignore
      let said = t.queued("thread-a")
      said[said.length() - 1].contains("got in the way of your work lately")
    }
    t.reply(quiet)
    t.once("unchanged") |> ignore
    t.sql(
      "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,context) WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<18) SELECT 100+i,'busy',1,'j',0,'unblock',1,1,1,'waiting','{}' FROM n",
    )
    assert_false(news(1, quiet))
    assert_true(
      news(
        2,
        merged(quiet, {
          "hindered": [{ "way": "late", "what": "the trial stopped at noon" }],
        }),
      ),
    )
    assert_false(news(3, quiet))
    let harms = t.runner(["harms"]).stringify()
    assert_true(
      harms.contains("\"ways\":[\"late\"]") && !harms.contains("noon"),
      msg=harms,
    )
  })
}
