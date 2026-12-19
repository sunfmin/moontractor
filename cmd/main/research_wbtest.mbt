///|
/// The concrete case research starts from: installed 0.1.20's action bench
/// delivered 6 messages, 3 of them routine progress.
let noisy : Json = {
  "fact": "action-bench delivered 6 messages, 3 of them routine progress",
  "next": "run the cross-client check once client B is here",
  "status": "waiting",
  "await": "owner",
  "problem": "routine alerts",
}

///|
/// Ongoing mandate `id`, proactive, its research set `research`, whose
/// first turn named the open problem "routine alerts" and waits for the
/// owner: answers when the question its evidence grounds is due.
async fn Trial::researcher(
  self : Trial,
  id : String,
  research~ : String,
) -> Int64 {
  self.explorer(id, follow=false, policy="proactive")
  self.runner(["explore", id, "--research", research]) |> ignore
  self.reply(noisy)
  self.once("waiting") |> ignore
  self.due_at(id)
}

///|
/// A controlled search and read fixture, standing in for the origin's own
/// public tools: four recorded sources on grouping alerts. Each search is
/// captured in `.searches`, each read in `.reads`; nothing leaves the host.
let corpus : Array[Json] = [
  {
    "url": "https://example.org/alerting/grouping",
    "published": "v0.27, 2024-03",
    "claim": "Alerts of one kind arriving within a wait window are grouped into one notification, so a burst pages once.",
    "bearing": "supports",
    "basis": "documented",
    "terms": "alert grouping burst notification",
  },
  {
    "url": "https://example.org/email/daily-digest",
    "published": "2023-11",
    "claim": "A daily digest batches every notification into one email a day.",
    "bearing": "incompatible",
    "basis": "inferred",
    "terms": "notification batching digest",
  },
  {
    "url": "https://example.org/postmortems/grouping-hid-a-page",
    "published": "2025-06-02",
    "claim": "Grouping held a page that needed action behind routine alerts for 9 minutes; the fix never groups an alert that asks for action.",
    "bearing": "contradicts",
    "basis": "documented",
    "terms": "alert grouping burst action",
  },
  {
    "url": "https://example.org/chat/group-threads",
    "published": "2024-01",
    "claim": "Group chats thread replies under the first message.",
    "bearing": "irrelevant",
    "basis": "documented",
    "terms": "group notification",
  },
]

///|
/// The fixture's search: every recorded source sharing a word with `query`,
/// the query captured as the origin would send it.
async fn Trial::search(self : Trial, query : String) -> Array[Json] {
  @fs.write_text(self.db + ".searches", query + "\n", append=true)
  let words = query.split(" ").map(w => w.to_owned()).collect()
  corpus.filter(s => {
    match s {
      { "terms": String(t), .. } =>
        t.split(" ").any(w => words.contains(w.to_owned()))
      _ => false
    }
  })
}

///|
/// What the fixture captured, a line each, in `file` (searches or reads).
async fn Trial::captured(self : Trial, file : String) -> Array[String] {
  let path = self.db + "." + file
  if !@fs.exists(path) {
    return []
  }
  @fs.read_text(path)
  .split("\n")
  .filter(l => l != "")
  .map(l => l.to_owned())
  .collect()
}

///|
/// What the origin found: each source the queries return, read once, as a
/// report's research lists it.
async fn Trial::researched(self : Trial, queries : Array[String]) -> Json {
  let found : Array[Json] = []
  for q in queries {
    for s in self.search(q) {
      if !found.contains(s) {
        found.push(s)
      }
    }
  }
  let cited : Array[Json] = []
  for s in found {
    guard s is Object(fields) else { continue }
    let source : Map[String, Json] = Map([])
    for k, v in fields {
      if k != "terms" {
        source[k] = v
      }
    }
    if fields.get("url") is Some(String(url)) {
      @fs.write_text(self.db + ".reads", url + "\n", append=true)
    }
    cited.push(Json::object(source))
  }
  Json::array(cited)
}

///|
/// Passes every 15 minutes from `from` ms to `to` ms, each turn delivered
/// answered with the report set, as its conversation would.
async fn Trial::through(self : Trial, from : Int64, to : Int64) -> Unit {
  let mut at = from
  while at <= to {
    self.clock(at)
    if self.pass()
      is { "runner": "delivered", "turn": Number(n, ..), "id": String(id), .. } {
      self.answer_turn(id.to_string(), n.to_int())
      self.pass() |> ignore
    }
    at = at + 900000L
  }
}

///|
/// The prompt the origin read for its last turn: the message and details.
async fn Trial::last_prompt(self : Trial) -> String {
  @fs.read_text(self.db + ".prompt")
}

///|
/// Mandate `id`'s current conclusions, or every one with `all`.
async fn Trial::conclusions(
  self : Trial,
  id : String,
  all~ : Bool = false,
) -> Array[Json] {
  let args = ["research", id]
  if all {
    args.push("--all")
  }
  guard self.runner(args) is { "conclusions": Array(c), .. } else {
    fail("no conclusions of \{id}")
  }
  c
}

///|
async test "kept local, an offline mandate researches its open problem with no network, and its rejection holds across restarts, rewordings and a new round" {
  trial(t => {
    let due = t.researcher("offline", research="local")
    // Chosen by the same selection, 2 hours after, ahead of the criteria
    // with no evidence, and said in one sentence with what it could change.
    assert_eq(due, 1000000L + 2L * HOUR)
    assert_true(
      t.exploration("offline")
      is {
        "selected": {
          "source": "runner",
          "key": "runner:research:routine alerts",
          "research": { "decides": String(decides), .. },
          ..
        },
        "research": { "where": "local", .. },
        ..
      } &&
      decides.contains("routine alerts"),
      msg=t.exploration("offline").stringify(),
    )
    t.clock(due)
    // Public research is refused under a local setting, and asked again.
    t.reply(
      merged(nothing, {
        "research": {
          "decision": "rejected",
          "reason": "no source",
          "access": "public",
          "queries": ["alert grouping"],
          "reopen_when": "never",
        },
      }),
    )
    t.once("rejected") |> ignore
    let told = t.queued("thread-a")[1]
    assert_true(
      told.contains("a research question tied to this work") &&
      told.contains("Problem “routine alerts” is still open") &&
      told.contains("Research stays local") &&
      !told.contains("search and reading tools"),
      msg=told,
    )
    assert_true(
      t.last_prompt().contains("kept local: use no web search"),
      msg=t.last_prompt(),
    )
    let kept_local = merged(nothing, {
      "research": {
        "decision": "rejected",
        "reason": "the local notes and the vendored notifier hold no grouping that keeps an ask apart; grouping as such is not ruled out",
        "access": "local",
        "unknowns": "how other notifiers keep an ask out of a group: no public source was read",
        "reopen_when": "public sources are allowed, or bursts start to carry asks",
      },
    })
    t.reply(kept_local)
    t.once("unchanged") |> ignore
    assert_eq(t.captured("searches"), [])
    let kept = t.conclusions("offline")
    assert_true(
      kept
      is [
        {
          "thread": "routine alerts",
          "decision": "rejected",
          "access": "local",
          "reopen_when": String(_),
          "unknowns": String(_),
          ..
        },
      ],
      msg=Json::array(kept).stringify(),
    )
    // A rewording, its problem named or not, in a later turn: answered by
    // the conclusion, never queued, never looked up again.
    t.clock(t.due_at("offline"))
    t.reply(
      merged(nothing, {
        "leads": [
          {
            "question": "How do other notifiers group routine alerts?",
            "kind": "research",
            "why": "3 of 6 messages were routine",
            "decides": "whether to group",
            "problem": "routine alerts",
          },
          {
            "question": "how have others solved routine alerts, why that way and at what cost",
            "kind": "research",
            "why": "3 of 6 messages were routine",
            "decides": "whether to group",
          },
        ],
      }),
    )
    t.once("unchanged") |> ignore
    assert_false(
      t.exploration("offline") is { "queued_count": _, .. },
      msg=t.exploration("offline").stringify(),
    )
    assert_eq(t.naming("research question"), 1)
    // Every other question its evidence grounds runs; this one never again.
    t.reply(nothing)
    t.through(1000000L + 3L * HOUR, 1000000L + 20L * HOUR)
    assert_true(t.messages() > 3)
    assert_eq(t.naming("research question"), 1)
    assert_eq(t.conclusions("offline").length(), 1)
  })
}
