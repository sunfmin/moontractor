///|
test "notices plain, control_char and with_card enforce bounded plain text" {
  assert_true(control_char('\u0007') && !control_char('a'))
  assert_true(plain("line 1\nline 2"))
  assert_false(plain("   ") || plain("bad\u0007text"))
  assert_eq(
    with_card({ "text": "hi" }, Some("c@1")).stringify(),
    "{\"text\":\"hi\",\"card\":\"c@1\"}",
  )
  assert_eq(with_card({ "text": "hi" }, None).stringify(), "{\"text\":\"hi\"}")
  assert_eq(fingerprint("hello"), fingerprint("hello"))
  assert_true(fingerprint("hello") != fingerprint("world"))
}

///|
async test "briefing policy, withdraw, notices freeze/recall and alert validation" {
  @scratch.with_dir("briefing-wbtest", async fn(root) {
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
      // Stale revision rejected; valid follow persists; repeat follow reports unchanged.
      let stale = policy(
        tx,
        Follow(
          mandate="m",
          revision=2,
          source="app#1",
          digest=false,
          alerts=false,
        ),
        "m",
        2,
      )
      assert_true(stale is Refused(..))
      let ok = policy(
        tx,
        Follow(
          mandate="m",
          revision=1,
          source="app#1",
          digest=true,
          alerts=true,
        ),
        "m",
        1,
      )
      assert_true(ok is Handoff(body="{\"changed\":true}"))
      let dup = policy(
        tx,
        Follow(
          mandate="m",
          revision=1,
          source="app#1",
          digest=true,
          alerts=true,
        ),
        "m",
        1,
      )
      assert_true(dup is Handoff(body="{\"changed\":false}"))
      // Freeze idempotency and recall prefix matching.
      let marks : Array[Mark] = [{ id: "m", topic: "app#1", stamp: "s1", }]
      assert_true(freeze(tx, "digest:2026-12-19", { "a": 1 }, marks))
      assert_true(freeze(tx, "digest:2026-12-19", { "a": 1 }, marks))
      assert_false(freeze(tx, "digest:2026-12-19", { "a": 2 }, marks))
      tx.execute("INSERT INTO notices VALUES('ask:app#1@10')", [])
      tx.execute("INSERT INTO notices VALUES('ask:app#1@20')", [])
      assert_eq(recall(tx, "ask:app#1@"), Some("ask:app#1@20"))
      assert_eq(recall(tx, "ask:app#1@10"), Some("ask:app#1@10"))
      // Alert preparation checks consent/fields and freezes under alert:<key>.
      let bad_alert = prepare_alert(
        tx,
        Alert(
          mandate="m",
          revision=1,
          key="k1",
          reason="bad",
          text="t",
          recommend="r",
          without="w",
          card=None,
        ),
        "m",
      )
      assert_true(bad_alert is Refused(..))
      let good_alert = prepare_alert(
        tx,
        Alert(
          mandate="m",
          revision=1,
          key="k1",
          reason="action",
          text="Choose option",
          recommend="Pick A",
          without="Wait",
          card=Some("ask:app#1@20"),
        ),
        "m",
      )
      assert_true(good_alert is Handoff(body="{\"prepared\":true}"))
      // Withdraw deletes following and marks prepared submissions containing m as withdrawn.
      withdraw(tx, "m")
      let st = tx.query(
        "SELECT status FROM submissions WHERE key='digest:2026-12-19'",
        [],
      )[0].text(0)
      assert_eq(st, "withdrawn")
      assert_true(
        tx.query("SELECT 1 FROM following WHERE id='m'", []).is_empty(),
      )
    })
    |> ignore
  })
}

///|
async test "review labels/status and explore policy/resolutions enforce invariants" {
  @scratch.with_dir("review-explore-wbtest", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    assert_eq(review_label("m", 3), "moontractor review m turn 3")
    let raw =
      #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c"],"order":"validate","priority":"normal","mode":"ongoing","status":"waiting","next":"n","evidence":[],"rounds":0}
    store.write(dry_run=false, tx => {
      assert_true(explore(tx, "m", "on") is Some(Refused(..)))
      tx.execute(
        "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{}',?)",
        [Text(raw)],
      )
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore) VALUES('m',NULL,NULL,1,'act',0,0)",
        [],
      )
      assert_true(explore(tx, "m", "bogus") is Some(Refused(..)))
      assert_true(explore(tx, "m", "on") is None)
      assert_true(explore(tx, "m", "proactive") is None)
      assert_true(explore(tx, "m", "off") is None)
      // Review display with and without assigned block.
      tx.execute(
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,rules) VALUES('m','unix:///s','h','s1','b1','codex','c1',0,'bound',1)",
        [],
      )
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome,origin,review_label,review_block,review_file,review_until) VALUES(4,'m',1,'j',1,'review',0,0,'reviewing',1,'lbl',NULL,'/tmp/r',100)",
        [],
      )
      assert_true(reviewing(tx, 4).contains("being looked up in Rex"))
      tx.execute("UPDATE attempts SET review_block='b-rev' WHERE turn=4", [])
      assert_true(reviewing(tx, 4).contains("block focus b-rev"))
      assert_true(reviewing(tx, 99) == "turn 99 is an independent review")
      unlaunched(tx, "m", 1, "rex failed")
      assert_true(
        tx.query("SELECT why FROM enrollment WHERE id='m'", [])[0]
        .text(0)
        .contains("rex failed"),
      )
      // Problems and resolutions invariants.
      tx.execute(
        "INSERT INTO problems(id,problem,status,fact,failed,failures,reviewed,turn) VALUES('m','p1','open','f1','bad',1,0,1)",
        [],
      )
      tx.execute(
        "INSERT INTO problems(id,problem,status,fact,failed,failures,reviewed,turn) VALUES('m','p2','open','f2',NULL,0,0,1)",
        [],
      )
      assert_eq(problems_of(tx, "m").length(), 2)
      let ok = resolutions(
        tx,
        "m",
        {
          "resolved_problems": [
            { "problem": "p1", "fact": "fixed p1" },
            { "problem": "p2", "fact": "fixed p2" },
          ],
        },
        exploring=true,
      )
      assert_true(ok is Ok(m) && m.length() == 2)
      assert_true(
        resolutions(
          tx,
          "m",
          { "resolved_problems": [{ "problem": "p1", "fact": "f" }] },
          exploring=false,
        )
        is Err(_),
      )
      assert_true(
        resolutions(
          tx,
          "m",
          {
            "resolved_problems": [
              { "problem": "p1", "fact": "same" },
              { "problem": "p2", "fact": "same" },
            ],
          },
          exploring=true,
        )
        is Err(_),
      )
      assert_true(
        resolutions(
          tx,
          "m",
          { "resolved_problems": [{ "problem": "unknown", "fact": "f" }] },
          exploring=true,
        )
        is Err(_),
      )
      assert_true(
        resolutions(
          tx,
          "m",
          {
            "problem": "p1",
            "resolved_problems": [{ "problem": "p1", "fact": "f" }],
          },
          exploring=true,
        )
        is Err(_),
      )
    })
    |> ignore
  })
}
