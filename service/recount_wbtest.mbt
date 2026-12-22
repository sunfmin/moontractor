///|
/// A past turn of `m` as its row keeps it: its outcome, why it was due, its
/// report, and what it was told.
priv struct Past {
  outcome : String
  wake : String
  report : Json
  context : Json
}

///|
let nothing_new : Json = { "fact": "nothing measured" }

///|
fn past_install(k : Int32) -> Past {
  let named = "installed:tool>1.\{k - 1}.0"
  {
    outcome: "unchanged",
    wake: came_why(named, "tool 1.\{k}.0"),
    report: nothing_new,
    context: {
      "installed": {
        "await": Json::string(named),
        "seen": Json::string("tool 1.\{k}.0"),
      },
    },
  }
}

///|
fn past_comment(report~ : Json = nothing_new, requests~ : Json = []) -> Past {
  {
    outcome: "unchanged",
    wake: linked_evidence_prefix + " from app#1",
    report,
    context: { "requests": { "issues": requests } },
  }
}

///|
/// The turn told that `key` stalled, answered with nothing.
fn past_lead(key : String) -> Past {
  {
    outcome: "unchanged",
    wake: measured_why(stalled, key, 1),
    report: nothing_new,
    context: {},
  }
}

///|
/// The stalls of `m` after a recount of `turns`, oldest first, which an
/// earlier build counted as `rows`: key, samples, and whether open and told.
/// Twice, as a runner that starts again would, to the same end.
async fn recounted(
  turns : Array[Past],
  rows : Array[(String, String, Bool, Bool)],
  then~ : (@db.Tx) -> Unit raise = _ => (),
) -> Array[(String, String, Bool, Bool)] {
  let mut got = []
  with_explorer(store => {
    store.write(dry_run=false, tx => {
      for i, t in turns {
        tx.execute(
          "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,wake,detail,context) VALUES(?,'m',1,'j',1,'explore',0,0,0,?,?,?,?)",
          [
            Int(i + 1),
            Text(t.outcome),
            Text(t.wake),
            Text(t.report.stringify()),
            Text(t.context.stringify()),
          ],
        )
      }
      for r in rows {
        tx.execute(
          "INSERT INTO signals(id,kind,key,samples,opened,offered,episodes) VALUES('m','stalled',?,?,?,?,?)",
          [
            Text(r.0),
            Text(r.1),
            if r.2 {
              Int(1)
            } else {
              Null
            },
            if r.3 {
              Int(1)
            } else {
              Null
            },
            Int(if r.2 { 1 } else { 0 }),
          ],
        )
        if r.2 && !r.3 {
          let (kind, name) = Measured(stalled, r.0, 1).columns()
          tx.execute(
            "UPDATE enrollment SET due=5,awaits='installed:tool>1.9.0',why=?,wake_kind=?,wake_ref=?",
            [Text(measured_why(stalled, r.0, 1)), Text(kind), Text(name)],
          )
        }
      }
      tx.execute("INSERT INTO recounts VALUES('m')", [])
    })
    |> ignore
    let read = () => {
      store.read(tx => {
        tx
        .query(
          "SELECT key,samples,opened IS NOT NULL,offered IS NOT NULL FROM signals WHERE id='m' ORDER BY key",
          [],
        )
        .map(r => (r.text(0), r.text(1), r.int(2) == 1, r.int(3) == 1))
      })
    }
    recount(store)
    got = read()
    recount(store)
    assert_eq(read(), got)
    store.write(dry_run=false, tx => then(tx)) |> ignore
  })
  got
}

///|
async test "a recount keeps the stalls since the last progress under what woke each, told only where a source had stalled enough when the conversation was told" {
  let i = past_install
  let c = past_comment()
  let moved = { ..past_comment(), outcome: "waiting", }
  let unseen = { ..c, wake: "", }
  let linked = (samples, open, told) => [("linked", samples, open, told)]
  let cases = [
    (
      "two installations",
      [i(1), i(2)],
      linked("[1,1]", false, false),
      [("installed:tool", "[1,1]", false, false)],
    ),
    // A build before 0.1.54 kept an installation in its wake alone.
    (
      "two of an older build",
      [{ ..i(1), context: {}, }, { ..i(2), context: {}, }],
      linked("[1,1]", false, false),
      [("installed:tool", "[1,1]", false, false)],
    ),
    // What 0.1.59 made of a third wake on that store.
    (
      "and a comment",
      [i(1), i(2), c],
      linked("[1,1,1]", true, true),
      [
        ("installed:tool", "[1,1]", false, false),
        ("linked", "[1]", false, false),
      ],
    ),
    (
      "and a third",
      [i(1), i(2), i(3)],
      [
        ("installed:tool", "[1]", false, false),
        ("linked", "[1,1]", false, false),
      ],
      [("installed:tool", "[1,1,1]", true, false)],
    ),
    // 0.1.58 counted a comment by the await kept beside it.
    (
      "comments beside an await",
      [c, c, c],
      [
        ("installed:tool>1.0.0", "[1,1]", false, false),
        ("linked", "[1]", false, false),
      ],
      [("linked", "[1,1,1]", true, false)],
    ),
    (
      "three comments",
      [c, c, c],
      linked("[1,1,1]", true, false),
      [("linked", "[1,1,1]", true, false)],
    ),
    // Told already of the same stall; or of a mixed one, before the source
    // had three of its own.
    (
      "told",
      [i(1), i(2), i(3), past_lead("linked"), i(4)],
      linked("[1,1,1,1]", true, true),
      [
        ("installed:tool", "[1,1,1,1]", true, true),
        ("linked", "[]", false, false),
      ],
    ),
    (
      "told of a mixed one",
      [i(1), i(2), c, past_lead("linked"), i(3)],
      linked("[1,1,1,1]", true, true),
      [
        ("installed:tool", "[1,1,1]", true, false),
        ("linked", "[1]", false, false),
      ],
    ),
    (
      "progress between",
      [i(1), i(2), moved, i(3)],
      linked("[1,1,0,1]", false, false),
      [
        ("installed:tool", "[1]", false, false),
        ("linked", "[1,1,0]", false, false),
      ],
    ),
    // A turn that does not show what woke it counts for no source.
    (
      "an unknown wake",
      [i(1), unseen, i(2)],
      linked("[1,1,1]", true, false),
      [
        ("installed:tool", "[1,1]", false, false),
        ("linked", "[]", false, false),
      ],
    ),
    // Only the newest 100 turns are read.
    (
      "a stall just within",
      [i(1), i(2), i(3), ..Array::make(97, unseen)],
      linked("[1,1,1]", false, false),
      [("installed:tool", "[1,1,1]", true, false)],
    ),
    (
      "a stall partly past",
      [i(1), i(2), i(3), ..Array::make(98, unseen)],
      linked("[1,1,1]", false, false),
      [("installed:tool", "[1,1]", false, false)],
    ),
    ("no turn kept", [], linked("[1,1]", false, false), []),
    ("no stall counted", [i(1), i(2), i(3)], [], []),
  ]
  for case in cases {
    let (name, turns, rows, want) = case
    assert_eq(recounted(turns, rows), want, msg=name)
  }
}

///|
async test "a recount takes for progress an installation an earlier build called unchanged though its report verified it, and a named request it settled" {
  let i = past_install
  let context : Json = {
    "installed": { "await": "installed:tool>1.1.0", "seen": "tool 1.2.0" },
    "brief": waiting_brief("m").show(),
  }
  let verified = (extra : Map[String, Json]) => {
    let report : Map[String, Json] = {
      "fact": "tool 1.2.0 is installed: 5183104 bytes",
      "status": "waiting",
      "await": "installed:tool>1.2.0",
    }
    for k, v in extra {
      report[k] = v
    }
    { ..i(2), report: Json::object(report), context, }
  }
  let settled = extra => {
    past_comment(
      report={ "fact": "answered", "handled": ["app#1"], "unchanged": extra },
      requests=["app#1"],
    )
  }
  let rows = [("linked", "[1,1,1]", true, false)]
  let ran = n => {
    [
      ("installed:tool", if n == 1 { "[1]" } else { "[1,1,1]" }, n == 3, false),
      ("linked", "[]", false, false),
    ]
  }
  assert_eq(recounted([i(1), verified({}), i(3)], rows), ran(1))
  assert_eq(
    recounted([i(1), verified({ "unchanged": true }), i(3)], rows),
    ran(3),
  )
  assert_eq(recounted([i(1), i(2), settled(false), i(3)], rows), ran(1))
  assert_eq(recounted([i(1), i(2), settled(true), i(3)], rows), [
    ("installed:tool", "[1,1,1]", true, false),
    ("linked", "[1]", false, false),
  ])
}

///|
async test "an untold lead of a stall no source shows is withdrawn, the wait it stood before kept" {
  recounted(
    [past_install(1), past_install(2), past_comment()],
    [("linked", "[1,1,1]", true, false)],
    then=tx => {
      let r = tx.query(
          "SELECT due IS NULL,why,awaits FROM enrollment WHERE id='m'",
          [],
        )[0]
      assert_eq(
        (r.int(0), r.text(1), r.text(2)),
        (1, "the agent awaits installed:tool>1.9.0", "installed:tool>1.9.0"),
      )
    },
  )
  |> ignore
}
