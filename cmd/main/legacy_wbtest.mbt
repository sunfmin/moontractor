///|
/// The wake builds before the lead (0.1.19 among them) kept for a waiting
/// report with no timer of an exploring mandate: an exploration on time
/// alone, 900 s after the turn.
let legacy_exploration : String = "an exploration of another direction in the mandate's scope: no ready work, 900 s after the last turn"

///|
/// The store as a build from before the step that retires such wakes left
/// it: at that step's version, opened next by this build, unless not
/// `pending`. With `legacy`, mandate `id`'s wake is the one 0.1.19 wrote,
/// due at `due` ms, its await kept.
fn Trial::from_before(
  self : Trial,
  id : String,
  legacy~ : Bool = true,
  pending~ : Bool = true,
  due~ : Int64 = 1900000L,
) -> Unit raise {
  let step = @core.migrations
    .search_by(m => m.contains("no ready work"))
    .unwrap_or(@core.migrations.length())
  let store = self.store
  store.write(dry_run=false, tx => {
    if legacy {
      tx.execute(
        "UPDATE enrollment SET phase='explore',due=?,hold=0,why=? WHERE id=?",
        [Int64(due), Text(legacy_exploration), Text(id)],
      )
    }
    if pending {
      // What later steps added is undone, so they run again as on 0.1.19.
      tx.execute("ALTER TABLE following DROP COLUMN action", [])
      tx.execute("DROP TABLE signals", [])
      for undo in before_rules {
        tx.execute(undo, [])
      }
      tx.execute("DROP TABLE backlog", [])
      tx.execute("ALTER TABLE enrollment DROP COLUMN chosen", [])
      tx.execute("ALTER TABLE enrollment DROP COLUMN looked", [])
      tx.execute("DROP TABLE research", [])
      tx.execute("ALTER TABLE enrollment DROP COLUMN research", [])
      tx.execute("ALTER TABLE enrollment DROP COLUMN wake_kind", [])
      tx.execute("ALTER TABLE enrollment DROP COLUMN wake_ref", [])
      tx.execute("ALTER TABLE actions DROP COLUMN distinct_from", [])
      tx.execute("ALTER TABLE actions DROP COLUMN to_answer", [])
      tx.execute("DROP TABLE fast_checks", [])
      tx.execute("DROP TABLE landings", [])
      tx.execute("ALTER TABLE history DROP COLUMN turn", [])
      // A build from before knew exploring on or off, never proactive.
      tx.execute("UPDATE enrollment SET explore=1 WHERE explore=2", [])
      tx.execute("PRAGMA user_version = \{step}", [])
    }
  })
  |> ignore
}

///|
async test "a 0.1.19 store's exploration on time alone is retired at upgrade, before or after its deadline, in a working block and in an idle one, its await kept for the installation" {
  let cases = []
  for state in ["working", "idle"] {
    for first in [1300000L, 1900000L, 1960000L] {
      cases.push((state, first))
    }
  }
  trials(cases, (t, case) => {
    let (state, first) = case
    let t = t.with_tool()
    t.installed_waiter("old", state~)
    t.from_before("old")
    // The first pass, and every one after (each a process of its own,
    // a restart), types nothing and calls no model.
    t.quiet_until(first, 1000000L + 2L * 3600000L)
    assert_eq(t.messages(), 1)
    assert_eq(t.reviewers(), 0)
    assert_false(@fs.exists(t.db + ".launches"))
    let plan = t.plan("old")
    assert_true(
      plan is { "await_named": "installed:tool>1.0.0", .. } &&
      !plan.stringify().contains("due_ms") &&
      !plan.stringify().contains("no ready work"),
      msg=plan.stringify(),
    )
    // The installation wakes it, once.
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.told_once(1000000L + 2L * 3600000L + 60000L)
    assert_eq(t.messages(), 2)
  })
}

///|
async test "an exploration 0.1.19 delivered is answered after the upgrade once, and not delivered again" {
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("out")
    // Delivered before the upgrade, at its deadline, as 0.1.19 did.
    t.from_before("out", pending=false)
    t.clock(1900000L)
    let out = t.once("delivered")
    guard out is { "turn": Number(turn, ..), .. } else { fail(out.stringify()) }
    t.from_before("out", legacy=false)
    // Answered under this build: applied once, nothing typed again.
    t.reply(nothing)
    t.answer_turn("out", turn.to_int())
    t.clock(1960000L)
    t.once("unchanged") |> ignore
    t.quiet_until(2200000L, 1000000L + 2L * 3600000L)
    assert_eq(t.messages(), 2)
    // An enrollment from before researches locally (docs/adr/0029).
    assert_true(
      t.plan("out")
      is {
        "await_named": "installed:tool>1.0.0",
        "exploration": { "research": { "where": "local", .. }, .. },
        ..
      },
      msg=t.plan("out").stringify(),
    )
  })
}

///|
async test "at upgrade an installation at the deadline, a lead and a timer keep their wakes" {
  // An installation at the legacy deadline: told once, ahead of it.
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("same")
    t.from_before("same")
    @fs.write_text(t.db + ".tool-version", "1.1.0")
    t.told_once(1900000L)
    assert_eq(t.messages(), 2)
  })
  // A lead the agent named: due as it was, delivered once.
  trial(t => {
    let t = t.with_tool()
    t.installed_waiter("lead", lead="the store's size")
    let due = t.due_at("lead")
    t.from_before("lead", legacy=false)
    assert_eq(t.due_at("lead"), due)
    t.clock(due)
    t.reply(nothing)
    t.once("unchanged") |> ignore
    assert_eq(t.naming("the lead you named"), 1)
  })
  // The agent's own timer: due as it was.
  trial(t => {
    let t = t.with_tool()
    t.explorer("timer", follow=false)
    t.reply(merged(nothing, { "wake_seconds": 1800 }))
    t.once("unchanged") |> ignore
    let due = t.due_at("timer")
    t.from_before("timer", legacy=false)
    assert_eq(t.due_at("timer"), due)
  })
}

///|
async test "at upgrade a legacy exploration of a ready mandate keeps its time as a backoff, a waiting one waits, and the owner's is kept" {
  with_no_store(db => {
    let step = @core.migrations
      .search_by(m => m.contains("no ready work"))
      .unwrap()
    let old = @db.open(db, migrations=@core.migrations[:step].to_owned())
    old.write(dry_run=false, tx => {
      for
        row in [
          ("ready", "ready", legacy_exploration, "NULL"),
          ("waits", "waiting", legacy_exploration, "'installed:tool>1.0.0'"),
          ("quiet", "waiting", legacy_exploration, "NULL"),
          (
            "owner", "waiting", "an exploration of another direction in the mandate's scope: turned on by the owner",
            "NULL",
          ),
        ] {
        let (id, status, why, awaits) = row
        tx.execute(
          "INSERT INTO history(id,key,at,request,brief) VALUES(?,'k',0,'{}',?)",
          [Text(id), Text("{\"status\":\"\{status}\"}")],
        )
        tx.execute(
          "INSERT INTO enrollment(id,budget,seconds,revision,due,phase,changed,why,awaits) VALUES(?,NULL,NULL,1,7,'explore',0,?,\{awaits})",
          [Text(id), Text(why)],
        )
      }
    })
    |> ignore
    old.close()
    let store = jobs_store(db)
    defer store.close()
    let kept = store.read(tx => {
      tx
      .query("SELECT id,COALESCE(due,-1),why FROM enrollment ORDER BY id", [])
      .map(r => (r.text(0), r.int(1), r.text(2)))
    })
    assert_eq(kept, [
      (
        "owner", 7, "an exploration of another direction in the mandate's scope: turned on by the owner",
      ),
      ("quiet", -1, "the agent waits for outside evidence"),
      ("ready", 7, "backoff after an unchanged result"),
      ("waits", -1, "the agent awaits installed:tool>1.0.0"),
    ])
  })
}

///|
/// What takes a store back before the step of docs/adr/0056, so that it
/// runs again.
let before_rules : Array[String] = [
  "ALTER TABLE enrollment DROP COLUMN rule", "ALTER TABLE backlog DROP COLUMN product",
  "DROP TABLE left_choices", "DROP TABLE requests", "ALTER TABLE enrollment DROP COLUMN acknowledged",
  ..before_landings_stay,
]

///|
/// Takes a store back before docs/adr/0063's step.
let before_landings_stay : Array[String] = [
  ..before_open_access, "DROP INDEX landings_at", "DROP INDEX landings_number", "DROP INDEX landings_digits",
  "DROP TABLE turn_rules", "DROP INDEX landings_open", "DROP TABLE recounts", "ALTER TABLE backlog DROP COLUMN architecture",
]

///|
/// Undoes the step that keeps what became of a question (docs/adr/0085).
let before_fates : Array[String] = [
  "ALTER TABLE backlog DROP COLUMN held", "ALTER TABLE backlog DROP COLUMN checked",
  "ALTER TABLE backlog DROP COLUMN fate", "ALTER TABLE attempts DROP COLUMN questions",
  ..before_standing,
]

///|
/// Undoes the step that keeps each observation of a goal (docs/adr/0087).
let before_standing : Array[String] = [
  "DROP TABLE observations", "DROP TABLE readings", "DROP TABLE turnings", ..before_harm,
]

///|
/// Undoes the step that keeps stops and whose harm an issue lessens
/// (docs/adr/0088).
let before_harm : Array[String] = [
  "DROP TABLE stops", "ALTER TABLE actions DROP COLUMN lessens", "ALTER TABLE actions DROP COLUMN behind",
]

///|
/// Undoes the step that opened the tracker to every mandate (docs/adr/0081),
/// as 0.1.65 left a store.
let before_open_access : Array[String] = [
  "ALTER TABLE origins DROP COLUMN checkout", "ALTER TABLE following DROP COLUMN checkouts",
  "DROP TABLE projects", "DROP TABLE startups", "DROP TABLE gathered", ..before_fates,
]
