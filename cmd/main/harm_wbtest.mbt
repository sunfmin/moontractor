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
async test "an issue on Moon Tractor itself says whose harm it lessens, or none, and one that lessens none waits behind those still open that do" {
  trial(t => {
    t.in_project(name="moontractor")
    t.enroll("index")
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
      assert_true(opens(write.0, Some(write.1)) is { "status": "done", .. })
    }
    @fs.write_text(t.db + ".moontractor.2.status", "closed")
    assert_true(
      opens("Sort one time fewer", Some("none")) is { "status": "done", .. },
    )
    let adds = @fs.read_text(t.db + ".tracker")
      .split("\n")
      .filter(l => l.has_prefix("issue add"))
      .map(l => l.to_owned())
      .collect()
    assert_eq(adds.length(), 3)
    assert_false(adds[1].contains("--blocked-by"), msg=adds[1])
    assert_true(
      adds[2].contains("--blocked-by 1 --why ") &&
      adds[2].contains("--apart sooner: ") &&
      !adds[2].contains("--blocked-by 2"),
      msg=adds[2],
    )
    let body = @fs.read_text(t.db + ".moontractor.1.body")
    assert_true(
      body.contains("Lessens the harm to a mandate: index lost."),
      msg=body,
    )
    assert_true(
      t.runner(["harms"])
      is {
        "filed": { "issues": 3, "lessen_a_harm": 2, "lessen_none": 1, .. },
        ..
      },
    )
    // Its turns are given the list, and how an issue names one.
    let prompt = @fs.read_text(t.db + ".prompt")
    assert_true(prompt.contains("tracker_lessens"), msg=prompt)
  })
}

///|
async test "a conversation is asked once in 14 days, with routine news and after 20 messages, what of Moon Tractor got in its way; its answer stays with it but for the way" {
  trial(t => {
    t.explorer("busy")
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
