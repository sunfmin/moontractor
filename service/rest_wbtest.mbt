///|
/// The store's clock held at `ms`, every job's lease outlasting its moves.
fn clock_at(tx : @db.Tx, ms : Int64) -> Unit raise {
  tx.execute(
    "INSERT OR REPLACE INTO store_config VALUES ('job_clock_ms',?),('job_lease_ms',9000000000)",
    [Int64(ms)],
  )
}

///|
async test "an ended mandate's morning digest is work left until 27 hours after its end, and none from then" {
  let store = migrated()
  defer store.close()
  let ended = 1000000L
  let raw =
    #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c"],"order":"validate","priority":"normal","mode":"finite","status":"completed","next":"n","evidence":[],"rounds":0}
  store.write(dry_run=false, tx => {
    tx.execute(
      "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',?,'{}',?)",
      [Int64(ended), Text(raw)],
    )
    tx.execute(
      "INSERT INTO following(id,source,digest,alerts) VALUES('m','app#1',1,0)",
      [],
    )
    clock_at(tx, (ended + 97199L) * 1000L)
    assert_true(work_left(tx))
    clock_at(tx, (ended + 97200L) * 1000L)
    assert_false(work_left(tx))
  })
  |> ignore
}

///|
async test "a write a dead runner left unsent is settled by a runner that has found no work for ten seconds, never sooner, which then ends" {
  let store = migrated()
  defer store.close()
  let at = fn(ms : Int64) raise {
    store.write(dry_run=false, tx => clock_at(tx, ms)) |> ignore
  }
  at(1000000L)
  // Of a mandate no longer followed: withdrawn, with no tracker called.
  store.write(dry_run=false, tx => {
    tx.execute(
      "INSERT INTO actions(key,id,turn,checkout,kind,issue,body,marker,status,job,runner,prepared) VALUES('runner-1','m',1,'app','comment',2,'b','mk','prepared','gone',1,0)",
      [],
    )
  })
  |> ignore
  in_job(store, job => {
    let rest : Rest = { since: None, }
    assert_true(rest.look(job) is None)
    at(1000000L + REST_AFTER_MS - 1L)
    assert_true(rest.look(job) is None)
    at(1000000L + REST_AFTER_MS)
    assert_true(rest.look(job) is Some(_))
    assert_eq(@jobs.state(store, job.id).status, "done")
  })
  store.read(tx => {
    assert_eq(
      tx.query("SELECT status FROM actions", [])[0].text(0),
      "withdrawn",
    )
  })
}

///|
async test "writes arriving after migration stay separate from the director's plans and never hold a watcher open" {
  let store = migrated()
  defer store.close()
  store.write(dry_run=false, tx => {
    tx.execute(
      "INSERT INTO actions(key,id,turn,checkout,kind,issue,body,marker,status,job,runner,prepared) VALUES('sent','m',1,'app','comment',2,'b','mk1','sending','gone',1,0),('offer','m',2,'app','comment',2,'b','mk2','planned','gone',1,0)",
      [],
    )
    tx.execute(
      "INSERT INTO submissions VALUES('a','{}','[]','queued'),('b','{}','[]','prepared'),('c','{}','[]','planned'),('d','{}','[]','delivered')",
      [],
    )
  })
  |> ignore
  in_job(store, job => {
    for _ in 0..<2 {
      reconcile_notices(job.store)
      settle(job)
    }
  })
  store.read(tx => {
    assert_eq(
      tx
      .query("SELECT status FROM actions ORDER BY rowid", [])
      .map(r => r.text(0)),
      ["uncertain", "planned"],
    )
    assert_eq(
      tx
      .query("SELECT status FROM submissions ORDER BY rowid", [])
      .map(r => r.text(0)),
      ["retired", "retired", "planned", "delivered"],
    )
    assert_false(writes_open(tx) || work_left(tx))
  })
}

///|
async test "a pass beside a live runner's write leaves that write to it" {
  let store = migrated()
  defer store.close()
  in_job(store, job => {
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO actions(key,id,turn,checkout,kind,marker,status,job,runner,prepared) VALUES('busy','m',1,'app','open','mk','sending',?,?,0)",
        [Text(job.id), Int(@jobs.pid())],
      )
    })
    |> ignore
    settle(job)
    assert_true(store.read(writes_open))
  })
  in_job(store, job => settle(job))
  assert_true(
    store.read(tx => receipt(tx, "busy")) is { "status": "uncertain", .. },
  )
}

///|
async test "a block whose first process the host does not list, or lists with no terminal, is no exit" {
  let o : Origin = {
    serial: 1,
    id: "m",
    server: "unix:///s",
    host: "h",
    rex_session: "s1",
    block: "b1",
    engine: "codex",
    conversation: "c1",
    home: None,
    dir: None,
    turns: 0,
    rules: 0,
  }
  // Pid 1 has no terminal; the other is past any pid the host gives.
  for pid in [1, 2000000000] {
    let asked = Map([
      (
        "unix:///s block call -s s1 -b b1 process {}",
        (
          0,
          "{\"child\":{\"pid\":\{pid},\"name\":\"zsh\"},\"foreground\":{\"pid\":\{pid},\"name\":\"zsh\"}}",
        ),
      ),
    ])
    assert_false(at_shell(o, asked~), msg=pid.to_string())
  }
}
