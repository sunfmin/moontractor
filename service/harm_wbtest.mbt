///|
/// Words of another mandate no count may carry.
const SECRET : String = "zebra lawsuit"

///|
/// Mandate `id`, `words` its owner's, waiting on its owner and exploring, its
/// origin in checkout `project`.
fn followed(
  tx : @db.Tx,
  id : String,
  project : String,
  words~ : String = "w",
) -> Unit raise {
  guard ToJson::to_json(waiting_brief(id)) is Object(b) else {
    fail("no brief")
  }
  b["words"] = Json::string(words)
  b["criteria"] = [Json::string("faster \{words}"), Json::string("sound")]
  tx.execute(
    "INSERT INTO history(id,key,at,request,brief) VALUES(?,'k',0,'{}',?)",
    [Text(id), Text(Json::object(b).stringify())],
  )
  tx.execute(
    "INSERT INTO enrollment(id,revision,phase,changed,explore,awaits,why) VALUES(?,1,'explore',0,2,'owner',?)",
    [Text(id), Text(waiting_await_prefix + "owner")],
  )
  tx.execute(
    "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,rules,checkout) VALUES(?1,'unix:///s','h','s1','b-'||?1,'codex','c-'||?1,0,'bound',1,?2)",
    [Text(id), Text(project)],
  )
}

///|
/// `n` questions mandate `id`'s reports gave in the last days, `state` now.
fn gave(tx : @db.Tx, id : String, n : Int32, state : String) -> Unit raise {
  for i in 0..<n {
    tx.execute(
      "INSERT INTO backlog(id,source,question,why,evidence,terms,value,cost,state,seen) VALUES(?,'agent',?,'','','',1,1,?,?)",
      [
        Text(id),
        Text("\{state} \{i} \{SECRET}"),
        Text(state),
        Int64(@jobs.clock(tx) - 86400000L),
      ],
    )
  }
}

///|
/// `n` messages mandate `id` answered, each `outcome`, from turn `from` on.
fn messages(
  tx : @db.Tx,
  id : String,
  from : Int32,
  n : Int32,
  outcome : String,
  detail~ : String = "{}",
) -> Unit raise {
  let at = @jobs.clock(tx) - 86400000L
  for i in 0..<n {
    tx.execute(
      "INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,detail,context) VALUES(?,?,1,'j',0,'unblock',?3,?3,?3,?,?,'{}')",
      [Int(from + i), Text(id), Int64(at), Text(outcome), Text(detail)],
    )
  }
}

///|
const NOW : Int64 = 2000000000L

///|
/// What mandate `id` is asked next, its key: free, and looked at anew.
fn next_key(tx : @db.Tx, id : String) -> String raise {
  tx.execute(
    "UPDATE enrollment SET due=NULL,chosen=NULL,wake_kind=NULL,why=? WHERE id=?",
    [Text(waiting_await_prefix + "owner"), Text(id)],
  )
  offer(tx, id)
  match chosen_json(tx, id) {
    Some({ "source": "measured", .. }) => "measured"
    Some(c) =>
      if field(c, "key") == "" {
        field(c, "question")
      } else {
        field(c, "key")
      }
    None => ""
  }
}

///|
async test "harm to a mandate goes before a cost of the machinery and before what is queued, the greatest first, each once until it doubles; only the mandate that improves Moon Tractor is asked" {
  with_store(tx => {
    clock(tx, NOW)
    followed(tx, "self", @core.binary)
    followed(tx, "busy", "app", words=SECRET)
    gave(tx, "busy", 3, "refused")
    messages(tx, "busy", 1, 6, "unchanged")
    for id in ["self", "busy"] {
      queue(tx, id, { ..lead_on("", "is the socket reopened", ""), value: 2, })
      tx.execute(
        "INSERT INTO signals(id,kind,key,samples,base,opened,episodes) VALUES(?,'latency','rex do ~2^8B','[900]',10,5,1)",
        [Text(id)],
      )
    }
    assert_eq(next_key(tx, "busy"), "measured")
    // One that explores on evidence alone is asked of none.
    tx.execute("UPDATE enrollment SET explore=1 WHERE id='self'", [])
    assert_eq(next_key(tx, "self"), "measured")
    tx.execute("UPDATE enrollment SET explore=2 WHERE id='self'", [])
    let tell = (key : String) => {
      assert_eq(next_key(tx, "self"), key)
      let said = chosen_said(tx, "self", false).unwrap() +
        chosen_said(tx, "self", true).unwrap()
      assert_false(said.contains(SECRET), msg=said)
      // Not put off by the anomaly on a later pass.
      offer(tx, "self")
      assert_true(chosen_json(tx, "self") is Some(c) && field(c, "key") == key)
      let why = tx.query("SELECT why FROM enrollment WHERE id='self'", [])[0].text(
        0,
      )
      told_question(tx, "self", why, 90)
    }
    tell("runner:harm:busy:lost")
    tell("runner:harm:busy:idle")
    assert_eq(next_key(tx, "self"), "measured")
    // One more is the same harm; twice as many is another.
    gave(tx, "busy", 5, "refused")
    tell("runner:harm:busy:lost")
    assert_eq(next_key(tx, "self"), "measured")
  })
}

///|
async test "a waiting mandate that improves Moon Tractor finds harm to another within the hour, with nothing of its own moved" {
  with_store(tx => {
    clock(tx, NOW)
    followed(tx, "self", @core.binary)
    followed(tx, "busy", "app")
    tx.execute("UPDATE enrollment SET looked=? WHERE id='self'", [Int64(NOW)])
    gave(tx, "busy", 1, "refused")
    look_for_harm(tx)
    assert_true(chosen_json(tx, "self") is None)
    clock(tx, NOW + HARM_LOOK_MS)
    look_for_harm(tx)
    assert_true(
      chosen_json(tx, "self") is Some({ "key": "runner:harm:busy:lost", .. }),
    )
  })
}

///|
async test "the harm to every mandate is counted by its kind, the greatest first and before any cost, with no word of a mandate's" {
  with_store(tx => {
    clock(tx, NOW)
    followed(tx, "busy", "app", words=SECRET)
    followed(tx, "calm", "lib")
    // A start is no harm: too few messages, too little moved nothing.
    messages(tx, "calm", 1, SETTLED_IN - IDLE_AT, "waiting")
    messages(tx, "calm", 30, IDLE_AT - 1, "unchanged")
    messages(tx, "busy", 100, 15, "waiting")
    messages(tx, "busy", 120, 5, "unchanged")
    messages(
      tx,
      "busy",
      130,
      1,
      "waiting",
      detail=Json::object({
        "hindered": hindered([
          { "way": "late", "what": Json::string(SECRET) },
          { "way": Json::string(SECRET) },
          "no entry",
        ]),
      }).stringify(),
    )
    gave(tx, "busy", 2, "refused")
    gave(tx, "busy", 1, "open")
    // Given again since, and told: not lost.
    tx.execute(
      "INSERT INTO backlog(id,source,question,why,evidence,terms,value,cost,state,seen) SELECT id,source,question,why,evidence,terms,1,1,'tried',seen FROM backlog WHERE state='refused' LIMIT 1",
      [],
    )
    // Of leads about architecture, an ordinary one is never late: it goes only
    // with work on its problem.
    for i, value in [1, 2, 2] {
      tx.execute(
        "INSERT INTO backlog(id,source,question,why,evidence,terms,value,cost,state,seen,architecture) VALUES('busy','agent',?,'','','',?,1,'open',?,'the check')",
        [Text("structure \{i}"), Int(value), Int64(NOW - 86400000L)],
      )
    }
    turn_worse(tx, "busy", "sound", turned_worse, {})
    // Told in time, late, and not yet.
    for told in ["\{NOW - 990000L}", "\{NOW - 100000L}", "NULL"] {
      tx.execute(
        "INSERT INTO stops(id,at,told) VALUES('busy',\{NOW - 1000000L},\{told})",
        [],
      )
    }
    tx.execute(
      "INSERT INTO signals(id,kind,key,samples,base,opened,episodes) VALUES('calm','repeated',?,'[2]',NULL,5,1)",
      [Text("rex do \{SECRET}")],
    )
    guard harms_read(tx) is Handoff(body~) else { fail("no answer") }
    assert_false(body.contains("zebra"), msg=body)
    guard @json.parse(body) is { "next": Array(next), .. } else { fail(body) }
    assert_eq(
      next.map(h => {
        (
          label(h, "mandate"),
          label(h, "harm") + label(h, "cost"),
          label(h, "count"),
          label(h, "of"),
        )
      }),
      [
        ("busy", "worse", "1", "2"),
        ("busy", "unmeasured", "1", "2"),
        ("busy", "stopped_late", "2", "3"),
        ("busy", "lost", "1", "7"),
        ("busy", "starved", "3", "4"),
        ("busy", "hindered", "1", "21"),
        ("busy", "idle", "5", "21"),
        ("calm", "repeated", "", ""),
      ],
      msg=body,
    )
    assert_true(
      next[5] is { "ways": ["late", "other"], "numbers": [130], .. },
      msg=body,
    )
  })
}

///|
async test "a criterion observed of late is measured, one observed long ago is not" {
  with_store(tx => {
    clock(tx, NOW)
    followed(tx, "busy", "app")
    let observe = (criterion : String, at : Int64) => {
      observe_goal(
        tx,
        "busy",
        criterion,
        "m\{at}",
        at,
        value=None,
        subject=None,
        met=false,
      )
    }
    observe("sound", 10L)
    assert_false(unread(tx, "busy", "sound"))
    assert_true(unread(tx, "busy", "faster w"))
    for i in 0..<10 {
      assert_false(unread(tx, "busy", "sound"), msg=i.to_string())
      observe("faster w", 11L + i.to_int64())
    }
    assert_true(unread(tx, "busy", "sound"))
  })
}

///|
async test "work the next step waits for that stopped is told by the turn that began after it, never by a question" {
  with_store(tx => {
    clock(tx, NOW)
    followed(tx, "busy", "app")
    messages(tx, "busy", 1, 1, "delivered")
    tx.execute("UPDATE attempts SET started=?", [Int64(NOW)])
    stopped_now(tx, "busy")
    clock(tx, NOW + 5L)
    stopped_now(tx, "busy")
    let told = () => {
      tx
      .query("SELECT told FROM stops ORDER BY serial", [])
      .map(r => opt_int64(r, 0))
    }
    told_stops(tx, "busy", lead_why("q"), 1)
    assert_eq(told(), [None, None])
    told_stops(tx, "busy", linked_evidence_prefix, 1)
    assert_eq(told(), [Some(NOW + 5L), None])
  })
}

///|
async test "a conversation is asked what got in its way in its mandate's language" {
  let store = migrated()
  defer store.close()
  in_job(store, job => {
    store.write(dry_run=false, tx => {
      clock(tx, NOW)
      followed(tx, "english", "app")
      followed(tx, "chinese", "app", words="验证发布")
      for i, id in ["english", "chinese"] {
        messages(tx, id, 1 + i * 100, SETTLED_IN, "waiting")
        let plan = plan_for(tx, id).unwrap()
        let turn : Turn = {
          plan: { ..plan, due_reason: linked_evidence_prefix, },
          number: 500 + i,
          job,
        }
        let asked = turn.ask_hindered(tx, Map([])).unwrap()
        assert_eq(chinese(asked), id == "chinese", msg=asked)
      }
    })
    |> ignore
  })
}
