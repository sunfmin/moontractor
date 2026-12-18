///|
/// The calls the stand-in engine took so far.
async fn Trial::calls(self : Trial) -> Int32 {
  @fs.read_text(self.db + ".effects").split("\n").count() - 1
}

///|
async test "an untimed ongoing wait spends no call for six minutes or two days" {
  trial(t => {
    t.enroll("index", options=["--mode", "ongoing"])
    // Not exploring, as every enrollment from before (docs/adr/0020).
    t.runner(["explore", "index", "--off"]) |> ignore
    t.reply({
      "fact": "export pending",
      "next": "await export",
      "status": "waiting",
      "unchanged": true,
    })
    t.once("unchanged") |> ignore
    for at in [1120000L, 1360000L, 1000000L + 2L * 86400000L] {
      t.clock(at)
      t.once("idle") |> ignore
    }
    assert_eq(t.calls(), 1)
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "plans": [
          {
            "due_reason": String(why),
            "wakes_on": String(how),
            "phase": "explore",
            ..
          },
        ],
        ..
      } &&
      why.contains("no source is followed") &&
      how.contains("briefing follow index"),
      msg=state.stringify(),
    )
    assert_false(state.stringify().contains("due_ms"), msg=state.stringify())
  })
}

///|
async test "a timed ongoing wait calls once at its time and not before" {
  trial(t => {
    t.enroll("index", options=["--mode", "ongoing"])
    t.reply({
      "fact": "export pending",
      "next": "await export",
      "status": "waiting",
      "unchanged": true,
      "wake_seconds": 900,
    })
    t.once("unchanged") |> ignore
    t.clock(1899999L)
    t.once("idle") |> ignore
    assert_eq(t.calls(), 1)
    t.clock(1900000L)
    t.once("unchanged") |> ignore
    assert_eq(t.calls(), 2)
  })
}

///|
/// Enrolls `index` waiting on the stand-in tracker's issue, its baseline read: the next change of
/// the issue is new linked evidence.
async fn Trial::linked_waiter(self : Trial) -> Unit {
  self.link()
  self.comment(0, "")
  self.enroll("index")
  invoke(self.exe, self.db, [
    "report", "index", "--key", "wait", "--revision", "1", "--fact", "waiting", "--next",
    "inspect build", "--status", "waiting",
  ])
  |> ignore
  self.briefing(["follow", "index", "--source", "app#1", "--revision", "2"])
  |> ignore
  self.briefing(["tick"]) |> ignore
}

///|
/// App#1 as the tracker shows it with comment `text`, changed at event `n`.
async fn Trial::comment(self : Trial, n : Int32, text : String) -> Unit {
  let comments = if text == "" { "[]" } else { "[{\"text\":\"" + text + "\"}]" }
  @fs.write_text(
    self.db + ".issue",
    "{\"checkout\":\"app\",\"number\":1,\"status\":\"working\",\"comments\":" +
    comments +
    ",\"waits\":[]}",
  )
  @fs.write_text(
    self.db + ".events",
    "{\"changes\":[{\"kind\":\"issue\",\"checkout\":\"app\",\"number\":1}],\"cursor\":\"c\{n}\"}",
  )
}

///|
async test "new linked evidence comes before a fallback check, and a not-before keeps it" {
  trial(t => {
    t.linked_waiter()
    t.comment(1, "first build queued")
    t.reply({
      "fact": "build queued",
      "next": "await the build",
      "status": "waiting",
      "wake_seconds": 21600,
    })
    t.once("waiting") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("first build queued"))
    t.clock(1060000L)
    t.comment(2, "build R17 published")
    t.reply({
      "fact": "build published",
      "next": "verify after release",
      "status": "waiting",
      "wake_seconds": 21600,
      "not_before": true,
    })
    t.once("waiting") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("R17 published"))
    let state = t.runner(["status"])
    assert_true(
      state
      is {
        "plans": [
          { "due_ms": "22660000", "hold": true, "due_reason": String(why), .. },
        ],
        ..
      } &&
      why.contains("not-before"),
      msg=state.stringify(),
    )
    t.clock(1120000L)
    t.comment(3, "release notes drafted")
    t.once("idle") |> ignore
    t.clock(22659999L)
    t.once("idle") |> ignore
    t.clock(22660000L)
    t.reply({ "fact": "release out", "next": "verify", "status": "ready" })
    t.once("progress") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("notes drafted"))
    assert_eq(t.calls(), 3)
  })
}

///|
async test "a store from before the material baseline wakes on its first changed read" {
  trial(t => {
    t.linked_waiter()
    // As a store from before kept it: the stamps read, no material.
    let store = @db.open(t.db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE following SET material=NULL", [])
    })
    |> ignore
    store.close()
    t.comment(1, "build R17 published")
    t.reply({ "fact": "build published", "next": "verify", "status": "waiting" })
    t.once("waiting") |> ignore
    assert_true(@fs.read_text(t.db + ".prompt").contains("R17 published"))
  })
}

///|
async test "a store from before keeps each timed wait as a not-before" {
  with_store(db => {
    let old = @db.open(db, migrations=@core.migrations[:7].to_owned())
    old.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,due,phase,changed) VALUES('timed',NULL,NULL,1,5,'unblock',0),('quiet',NULL,NULL,1,6,'explore',0)",
        [],
      )
    })
    |> ignore
    old.close()
    let store = jobs_store(db)
    defer store.close()
    let kept = store.read(tx => {
      tx
      .query("SELECT id,hold,due FROM enrollment ORDER BY id", [])
      .map(r => (r.text(0), r.int(1), r.int(2)))
    })
    assert_eq(kept, [("quiet", 0, 6), ("timed", 1, 5)])
    assert_true(
      store.read(tx => tx.query("SELECT 1 FROM sessions", []).is_empty()),
    )
  })
}
