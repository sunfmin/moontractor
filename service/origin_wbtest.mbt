///|
test "a Codex title names a thread whole or cut as Codex cuts it, never by a shorter prefix" {
  let thread = "01a288fd-d61d-74b0-b7d5-790570000001"
  // As codex-cli 0.179.0 set it, `thread-id` first, then `current-dir`.
  assert_true(
    names_thread(
      "01a288fd-d61d-74b0-b7d5-79057... | /private/tmp/claude-502/-User...", thread,
    ),
  )
  assert_true(names_thread("x | " + thread, thread))
  // Another thread, a cut too short to tell, the thread's title: none.
  assert_false(names_thread("01a288fe-2195-7462-94bb-e70ef...", thread))
  assert_false(names_thread("01a288fd-d61d-74b0-b7d5-7905...", thread))
  assert_false(names_thread("Reply with hi | codexwork", thread))
  assert_false(names_thread("", thread))
}

///|
async test "answer trusts the verified caller instead of re-reading raw environment variables" {
  @scratch.with_dir("origin-answer", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,rules) VALUES('m','unix:///s','h','s1','b1','claude-code','c-cc',0,'bound',1)",
        [],
      )
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome,origin,token) VALUES(1,'m',1,'j',1,'act',0,0,'delivered',1,'tok')",
        [],
      )
    })
    |> ignore
    let wrong : Caller = {
      block: "b1",
      engine: "codex",
      conversation: "c-codex",
      home: None,
    }
    let refused = answer(
      store,
      "m",
      1,
      None,
      "{\"fact\":\"ok\",\"next\":\"done\",\"status\":\"ready\"}",
      "test",
      verified=wrong,
    )
    assert_true(refused is Refused(faults=[{ code: Conflict, .. }], ..))
    let right : Caller = {
      block: "b1",
      engine: "claude-code",
      conversation: "c-cc",
      home: None,
    }
    let accepted = answer(
      store,
      "m",
      1,
      None,
      "{\"fact\":\"ok\",\"next\":\"done\",\"status\":\"ready\"}",
      "test",
      verified=right,
    )
    assert_true(accepted is Handoff(..))
  })
}

///|
test "engine delivers, engine_home and go_on handle all supported and unknown engines" {
  assert_true(delivers("codex"))
  assert_true(delivers("claude-code"))
  assert_true(delivers("agy"))
  assert_false(delivers("other"))
  assert_true(engine_home("unknown") is None)
  if variable("HOME") is Some(home) {
    assert_eq(
      engine_home("codex"),
      Some(variable("CODEX_HOME").unwrap_or(home + "/.codex")),
    )
    assert_eq(
      engine_home("claude-code"),
      Some(variable("CLAUDE_CONFIG_DIR").unwrap_or(home + "/.claude")),
    )
    assert_eq(engine_home("agy"), Some(home + "/.gemini/antigravity-cli"))
  }
  let base : Origin = {
    serial: 1,
    id: "m",
    server: "unix:///s",
    host: "h",
    rex_session: "s1",
    block: "b1",
    engine: "codex",
    conversation: "conv-1",
    home: None,
    dir: None,
    turns: 0,
    rules: 0,
  }
  assert_true(go_on(base).contains("codex resume conv-1"))
  assert_true(
    go_on({ ..base, engine: "claude-code", }).contains("claude --resume conv-1"),
  )
  assert_true(
    go_on({ ..base, engine: "agy", }).contains("agy --conversation conv-1"),
  )
  assert_true(go_on({ ..base, engine: "other", }).contains("its client"))
}

///|
async test "readiness, token, close_origin and origins_json enforce origin lifecycle invariants" {
  let base : Origin = {
    serial: 1,
    id: "m",
    server: "unix:///s",
    host: "h",
    rex_session: "s1",
    block: "b1",
    engine: "codex",
    conversation: "conv-1",
    home: None,
    dir: None,
    turns: 0,
    rules: 0,
  }
  assert_eq(readiness(base, Some("shown")).0, Json::boolean(true))
  assert_eq(readiness(base, Some("shown")).1, Json::null())
  assert_eq(readiness(base, Some("wrong thread")).0, Json::boolean(false))
  assert_true(readiness(base, None).0 is Null)
  assert_eq(
    readiness({ ..base, engine: "other", }, Some("shown")).0,
    Json::boolean(false),
  )
  assert_eq(token().length(), 32)
  @scratch.with_dir("origin-lifecycle", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    let raw =
      #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c"],"order":"validate","priority":"normal","mode":"ongoing","status":"waiting","next":"n","evidence":[],"rounds":0}
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{}',?)",
        [Text(raw)],
      )
      tx.execute(
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,rules,shown) VALUES('m','unix:///s','h','s1','b1','codex','c1',10,'live',1,'shown')",
        [],
      )
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome,origin,token) VALUES(1,'m',1,'j',1,'act',0,0,'delivered',1,'tok')",
        [],
      )
      assert_true(bound(tx, "m") is Some({ serial: 1, .. }))
      let live_json = origins_json(tx)
      assert_true(
        live_json is [{ "state": "bound", "delivers": true, "shown": true, .. }],
      )
      // Closure stops active mandate and supersedes delivered turn; repeat is None.
      assert_true(close_origin(tx, 1) is Some({ "stopped": true, .. }))
      assert_true(close_origin(tx, 1) is None)
      assert_true(bound(tx, "m") is None)
      assert_eq(
        tx.query("SELECT outcome FROM attempts WHERE turn=1", [])[0].text(0),
        "superseded",
      )
      let ended_json = origins_json(tx)
      assert_true(ended_json is [{ "state": "closed", "warning": Null, .. }])
      // Rebound origin on a stopped mandate shows ended-mandate warning.
      tx.execute(
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,rules,shown) VALUES('m','unix:///s','h','s1','b2','codex','c2',20,'live',1,'shown')",
        [],
      )
      assert_true(
        origins_json(tx) is [{ "state": "bound", "warning": String(_), .. }, ..],
      )
    })
    |> ignore
  })
}

///|
async test "a pass looks up the local rex once, only for a skipped record that kept one, hints only a replaced one and keeps it at once" {
  @scratch.with_dir("origin-fast-checks", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    store.write(dry_run=false, tx => {
      for
        row in [
          ("unix:///a", "2", "'/r 1'"),
          ("unix:///b", "4", "'/r 1'"),
          ("unix:///c", "4", "'/r 2'"),
          ("unix:///d", "4", "NULL"),
          ("unix:///e", "0", "'/r 1'"),
        ] {
        tx.execute(
          "INSERT INTO fast_checks(server,host,failures,skip,rex) VALUES('\{row.0}','h',3,\{row.1},\{row.2})",
          [],
        )
      }
    })
    |> ignore
    let mut looked = 0
    let pass = (now : String?) => {
      once_a_pass(() => {
        looked += 1
        now
      })
    }
    let checks = fast_checks_now(store, pass(Some("/r 2")))
    assert_eq(looked, 1)
    assert_true(checks.get(("unix:///a", "h")) is Some(Hinted))
    assert_true(checks.get(("unix:///b", "h")) is Some(Hinted))
    assert_true(checks.get(("unix:///c", "h")) is Some(Skipped))
    assert_true(checks.get(("unix:///d", "h")) is Some(Skipped))
    assert_true(checks.get(("unix:///e", "h")) is Some(Due))
    let kept = store.read(tx => {
      tx
      .query(
        "SELECT server, skip, COALESCE(rex,'-'), failures FROM fast_checks ORDER BY server",
        [],
      )
      .map(r => "\{r.text(0)} \{r.int64(1)} \{r.text(2)} \{r.int64(3)}")
    })
    assert_eq(kept, [
      "unix:///a 1 /r 2 3", "unix:///b 3 /r 2 3", "unix:///c 3 /r 2 3", "unix:///d 3 - 3",
      "unix:///e 0 /r 1 3",
    ])
    // The hint is spent, and an unknown `rex` hints nothing.
    for now in [Some("/r 2"), None] {
      let next = fast_checks_now(store, pass(now))
      assert_true(next.get(("unix:///b", "h")) is Some(Skipped))
    }
    // With no record skipped, nothing is looked up.
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE fast_checks SET skip=0", [])
    })
    |> ignore
    fast_checks_now(store, pass(None)) |> ignore
    assert_eq(looked, 3)
  })
}

///|
async test "a pass with no live origin spends no server's fast-check backoff" {
  @scratch.with_dir("origin-fast-idle", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO fast_checks(server, host, failures, skip) VALUES('unix:///s','h',2,2)",
        [],
      )
    })
    |> ignore
    watch_origins(store, Meter::new(target="m")) |> ignore
    assert_eq(
      store.read(tx => tx.query("SELECT skip FROM fast_checks", [])[0].int(0)),
      2,
    )
  })
}
