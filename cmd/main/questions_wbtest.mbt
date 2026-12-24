///|
/// Fifteen questions of ordinary benefit, no two worded alike.
let many : Array[Json] = [
  "parser", "socket", "index", "logger", "scheduler", "encoder", "watcher", "renderer",
  "uploader", "resolver", "compactor", "throttle", "decoder", "allocator", "profiler",
].map(n => {
  Json::object({
    "question": Json::string("whether the \{n} allocates per call"),
    "value": "ordinary",
    "cost": "low",
  })
})

///|
/// App#1 drops the wait it declared and declares it again, the `k`th time:
/// routine news, with no person's word, that wakes its mandate.
async fn Trial::stirs(self : Trial, k : Int32) -> Unit {
  self.issue(2 * k - 1)
  self.briefing(["tick"]) |> ignore
  self.issue(2 * k, waits=[("api#2", None)])
  self.briefing(["tick"]) |> ignore
}

///|
async test "a mandate woken by evidence every 17 minutes for a day, slowed and with 12 questions open, is told questions, on turns that go out anyway: not one message more" {
  trial(t => {
    t.explorer("busy")
    let leaves = (leads : Array[Json]) => {
      merged(nothing, { "await": "linked", "leads": Json::array(leads) })
    }
    t.reply(leaves(many[:10].to_owned()))
    t.once("unchanged") |> ignore
    // Three explorations find nothing: slowed, with 12 left.
    for leads in [many[10:13].to_owned(), [many[13]], [many[14]]] {
      t.clock(t.due_at("busy"))
      t.reply(leaves(leads))
      t.once("unchanged") |> ignore
    }
    let e = t.exploration("busy")
    assert_true(
      e is { "quiet": 3, "slowed": true, "queued_count": 12, .. },
      msg=e.stringify(),
    )
    let before = t.messages()
    let asked = t.queued("thread-a").join("\n")
    let start = 1000000L + 90L * MINUTE
    let step = 17L * MINUTE
    let mut woken = 0
    let mut at = start + step
    while at <= start + 24L * HOUR {
      t.clock(at)
      woken = woken + 1
      t.stirs(woken)
      t.reply(nothing)
      t.once("unchanged") |> ignore
      if woken == 3 {
        // Three such wakes brought nothing: the runner asks about that stall
        // by itself, once, as before.
        t.reply(nothing)
        t.once("unchanged") |> ignore
      }
      t.once("idle") |> ignore
      at = at + step
    }
    // One message for each wake and one for the stall, as before.
    assert_eq(t.messages(), before + woken + 1)
    let said = t.queued("thread-a").join("\n")
    let told = many
      .iter()
      .filter(l => {
        said.contains(question_of(l)) && !asked.contains(question_of(l))
      })
      .count()
    assert_true(told >= 3, msg="told \{told} of 12")
  })
}

///|
/// Deliver mandate `id`'s due turn and answer it there with `report`, applied
/// by the next pass: what the answer says became of each question.
async fn Trial::given(self : Trial, id : String, report : Json) -> Array[Json] {
  let turn = self.sends()
  let answer = self.from(self.origin_env(id), [
    "runner",
    "answer",
    id,
    "--turn",
    turn.to_string(),
    "--report",
    report.stringify(),
  ])
  self.pass() |> ignore
  match answer {
    { "questions": Array(all), .. } => all
    _ => []
  }
}

///|
/// A lead of `value` asking `question`, with `evidence`.
fn asks(question : String, value : String, evidence~ : String = "") -> Json {
  Json::object({
    "question": Json::string(question),
    "value": Json::string(value),
    "cost": "low",
    "evidence": Json::string(evidence),
  })
}

///|
async test "runner answer says what became of every question: queued under its number, merged into which, or refused and why; a full queue names what would have to go, none leaves it unsaid, and runner questions lists each by the number answered settles" {
  trial(t => {
    t.explorer("q", follow=false)
    let first = t.given(
      "q",
      leaving(
        [
          ..many[:9],
          asks("does the parser allocate for each call?", "ordinary"),
          asks("an eleventh", "high"),
        ],
      ),
    )
    assert_true(
      first
      is [
        { "became": "queued", "number": Number(1, ..), .. },
        ..,
        { "became": "merged", "into": Number(1, ..), .. },
        { "became": "refused", "why": String(late), .. },
      ] &&
      late.contains("at most 10"),
      msg=Json::array(first).stringify(),
    )
    t.clock(t.due_at("q"))
    // The first is told by this turn: three more fill the queue, a fourth
    // finds no room.
    let second = t.given(
      "q",
      leaving(
        [
          ..many[9:12],
          asks("whether a cold cache slows starts", "ordinary"),
          asks("whether the disk fills in a year", "ordinary"),
          { "question": "how do others do it", "kind": "research" },
        ],
      ),
    )
    assert_true(
      second
      is [
        { "became": "queued", .. },
        { "became": "queued", .. },
        { "became": "queued", .. },
        { "became": "queued", .. },
        {
          "became": "refused",
          "number": Number(_, ..),
          "why": String(full),
          ..
        },
        { "became": "refused", "why": String(untied), .. },
      ] &&
      full.contains("the queue is full, 12 open") &&
      full.contains("a cold cache slows starts") &&
      untied.contains("needs why, decides"),
      msg=Json::array(second).stringify(),
    )
    t.clock(t.due_at("q"))
    // A better one puts out the lowest, and says which. It is kept, refused.
    let third = t.given(
      "q",
      leaving([
        asks("whether the socket pool leaks", "ordinary"),
        asks("whether reviews time out", "high"),
      ]),
    )
    assert_true(
      third
      is [
        { "became": "queued", .. },
        {
          "became": "queued",
          "put_out": { "question": "whether the socket pool leaks", .. },
          ..
        },
      ],
      msg=Json::array(third).stringify(),
    )
    let listed = t.runner(["questions", "q"])
    guard listed
      is {
        "open": Array(
          [{ "number": Number(best, ..), "question": String(q), .. }, ..] as open,
        ),
        "refused": Array([_, _]),
        "room": Number(0, ..),
        ..
      } else {
      fail(listed.stringify())
    }
    assert_eq(open.length(), 12)
    assert_eq(q, "whether reviews time out")
    // Settled by the number listed, though never told, it leaves room for
    // one given in the same report.
    t.clock(t.due_at("q"))
    let fourth = t.given(
      "q",
      merged(
        leaving([
          asks("whether logs rotate", "ordinary"),
          asks("whether the index is rebuilt", "ordinary"),
        ]),
        {
          "answered": [
            {
              "number": match open[1] {
                { "number": n, .. } => n
                _ => Json::null()
              },
              "fact": "a trace shows none",
            },
          ],
        },
      ),
    )
    ignore(best)
    assert_true(
      fourth is [{ "became": "queued", .. }, { "became": "queued", .. }],
      msg=Json::array(fourth).stringify(),
    )
    // Every question any report gave is on record.
    let rows = t.store.read(tx => {
      tx.query("SELECT COUNT(*) FROM backlog", [])[0].int(0)
    })
    assert_eq(rows, 18)
  })
}

///|
async test "a queued question whose issue landed since is asked about once, hold or drop, on routine news before it is told; held it is told in its turn, unheld it ranks last" {
  trial(t => {
    t.explorer("moved")
    t.reply(
      merged(nothing, {
        "await": "linked",
        "leads": [
          asks("whether app#7 lets an icon-only card through", "high"),
          asks("whether app#8 slows the first pass", "high"),
          asks("whether the poll interval wastes CPU", "ordinary"),
        ],
      }),
    )
    t.once("unchanged") |> ignore
    t.sql(
      "INSERT INTO landings(id,topic,sha,at,covered) VALUES('moved','app#7','1111111aaaa',1000001,1),('moved','app#8','2222222bbbb',1000001,1)",
    )
    t.clock(1000000L + MINUTE)
    t.stirs(1)
    t.reply(merged(nothing, { "await": "linked", "hold": [1] }))
    t.once("unchanged") |> ignore
    let said = t.queued("thread-a")[1]
    assert_true(
      said.contains("1 (app#7 landed), 2 (app#8 landed)") &&
      said.contains("Hold or drop each"),
      msg=said,
    )
    let listed = t.runner(["questions", "moved"])
    assert_true(
      listed
      is {
        "open": [
          { "number": Number(1, ..), .. },
          { "number": Number(3, ..), .. },
          { "number": Number(2, ..), "since": "app#8 landed", .. },
        ],
        ..
      },
      msg=listed.stringify(),
    )
    // Not asked about again; the one held is told once its time comes.
    t.clock(1000000L + 16L * MINUTE)
    t.stirs(2)
    t.reply(merged(nothing, { "await": "linked" }))
    t.once("unchanged") |> ignore
    let said = t.queued("thread-a")[2]
    assert_true(
      said.contains("question 1, whether app#7") &&
      !said.contains("Hold or drop"),
      msg=said,
    )
  })
}

///|
async test "the upgrade puts back as refused, once, the questions an earlier build took and kept no row of" {
  trial(t => {
    t.explorer("lost", follow=false)
    t.reply(leaving(many[:3].to_owned()))
    t.once("unchanged") |> ignore
    t.sql("DELETE FROM backlog WHERE serial=2")
    for undo in before_fates {
      t.sql(undo)
    }
    let step = @core.migrations
      .search_by(m => m.contains("ADD COLUMN fate"))
      .unwrap()
    t.sql("PRAGMA user_version = \{step}")
    let listed = t.runner(["questions", "lost"])
    assert_true(
      listed
      is {
        "open": [_, _],
        "refused": [{ "question": String(q), "why": String(why), .. }],
        ..
      } &&
      q == question_of(many[1]) &&
      why.contains("give it again"),
      msg=listed.stringify(),
    )
  })
}
