///|
/// What a turn of an exploring mandate's typed update ends with, unless it
/// is an exploration (docs/adr/0038).
let points_to_follow_up : String = "leave it as a lead; the details say how"

///|
/// How the details tell it to leave one, beside the report's command.
let asks_follow_up : String = "Before you report: if this result leaves one specific question open"

///|
/// The last turn answered: whether its typed update pointed to a follow-up,
/// and whether the details it read asked for one.
async fn Trial::asked(self : Trial) -> (Bool, Bool) {
  let read = @fs.read_text(self.db + ".prompt")
  let update = read.split("\n\n↳").next().unwrap().to_owned()
  (update.contains(points_to_follow_up), read.contains(asks_follow_up))
}

///|
/// What a cold start on main showed, the evidence the follow-up rests on.
let fallback_fact : String = "built main: a cold start fell from 3.1 s to 1.2 s, and its trace shows 14 fallback model calls per start where 1.0.0 made none"

///|
/// The follow-up the origin leaves beside its wait for the installation.
let fallback_lead : Json = {
  "question": "why a cold start on main makes 14 fallback model calls where 1.0.0 made none",
  "why": "each is a model call on every start, which the faster start hides",
  "evidence": "this turn's trace of a cold start on main: 14 fallback calls, 0 on 1.0.0",
  "value": "high",
  "cost": "low",
  "problem": "fallback calls",
}

///|
/// A report of mandate fb's that waits for tool 1.1.0's installation,
/// with `fact` and `extra` fields.
fn awaiting_install(fact : String, extra : Map[String, Json]) -> Json {
  merged(
    {
      "fact": Json::string(fact),
      "next": "verify the cache once tool 1.1.0 is installed",
      "status": "waiting",
      "await": "installed:tool>1.0.0",
    },
    extra,
  )
}

///|
/// Exploring mandate `id` under `policy`, following app#1, its first turn
/// answered at 1000000 ms waiting for tool past 1.0.0, which is at 1.0.0.
async fn Trial::install_waiter(
  self : Trial,
  id : String,
  policy~ : String = "evidence",
) -> Unit {
  self.explorer(id, policy~)
  @fs.write_text(self.db + ".tool-version", "1.0.0")
  self.reply(awaiting_install("tool 1.0.0 lacks the cache", {}))
  self.once("waiting") |> ignore
}

///|
async test "an origin that measured an improvement leaves its follow-up as a lead, which runs once while the installation is still awaited" {
  trial(t => {
    let t = t.with_tool()
    t.install_waiter("fb")
    assert_eq(t.asked(), (true, true))
    // The owner says the improvement landed; 1.1.0 is not cut. The origin,
    // continuing, measures main and leaves the follow-up its trace shows.
    t.issue(1, comments=[
      ("owner", "The cache landed on main; 1.1.0 is not cut yet"),
    ])
    t.clock(1060000L)
    t.reply(
      awaiting_install(fallback_fact, { "leads": Json::array([fallback_lead]) }),
    )
    t.once("unchanged") |> ignore
    let second = t.queued("thread-a")[1]
    assert_true(second.contains("The cache landed on main"), msg=second)
    assert_eq(t.asked(), (true, true))
    // Rated high: it is picked up 15 minutes after, once, with its why.
    t.clock(1060000L + 900000L - 1L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), 2)
    t.clock(1060000L + 900000L)
    t.reply(
      awaiting_install(
        "the fallback fires because the cache key omits the model name: with it, 0 fallback calls",
        { "problem": "fallback calls" },
      ),
    )
    t.once("unchanged") |> ignore
    // The lead's update says only the lead (docs/adr/0020); its details
    // still ask.
    assert_eq(t.asked(), (false, true))
    assert_eq(t.naming("Time to follow the lead you named"), 1)
    assert_eq(t.naming("14 fallback model calls"), 1)
    assert_eq(t.naming("which the faster start hides"), 1)
    // The installation is still awaited: four hours of nothing.
    t.quiet_until(1960000L + 900000L, 1960000L + 4L * 3600000L)
    assert_eq(t.messages(), 3)
    assert_true(
      t.plan("fb") is { "await_named": "installed:tool>1.0.0", .. },
      msg=t.plan("fb").stringify(),
    )
    // It comes: told once.
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.told_once(1960000L + 4L * 3600000L + 900000L)
    assert_eq(t.messages(), 4)
    assert_false(@fs.exists(t.db + ".effects") && t.reviewers() > 0)
  })
}

///|
async test "a settled result, a wait in next and a reworded old lead ask for nothing more, and an origin bound before reads the follow-up too" {
  trial(t => {
    let t = t.with_tool()
    t.install_waiter("quiet")
    // Bound and told the rules before this build: it still reads it.
    t.sql("UPDATE origins SET turns=7,rules=1 WHERE id='quiet'")
    t.issue(1, comments=[("owner", "Still waiting for the cut")])
    t.clock(1060000L)
    t.reply(
      awaiting_install("nothing new: main is as measured", {
        "unchanged": true,
        "next": "wait until tool 1.1.0 is installed; then run `tool --purge` and verify",
        "leads": Json::array([fallback_lead]),
      }),
    )
    t.once("unchanged") |> ignore
    let continuing = t.queued("thread-a")[1]
    assert_true(continuing.contains(points_to_follow_up), msg=continuing)
    assert_false(continuing.contains("carries mandate"), msg=continuing)
    assert_eq(t.asked(), (true, true))
    // The lead runs once; then a rewording of it, a settled result with
    // no lead and a next that only waits: nothing more, no correction.
    t.clock(1960000L)
    t.reply(
      awaiting_install("the cache key omits the model name", {
        "unchanged": true,
        "leads": Json::array([
          merged(fallback_lead, {
            "question": "why does a cold start on main make 14 fallback model calls where 1.0.0 made none",
          }),
        ]),
      }),
    )
    t.once("unchanged") |> ignore
    assert_eq(t.naming("the lead you named"), 1)
    t.quiet_until(2260000L, 1960000L + 24L * 3600000L)
    assert_eq(t.messages(), 3)
    assert_eq(t.naming("was not accepted"), 0)
    assert_eq(t.reviewers(), 0)
  })
}

///|
async test "a mandate exploring off, or not exploring, is not asked for a follow-up" {
  trial(t => {
    let t = t.with_tool()
    t.install_waiter("off", policy="off")
    assert_eq(t.asked(), (false, false))
  })
}
