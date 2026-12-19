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
