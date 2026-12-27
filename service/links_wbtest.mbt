///|
test "an ask, a stuck or a trouble that stays what it was gains nothing" {
  let asking = action_of(ask="approve the cut", done=false)
  assert_false(gained(asking, asking, progress=true))
  assert_true(gained(Json::null(), asking, progress=true))
  assert_false(gained(asking, action_of(done=false), progress=true))
}

///|
test "historical and live source validators, link helpers and gained transitions" {
  assert_true(positive("1") && positive("42"))
  assert_false(
    positive("") || positive("0") || positive("01") || positive("1a"),
  )
  assert_eq(issue_ref("my-repo.v2#12"), Some(("my-repo.v2", "12")))
  assert_true(
    issue_ref("-bad#1") is None &&
    issue_ref("app#0") is None &&
    issue_ref("app") is None,
  )
  assert_true(
    valid_source("local") &&
    historical_source("goal:7") &&
    historical_source("app#3"),
  )
  assert_false(historical_source("goal:0") || historical_source("bad"))
  assert_false(valid_source("goal:7") || valid_source("app#3"))
  assert_true(valid_source("crew:Test crew"))
  for s in ["crew:", "crew:  ", "crew:-flags", "crew:two\nlines", "other"] {
    assert_false(valid_source(s), msg=s)
  }
  assert_eq(wait_link("app", "#4@cut"), "app#4")
  assert_eq(wait_link("app", "other#5@cut"), "other#5")
  assert_eq(wait_link("app", "#9"), "app#9")
  assert_eq(reference({ "issue": "app#2" }), "app#2")
  assert_eq(reference({ "checkout": "app", "number": 3 }), "app#3")
  let one = action_of(people=["hi"], done=false)
  let two = action_of(people=["hi", "more"], done=false)
  assert_true(gained(one, two, progress=false))
  assert_false(gained(two, one, progress=false))
  let wait1 = action_of(blocked=["#1"], done=false)
  let wait2 = action_of(blocked=["#1", "#2"], done=false)
  assert_true(gained(wait1, wait2, progress=false))
  assert_false(gained(wait2, wait1, progress=false))
  let done = action_of(done=true)
  assert_true(gained(action_of(done=false), done, progress=true))
  assert_false(gained(action_of(done=false), done, progress=false))
}

///|
async test "Picture::recall and observe handle baselines, wakes, awaiting_installation and closed repairs" {
  try {
    let store = migrated()
    defer store.close()
    let raw =
      #|{"id":"m","revision":1,"words":"w","direction":"w","outcome":"o","scope":"s","criteria":["c"],"order":"validate","priority":"normal","mode":"ongoing","status":"waiting","next":"n","evidence":[],"rounds":0}
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO history(seq,id,key,at,request,brief) VALUES(1,'m','k1',0,'{}',?)",
        [Text(raw)],
      )
      tx.execute(
        "INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,explore) VALUES('m',NULL,NULL,1,'explore',0,1)",
        [],
      )
      tx.execute(
        "INSERT INTO following(id,source,digest,alerts) VALUES('m','app#1',0,0)",
        [],
      )
      // Stale cursor guard writes nothing.
      let stale = snapshot(tx, None, true)
      stale.cache["app#1"] = Json::object({})
      tx.execute("INSERT INTO tracker(slot,cursor,checked) VALUES(1,'c0',0)", [])
      tx.change(kind="noop", id="m", from=None, to=Some("x"))
      observe(tx, stale)
      assert_true(
        tx.query("SELECT observed FROM following WHERE id='m'", [])[0].is_null(
          0,
        ),
      )
      // Partial link marks retry=1 and keeps baseline NULL.
      let part = snapshot(tx, None, true)
      part.cache["app#1"] = Json::object({})
      part.partial.push("m")
      observe(tx, part)
      assert_eq(
        tx.query("SELECT retry FROM following WHERE id='m'", [])[0].int(0),
        1,
      )
      // First full read saves baseline and does not wake.
      let first = snapshot(tx, None, true)
      first.cache["app#1"] = Json::object({})
      first.add(
        "m",
        "app#1",
        3,
        "app#1 working",
        { "stage": "working" },
        material={ "stage": "working" },
        action=action_of(done=false),
      )
      observe(tx, first)
      assert_true(
        tx.query("SELECT wake FROM following WHERE id='m'", [])[0].is_null(0),
      )
      // Recall for legacy kept topic (material kept, no action) and newly seen member.
      let rec_pic = snapshot(tx, None, true)
      rec_pic.action.remove("m")
      rec_pic.evidence["m"] = "m app#1 working #2 — #1 alice: hello\nm app#9 working — #1 bob: prior"
      let legacy = rec_pic.recall(
        "m",
        "app#1",
        "app#1 working",
        [("#2", "app#2"), ("#3", "app#3")],
        [(1, "alice", "hello"), (2, "carol", "new")],
        _ => false,
      )
      assert_true(
        legacy is Some((true, [("#2", "app#2")], [(1, "alice", "hello")])),
      )
      let added = rec_pic.recall(
        "m",
        "app#4",
        "app#4 working",
        [("#2", "app#2"), ("#99", "app#99")],
        [(1, "bob", "prior"), (2, "dan", "fresh")],
        l => l == "app#2",
      )
      assert_true(
        added is Some((false, [("#2", "app#2")], [(1, "bob", "prior")])),
      )
      // Second read with new ask sets wake.
      let second = snapshot(tx, None, true)
      second.cache["app#1"] = Json::object({})
      second.add(
        "m",
        "app#1",
        0,
        "app#1 waiting_for_human need ok",
        { "stage": "ask" },
        material={ "stage": "ask" },
        action=action_of(ask="need ok", done=false),
      )
      observe(tx, second)
      assert_false(
        tx.query("SELECT wake FROM following WHERE id='m'", [])[0].is_null(0),
      )
      // Awaiting installation keeps landing quiet.
      tx.execute(
        "UPDATE enrollment SET awaits='installed:mt>=1.0' WHERE id='m'",
        [],
      )
      assert_true(awaiting_installation(tx, "m"))
      tx.execute("UPDATE following SET wake=NULL WHERE id='m'", [])
      let landing = snapshot(tx, None, true)
      landing.cache["app#1"] = Json::object({})
      landing.add(
        "m",
        "app#1",
        3,
        "app#1 closed",
        { "stage": "closed" },
        material={ "stage": "closed" },
        action=action_of(done=true),
      )
      observe(tx, landing)
      assert_true(
        tx.query("SELECT wake FROM following WHERE id='m'", [])[0].is_null(0),
      )
      // Repair read closed twice alike with no pending wake unfollows it.
      tx.execute(
        "INSERT INTO actions(key,id,turn,checkout,kind,issue,marker,status,prepared,followed) VALUES('r1','m',1,'app','open',8,'mk','done',0,1)",
        [],
      )
      let rep1 = snapshot(tx, None, true)
      rep1.cache["app#8"] = Json::object({})
      rep1.closed.insert("app#8")
      rep1.add(
        "m",
        "app#8",
        3,
        "app#8 closed",
        { "stage": "closed" },
        material={ "stage": "closed" },
        action=action_of(done=true),
      )
      observe(tx, rep1)
      tx.execute("UPDATE following SET wake=NULL WHERE id='m'", [])
      let rep2 = snapshot(tx, None, true)
      rep2.cache["app#8"] = Json::object({})
      rep2.closed.insert("app#8")
      rep2.add(
        "m",
        "app#8",
        3,
        "app#8 closed",
        { "stage": "closed" },
        material={ "stage": "closed" },
        action=action_of(done=true),
      )
      observe(tx, rep2)
      assert_eq(
        tx.query("SELECT followed FROM actions WHERE key='r1'", [])[0].int(0),
        0,
      )
    })
    |> ignore
  } catch {
    @db.Failed(why) => fail(why)
    e => raise e
  }
}

///|
test "a topic recalled from a store that kept no action stands alike when its line began alike" {
  let p : Picture = {
    told: [],
    cursor: "",
    briefs: [],
    sources: Map([]),
    origins: Map([]),
    repairs: Map([]),
    bears: Map([]),
    ties: Map([]),
    stirred: @set.Set([]),
    closed: @set.Set([]),
    digest: [],
    observed: Map([]),
    material: { "m": { "acme#7": "fp" } },
    action: Map([]),
    evidence: { "m": "m acme#7 open waiting on owner v1.2 — #1 alice: hi" },
    asked: Map([]),
    recalled: Map([]),
    fetch: @set.Set([]),
    partial: [],
    cache: Map([]),
    checked: 0L,
    at: 0L,
    seen: Map([]),
    items: [],
    unavailable: [],
    receipts: [],
    date: "",
    morning: false,
    slot: 1,
    position: None,
  }
  let same = told => {
    p.recall("m", "acme#7", told, [], [], _ => false).map(r => r.0)
  }
  assert_eq(same("acme#7 open waiting on owner"), Some(true))
  assert_eq(same("acme#7 open waiting on owner v1.2"), Some(true))
  assert_eq(same("acme#7 closed"), Some(false))
}
