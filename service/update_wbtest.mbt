///|
test "the turn command a conversation is shown names no home directory, and no default store" {
  let env = { "HOME": "/Users/someone" }
  let installed = "/Users/someone/homebrew/bin/moontractor"
  // Found on the PATH: by its name; the default store needs no --db.
  assert_eq(
    spelled(
      installed,
      Some(installed),
      "/Users/someone/.local/share/moontractor/moontractor.db",
      env,
    ),
    "moontractor runner",
  )
  // A dedicated store, and a build off the PATH: from the home.
  assert_eq(
    spelled(installed, None, "/Users/someone/work/a store.db", env),
    "~/homebrew/bin/moontractor --db ~/'work/a store.db' runner",
  )
  // The runner's own MOONTRACTOR_DB is no default the conversation has.
  env["MOONTRACTOR_DB"] = "/tmp/x.db"
  assert_eq(
    spelled(installed, Some(installed), "/tmp/x.db", env),
    "moontractor --db /tmp/x.db runner",
  )
}

///|
test "a linked change is each topic that moved past churn, and each new comment by its author, wherever it is" {
  let before = "m app#1 working — owner: First look.\nm app#2 ready"
  let now = "m app#1 landing — owner: The fix is in R18.\nm app#2 closed landed as abc"
  let topics = moved("m", now, Some(before))
  assert_true(
    topics
    is [
      {
        link: "app#1",
        state: None,
        comments: [("owner", "The fix is in R18.")],
        unshown: Some(0),
        cut: false,
        places: [0],
        routine: 0,
      },
      {
        link: "app#2",
        state: Some("closed landed as abc"),
        comments: [],
        unshown: Some(0),
        cut: false,
        places: [],
        routine: 0,
      },
    ],
  )
  assert_true(moved("m", before, Some(before)).is_empty())
  assert_true(
    moved("m", "m app#2 ready", None)
    is [
      {
        link: "app#2",
        state: Some("ready"),
        comments: [],
        unshown: Some(0),
        cut: false,
        places: [],
        routine: 0,
      },
    ],
  )
  assert_eq(spoken(true, 900L), "15 分钟")
  assert_eq(spoken(false, 3600L), "1 hour")
  assert_eq(spoken(false, 172800L), "2 days")
  assert_eq(sentence(true, "已装好"), "已装好。")
  assert_eq(sentence(false, "done."), "done.")
  assert_eq(sentence(false, "done"), "done.")
  assert_eq(quote(true, "R18"), "「R18」")
  assert_eq(quote(false, "R18"), "“R18”")
}

///|
test "the runner invoked by a bare name is the one on the PATH, a path is made absolute" {
  assert_eq(invoked("moontractor"), "moontractor")
  assert_eq(invoked("/opt/bin/moontractor"), "/opt/bin/moontractor")
  assert_true(invoked("./moontractor").has_suffix("/moontractor"))
  assert_true(invoked("./moontractor").has_prefix("/"))
}

///|
test "every comment a topic gained since the conversation's last update is told, in order, and those not shown are counted" {
  let said = [
    ("owner", "one"),
    ("owner", "two — and more"),
    ("felix", "three\nlines"),
    ("owner", "four"),
  ]
  let line = (n : Int32) => "m app#1 working" + noted(said[:n].to_owned(), 600)
  assert_eq(
    line(4),
    "m app#1 working — #2 owner: two — and more — #3 felix: three lines — #4 owner: four",
  )
  // Two comments in one wake: both, in order.
  assert_true(
    moved("m", line(3), Some(line(1)))
    is [
      {
        comments: [("owner", "two — and more"), ("felix", "three lines")],
        places: [2, 3],
        unshown: Some(0),
        ..
      },
    ],
  )
  // Four since the last update, three shown: the first is counted.
  assert_true(
    moved("m", line(4), Some("m app#1 working"))
    is [{ comments: [_, _, ("owner", "four")], unshown: Some(1), .. }],
  )
  // A line kept before places were: what follows its comment is new.
  assert_true(
    moved("m", line(4), Some("m app#1 working — felix: three lines"))
    is [{ comments: [("owner", "four")], unshown: Some(0), .. }],
  )
  // Bounded: the newest kept, cut and marked so, when nothing else fits;
  // told with the rest's place, in the conversation's language.
  let tight = noted(said, 15)
  assert_eq(tight, " — #4 own…[cut]")
  let cut = noted([("owner", "measure P95 latency")], 24)
  assert_true(moved("m", "m app#1 working" + cut, None) is [{ cut: true, .. }])
  assert_true(
    moved("m", "m app#1 working" + noted([("owner", "wait…")], 24), None)
    is [{ comments: [("owner", "wait…")], cut: false, .. }],
  )
  let short = (zh : Bool) => {
    wrote(zh, {
      link: "app#1",
      state: None,
      comments: [("owner", "measure P95")],
      unshown: Some(0),
      cut: true,
      places: [],
      routine: 0,
    })
  }
  assert_eq(
    short(false),
    "the owner wrote on app#1: “measure P95…”, the end of the last cut off here (`factorium issue show app 1`)",
  )
  assert_eq(
    short(true),
    "对方在 app#1 上写道：「measure P95…」，最后一条的结尾在这里被截掉了（`factorium issue show app 1`）",
  )
  let told = wrote(false, {
    link: "app#1",
    state: None,
    comments: [("owner", "a"), ("owner", "b"), ("felix", "c")],
    unshown: Some(2),
    cut: false,
    places: [],
    routine: 0,
  })
  assert_eq(
    told, "the owner wrote on app#1: “a”, “b”, then felix: “c”, 2 earlier comments there not shown here (`factorium issue show app 1`)",
  )
}

///|
test "a line kept before places were, whose comment has left the kept three, tells every one kept and points to the rest" {
  let said = [
    ("owner", "one"),
    ("owner", "a"),
    ("owner", "b"),
    ("owner", "c"),
    ("owner", "d"),
  ]
  let line = (n : Int32) => "m app#1 working" + noted(said[:n].to_owned(), 600)
  let old = Some("m app#1 working — owner: one")
  // Two new: the old comment is still kept, what follows it is new.
  assert_true(
    moved("m", line(3), old)
    is [{ comments: [("owner", "a"), ("owner", "b")], unshown: Some(0), .. }],
  )
  // Three new: the old one at place 1 is before #2, the first kept, so
  // all three kept are new and none were left out.
  assert_true(
    moved("m", line(4), old)
    is [
      {
        comments: [("owner", "a"), ("owner", "b"), ("owner", "c")],
        unshown: Some(0),
        ..
      },
    ],
  )
  // Four new: the three kept are new, and one before them may be: how
  // many is not known, so none is counted and the full read is named.
  let four = moved("m", line(5), old)
  assert_true(
    four
    is [
      {
        comments: [("owner", "b"), ("owner", "c"), ("owner", "d")],
        unshown: None,
        ..
      },
    ],
  )
  assert_eq(
    wrote(false, four[0]),
    "the owner wrote on app#1: “b”, “c”, “d”, earlier comments there may not be shown here (`factorium issue show app 1`)",
  )
  assert_eq(
    wrote(true, four[0]),
    "对方在 app#1 上写道：「b」，「c」，「d」，那里可能还有更早的留言没列出（`factorium issue show app 1`）",
  )
  // The whole history kept and the old comment not in it: which is new is
  // not known, so the newest alone is told, as before.
  assert_true(
    moved("m", line(3), Some("m app#1 working — owner: gone"))
    is [{ comments: [("owner", "b")], unshown: Some(0), .. }],
  )
  // The old comment kept cut as the newest is still the old comment.
  let long = "measure P95 latency on the bench"
  assert_true(
    moved(
      "m",
      "m app#1 working" + noted([("owner", long)], 30),
      Some("m app#1 working — owner: " + long),
    ).is_empty(),
  )
}

///|
test "a line of linked evidence keeps its comments within its room, the head's characters taken from it" {
  // A newer comment that fits ends the line; an older one too long for
  // what is left is dropped, not cut.
  let said = [
    ("owner", "an older comment far too long to fit"),
    ("felix", "ok"),
  ]
  assert_eq(noted(said, 20), " — #2 felix: ok")
  // No room for a cut: nothing.
  assert_eq(noted(said, 1), "")
  // The head counts against the line's room: the comment is cut to fit.
  let head = String::make(588, 'x')
  let line = "m " + linked_line("m", head, [("owner", "hello there")])
  assert_eq(line.iter().count(), line_room)
  assert_true(line.has_suffix(cut_mark), msg=line)
}

///|
test "a comment on a line kept before places were, the first the conversation hears of, counts none unshown" {
  assert_eq(
    unheard([(0, "felix", "hi")], None),
    ([(0, "felix", "hi")], Some(0)),
  )
  assert_eq(
    unheard([(3, "felix", "hi")], None),
    ([(3, "felix", "hi")], Some(2)),
  )
}

///|
test "a worker's or the watch's note among new comments is counted, never told, and a person's word is" {
  let before = "m app#1 working — #1 owner: First look."
  let now = "m app#1 working — #1 owner: First look. — #2 worker w1: Decided: x — #3 watch: on track — #4 owner: also Windows"
  let topics = moved("m", now, Some(before))
  assert_true(
    topics is [{ comments: [("owner", "also Windows")], routine: 2, .. }],
  )
  let told = wrote(false, topics[0])
  assert_true(
    told.contains("2 routine notes of workers or the watch not shown here"),
    msg=told,
  )
  assert_false(told.contains("on track"), msg=told)
  // Routine notes alone, and no new state: nothing to tell.
  let quiet = "m app#1 working — #1 owner: First look. — #2 watch: on track"
  assert_true(moved("m", quiet, Some(before)).is_empty())
}

///|
test "render_message formats a StoryFrame in-process without SQLite" {
  let b : @core.Brief = brief(
    (
      #|{"id":"m","revision":1,"words":"Check latency","direction":"Check latency","outcome":"Latency measured","scope":"Local","criteria":["Measure"],"order":"validate","priority":"normal","mode":"finite","status":"ready","next":"Run benchmark","evidence":[],"rounds":0}
    ),
    0L,
  )
  let frame : StoryFrame = {
    brief: b,
    due_reason: ready_work_why,
    await_named: None,
    zh: false,
    intro: First,
    told: false,
    last: None,
    outcome: "",
    news: [],
    given: false,
    planned: false,
    awaited: "",
    retold: false,
    locator: "moontractor runner turn m --turn 1",
    exploration_text: None,
    along: None,
    explores: false,
    requests: None,
  }
  let rendered = render_message(frame)
  assert_true(rendered.contains("carries mandate m: Latency measured."))
  assert_true(rendered.contains("Start with: Run benchmark."))
  assert_true(rendered.has_suffix("\n\n↳ moontractor runner turn m --turn 1"))
}

///|
test "what a review found, did and filed is told in either language, with no word of a permission, and that earlier limits are gone" {
  let b : @core.Brief = brief(
    (
      #|{"id":"m","revision":1,"words":"Check latency","direction":"Check latency","outcome":"Latency measured","scope":"Local","criteria":["Measure"],"order":"validate","priority":"normal","mode":"finite","status":"ready","next":"Run benchmark","evidence":[],"rounds":0}
    ),
    0L,
  )
  let answer : Json = {
    "review": "only warm reads",
    "observation": "a cold read printed 0 rows",
    "acted": "wrote the replay",
    "filed": [{ "status": "done", "detail": "opened app#3" }],
  }
  for zh in [false, true] {
    let told = render_message({
      brief: b,
      due_reason: ready_work_why,
      await_named: None,
      zh,
      intro: First,
      told: false,
      last: None,
      outcome: "",
      news: [Review(answer)],
      given: false,
      planned: false,
      awaited: "",
      retold: true,
      locator: "turn 1",
      exploration_text: None,
      along: None,
      explores: false,
      requests: None,
    })
    for
      part in [
        "only warm reads", "a cold read printed 0 rows", "wrote the replay", "opened app#3",
      ] {
      assert_eq(told.split(part).count(), 2, msg=told)
    }
    for
      part in (if zh {
        [
          "一次独立评审", "不要重做", "先前几轮提到的限制不再适用",
        ]
      } else {
        [
          "An independent review", "not to be done again", "Limits earlier turns named no longer hold",
        ]
      }) {
      assert_true(told.contains(part), msg=told)
    }
    // A test it did not name is not made up.
    assert_false(told.contains("\"\""), msg=told)
  }
}

///|
test "parse_json, first_line, parse_report and split_evidence_line handle edge cases" {
  assert_true(parse_json("{bad") is Null)
  assert_eq(first_line("  first line\nsecond line\n"), "first line")
  assert_eq(first_line("  \n"), "")
  assert_eq(
    parse_report("{\"fact\":\"ok\",\"extra\":1,\"nested\":{}}").stringify(),
    "{\"fact\":\"ok\"}",
  )
  assert_eq(parse_report("not json").stringify(), "{}")
  assert_eq(
    split_evidence_line("m", "m app#1 working — #1 owner: hi"),
    ("app#1 working", "#1 owner: hi"),
  )
  assert_eq(split_evidence_line("m", "m app#1 ready"), ("app#1 ready", ""))
}

///|
test "evidence state_said, comments_in, unheard, churn, head_of and linked_text cover edge cases" {
  assert_eq(
    state_said(false, "closed landed as abc123 #2 landed #3"),
    Some("has landed and the #2 it waits for has landed and still waits for #3"),
  )
  assert_eq(
    state_said(true, "closed landed as abc123 #2 landed #3"),
    Some("已合入，它等的 #2 已合入，还在等 #3"),
  )
  assert_eq(state_said(false, "awaiting cut"), Some("waits for a release cut"))
  assert_true(state_said(false, "mystery") is None)
  assert_true(state_said(false, "working elsewhere") is None)
  assert_eq(head_of("app#1 working — #1 owner: hi"), "app#1 working")
  assert_eq(head_of("app#1 working"), "app#1 working")
  assert_true(churn("working #1", "landing #1"))
  assert_false(churn("working #1", "closed #1"))
  assert_false(churn("working #1", "landing #2"))
  assert_eq(linked_text({ "linked": "a" }), Some("a"))
  assert_eq(linked_text({ "linked": ["b"] }), Some("b"))
  assert_true(linked_text({}) is None)
  assert_eq(comments_in("alice: legacy"), [(0, "alice", "legacy")])
  assert_eq(comments_in("#1 bob: first — second — #x nope"), [
    (1, "bob", "first — second — #x nope"),
  ])
  let current = [(2, "a", "two"), (3, "b", "three")]
  assert_eq(unheard(current, Some((0, "x", "gone"))).1, Some(0))
  assert_eq(
    unheard([(3, "a", "three"), (4, "b", "four")], Some((0, "x", "gone"))).1,
    None,
  )
  assert_eq(
    unheard([(1, "a", "one"), (2, "b", "two")], Some((0, "x", "gone"))).0,
    [(2, "b", "two")],
  )
  assert_eq(
    unheard(
      [(1, "a", "prefix…[cut]"), (2, "b", "two")],
      Some((0, "a", "prefix and more")),
    ).0,
    [(2, "b", "two")],
  )
}

///|
async test "Turn::awaited and Turn::load_story derive intro, news and awaited fallback from SQLite" {
  let store = migrated()
  defer store.close()
  let raw =
    #|{"id":"m","revision":2,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c"],"order":"validate","priority":"normal","mode":"ongoing","status":"ready","next":"n","evidence":[],"rounds":0}
  let job_id = @jobs.queue(store, Json::object({}))
  @jobs.run(store, Some(job_id), pid=@jobs.pid(), (job, _) => {
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{\"verb\":\"report\",\"fact\":\"owner update\"}',?)",
        [Text(raw)],
      )
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore,why,awaited) VALUES('m',NULL,NULL,1,'unblock',0,1,?, 'mt 1.2')",
        [Text(came_why("installed:mt>=1.2", "mt 1.2"))],
      )
      tx.execute(
        "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,rules,turns) VALUES('m','unix:///s','h','s1','b1','codex','c1',0,'live',1,0)",
        [],
      )
      tx.execute(
        "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,origin,context,detail) VALUES(1,'m',1,'1',1,'act',0,0,10,'progress',1,'{\"linked\":\"m app#1 working\"}','{\"fact\":\"prev\"}')",
        [],
      )
      let plan = plan_for(tx, "m").unwrap()
      let turn : Turn = { plan, number: 2, job, }
      assert_eq(turn.awaited(tx, Some({ "await": "owner" })), "owner")
      assert_eq(turn.awaited(tx, None), "installed:mt>=1.2")
      let o = bound(tx, "m").unwrap()
      let f1 = turn.load_story(
        tx,
        details={ "linked": "m app#1 closed" },
        fresh=true,
        origin=o,
        retold=false,
        locator="mt runner turn m --turn 2",
        together=None,
        read="",
      )
      assert_true(f1.intro is Rebound)
      assert_true(f1.news.iter().any(n => n is Installed(_)))
      assert_true(f1.news.iter().any(n => n is Reported("owner update")))
      assert_true(f1.news.iter().any(n => n is Linked(_)))
      let f2 = turn.load_story(
        tx,
        details=Map([]),
        fresh=false,
        origin={ ..o, turns: 1, },
        retold=false,
        locator="mt runner turn m --turn 2",
        together=None,
        read="",
      )
      assert_true(f2.intro is Continue)
    })
    |> ignore
    Json::null()
  })
  |> ignore
}
