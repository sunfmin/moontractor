///|
async test "mandate lifecycle, compare verdicts, totals, claim/valid and measured_lead work end to end in SQLite" {
  @scratch.with_dir("mandate-wbtest", async fn(root) {
    let store = @db.open(
      "\{root}/moontractor.db",
      migrations=@core.migrations,
      tables~,
    )
    defer store.close()
    // Blank key refused; Show on missing mandate refused.
    assert_true(
      mandate(
        store,
        Create(
          id="m",
          key="  ",
          dry_run=false,
          words="w",
          outcome="o",
          scope="s",
          criterion=["c1"],
          priority=None,
          mode=None,
          deadline=None,
          notify_only=false,
          next="n",
        ),
      )
      is Refused(faults=[{ code: Usage, .. }], ..),
    )
    assert_true(
      mandate(store, Show(id="missing"))
      is Refused(faults=[{ code: Conflict, .. }], ..),
    )
    assert_true(
      mandate(store, History(id="m", since=-1))
      is Refused(faults=[{ code: Usage, .. }], ..),
    )
    let create : @core.MandateVerb = Create(
      id="m",
      key="k1",
      dry_run=false,
      words="w",
      outcome="o",
      scope="s",
      criterion=["c1"],
      priority=Some("high"),
      mode=Some("ongoing"),
      deadline=None,
      notify_only=false,
      next="n",
    )
    let created = mandate(store, create)
    assert_true(created is Handoff(..))
    // Same key + same request returns unchanged; same key + different request conflicts.
    assert_true(
      mandate(store, create) is Handoff(body~) &&
      body.contains("\"changed\":false"),
    )
    assert_true(
      mandate(store, Pause(id="m", key="k1", revision=1, dry_run=false))
      is Refused(faults=[{ code: Conflict, .. }], ..),
    )
    assert_true(mandate(store, List) is Handoff(..))
    assert_true(mandate(store, Show(id="m")) is Handoff(..))
    assert_true(mandate(store, History(id="m", since=0)) is Handoff(..))
    // Record 5 paired timings showing clear improvement, then steer resets series.
    let rep = (rev : Int32, key : String, b : String, a : String) => {
      mandate(
        store,
        Report(
          id="m",
          key~,
          revision=rev,
          dry_run=false,
          next="n",
          status="ready",
          fact="f-\{key}",
          reference=Some("bench"),
          check=None,
          validation=None,
          withdraw=None,
          failed=None,
          hypothesis=None,
          before=Some(b),
          after=Some(a),
          timing=Some("work"),
          resources=None,
          quality=Some("equal"),
          unknowns=None,
        ),
      )
    }
    store.read(tx => {
      assert_true(
        compare(tx, "m") is Handoff(body~) && body.contains("insufficient"),
      )
    })
    for i in 1..<=5 {
      assert_true(rep(i, "r\{i}", "10.0", "2.0") is Handoff(..))
    }
    store.read(tx => {
      assert_true(
        compare(tx, "m") is Handoff(body~) && body.contains("improvement"),
      )
    })
    assert_true(
      mandate(
        store,
        Steer(
          id="m",
          key="steer1",
          revision=6,
          dry_run=false,
          words="w2",
          outcome="o2",
          scope="s",
          criterion=["c1"],
          priority=None,
          mode=None,
          deadline=None,
          notify_only=false,
          allow_validation=false,
          clear_deadline=false,
          next="n2",
        ),
      )
      is Handoff(..),
    )
    store.read(tx => {
      assert_true(
        compare(tx, "m") is Handoff(body~) && body.contains("insufficient"),
      )
    })
    // Manual waiting report parks enrollment; claim/valid/totals/signals_of/measured_lead.
    let job_id = @jobs.queue(store, Json::object({}))
    @jobs.run(store, Some(job_id), pid=@jobs.pid(), (job, _) => {
      store.write(dry_run=false, tx => {
        tx.execute(
          "INSERT INTO enrollment(id,budget,seconds,revision,due,phase,changed,explore) VALUES('m',NULL,NULL,7,0,'act',0,2)",
          [],
        )
        tx.execute(
          "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,bound,state,rules,shown) VALUES('m','unix:///s','h','s1','b1','codex','c1',0,'live',1,'shown')",
          [],
        )
        tx.execute(
          "INSERT INTO signals(id,kind,key,samples,base,opened,offered,episodes,observed) VALUES('m','latency','rex ~2^4B','[900]',10,5,NULL,1,'{\"in_a_row\":5,\"median_ms\":900,\"baseline_ms\":10}')",
          [],
        )
        tx.execute(
          "INSERT INTO signals(id,kind,key,samples,base,opened,offered,episodes,observed) VALUES('m','repeated','rex whoami','[2]',NULL,5,NULL,1,'{\"in_a_row\":3,\"repeats\":2}')",
          [],
        )
        tx.execute(
          "INSERT INTO signals(id,kind,key,samples,base,opened,offered,episodes,observed) VALUES('m','stalled','linked','[1]',NULL,5,NULL,1,'{\"in_a_row\":3}')",
          [],
        )
        assert_eq(signals_of(tx, "m").length(), 3)
        assert_true(
          measured_lead(tx, "m", measured_why("latency", "rex ~2^4B", 1), false)
          is Some(_),
        )
        assert_true(
          measured_lead(
            tx,
            "m",
            measured_why("repeated", "rex whoami", 1),
            true,
          )
          is Some(_),
        )
        assert_true(
          measured_lead(tx, "m", measured_why("stalled", "linked", 1), false)
          is Some(_),
        )
      })
      |> ignore
      let claimed = claim(job).unwrap()
      store.read(tx => {
        assert_true(claimed.valid(tx))
        assert_true(totals(tx) is [{ "id": "m", .. }])
      })
      // Advancing revision invalidates claimed turn.
      store.write(dry_run=false, tx => {
        append(
          tx,
          Report(
            id="m",
            key="owner-wait",
            revision=7,
            dry_run=false,
            next="wait",
            status="waiting",
            fact="manual wait",
            reference=None,
            check=None,
            validation=None,
            withdraw=None,
            failed=None,
            hypothesis=None,
            before=None,
            after=None,
            timing=None,
            resources=None,
            quality=None,
            unknowns=None,
          ),
          "m",
          "owner-wait",
          manual=true,
        )
        |> ignore
        assert_false(claimed.valid(tx))
        assert_true(
          tx.query("SELECT due FROM enrollment WHERE id='m'", [])[0].is_null(0),
        )
      })
      |> ignore
      Json::null()
    })
    |> ignore
  })
}
