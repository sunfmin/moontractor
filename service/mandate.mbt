///|
fn now(tx : @db.Tx) -> Int64 raise {
  @jobs.clock(tx) / 1000L
}

///|
fn brief(text : String, at : Int64) -> @core.Brief raise {
  let b : @core.Brief = @json.from_json(@json.parse(text))
  b.at(at)
}

///|
fn latest(tx : @db.Tx, id : String, at : Int64) -> @core.Brief? raise {
  tx
  .query(
    "SELECT brief FROM history WHERE id=? AND brief IS NOT NULL ORDER BY seq DESC LIMIT 1",
    [Text(id)],
  )
  .get(0)
  .map(row => brief(row.text(0), at))
}

///|
fn handoff(body : Json) -> @core.Answer {
  Handoff(body=body.stringify())
}

///|
fn mandate(store : @db.Store, verb : @core.MandateVerb) -> @core.Answer raise {
  match verb {
    List =>
      store.read(tx => {
        handoff({
          "mandates": Json::array(mandates(tx).map(b => told_brief(tx, b))),
          "cursor": Json::string(tx.cursor()),
        })
      })
    Show(id~) =>
      store.read(tx => {
        guard latest(tx, id, now(tx)) is Some(b) else {
          return @core.Answer::refuse(
            Conflict,
            "no such mandate",
            "run moontractor mandate list",
          )
        }
        handoff({
          "mandate": told_brief(tx, b),
          "cursor": Json::string(tx.cursor()),
        })
      })
    History(id~, since~) =>
      store.read(tx => {
        if since < 0 {
          return @core.Answer::usage("use the previous after as --since")
        }
        let rows = tx.query(
          "SELECT seq,at,request,brief IS NULL FROM history WHERE id=? AND seq>? ORDER BY seq LIMIT 50",
          [Text(id), Int(since)],
        )
        let records : Array[Json] = rows.map(row => {
          "seq": ToJson::to_json(row.int(0)),
          "at": Json::number(row.int64(1).to_double()),
          "request": @json.parse(row.text(2)),
          "stale": Json::boolean(row.int(3) == 1),
        })
        let after = rows.last().map(row => row.int(0)).unwrap_or(since)
        handoff({
          "history": Json::array(records),
          "after": ToJson::to_json(after),
          "cursor": Json::string(tx.cursor()),
        })
      })
    Create(id~, key~, dry_run~, ..)
    | Steer(id~, key~, dry_run~, ..)
    | Report(id~, key~, dry_run~, ..)
    | Pause(id~, key~, dry_run~, ..)
    | Resume(id~, key~, dry_run~, ..)
    | Finish(id~, key~, dry_run~, ..)
    | Stop(id~, key~, dry_run~, ..) => record(store, verb, id, key, dry_run)
    Measure(..) => @core.Answer::usage("mandate measure reads a file")
  }
}

///|
fn record(
  store : @db.Store,
  verb : @core.MandateVerb,
  id : String,
  key : String,
  dry_run : Bool,
) -> @core.Answer raise {
  if key.trim().is_empty() {
    return @core.Answer::usage("give a nonblank --key")
  }
  store.write(dry_run~, tx => append(tx, verb, id, key, manual=true)).0
}

///|
fn append(
  tx : @db.Tx,
  verb : @core.MandateVerb,
  id : String,
  key : String,
  manual~ : Bool = false,
  agent_failed~ : Bool = false,
  turn? : Int32,
) -> @core.Answer raise {
  let request = ToJson::to_json(@core.Request::Mandate(verb))
  if request is Object(fields) {
    fields.remove("dry_run")
    // Absent before each existed: a retry of an older report keeps matching
    // its key.
    for
      name in [
        "withdraw", "measured", "value", "unit", "subject", "hold", "drop",
      ] {
      if fields.get(name) is Some(Null) {
        fields.remove(name)
      }
    }
  }

  let at = now(tx)
  let before = latest(tx, id, at)
  let manual_wait = manual && verb is Report(status="waiting" | "blocked", ..)
  let receipt = fn(b : @core.Brief, changed : Bool, stale : Bool) raise {
    let fields : Map[String, Json] = {
      "mandate": b.show(),
      "changed": Json::boolean(changed),
      "stale": Json::boolean(stale),
    }
    if changed {
      fields["undo"] = Json::null()
      fields["irreversible"] = "History is append-only. Steer or stop to supersede this entry."
    }
    // A retry gives the current brief. Only describe this wait while it
    // is still the current one, never a stale report or a later direction.
    if manual_wait &&
      !stale &&
      verb is Report(revision~, dry_run~, ..) &&
      b.revision == revision + 1 &&
      plan_for(tx, id) is Some(plan) {
      fields["wake"] = plan.wake(preview=dry_run)
    }
    handoff(Json::object(fields))
  }
  let previous = tx.query(
    "SELECT request,brief IS NULL FROM history WHERE id=? AND key=?",
    [Text(id), Text(key)],
  )
  if previous.get(0) is Some(row) && before is Some(b) {
    if request != @json.parse(row.text(0)) {
      return @core.Answer::refuse(
        Conflict,
        "key already used",
        "retry the same request or choose a fresh key",
      )
    }
    return receipt(b, false, row.int(1) == 1)
  }
  // A pass its criterion was observed after stands for no finish.
  let judged = if verb is Finish(..) && before is Some(b) {
    Some(b.standing(superseded(tx, b)))
  } else {
    before
  }
  let next = match @core.decide(verb, judged, at, agent_failed~) {
    Err(refusal) => return refusal
    Ok(next) => next
  }
  tx.execute(
    "INSERT INTO history(id,key,at,request,brief,turn) VALUES(?,?,?,?,?,?)",
    [
      Text(id),
      Text(key),
      Int64(at),
      Text(request.stringify()),
      next.map_or(Null, b => Text(ToJson::to_json(b).stringify())),
      turn.map_or(Null, n => Int(n)),
    ],
  )
  if verb is Report(..) && next is Some(_) {
    cover(tx, id, at, request.stringify())
    observe_report(tx, verb, key, next.unwrap(), agent_failed~)
  }
  let current = match next {
    Some(b) => {
      if verb is (Steer(..) | Stop(..) | Pause(..)) {
        supersede_delivered(tx, id)
      }
      if verb is (Steer(..) | Stop(..)) {
        withdraw(tx, id)
        let why = if verb is Steer(..) { "steered" } else { "stopped" }
        withdraw_writes(tx, id, why)
        // A new direction may be another project's: what an earlier build
        // was told no longer names it.
        tx.execute("DELETE FROM projects WHERE id=?", [Text(id)])
      }
      if verb is Steer(..) {
        // A criterion it no longer states has nothing to tell.
        tx.execute(
          "DELETE FROM turnings WHERE id=? AND criterion NOT IN (SELECT value FROM json_each(?))",
          [Text(id), Text(ToJson::to_json(b.criteria).stringify())],
        )
      }
      if verb is (Stop(..) | Finish(..)) {
        drop_requests(tx, id)
      }
      // A new direction starts unstalled: the old one's review and stalls
      // would judge, and delay, the new one's first evidence.
      if verb is Steer(..) {
        tx.execute(
          "UPDATE enrollment SET phase='act',stalls=0,hold=0,why=NULL,explore=CASE WHEN rule=0 THEN ? ELSE explore END WHERE id=?",
          [Int(inherited_level(b)), Text(id)],
        )
      }
      if before.map(old => old.next) != Some(b.next) {
        heed(tx, id, b.next)
      }
      if manual {
        tx.execute(
          "UPDATE enrollment SET interventions=interventions+1,changed=? WHERE id=?",
          [Int64(@jobs.clock(tx)), Text(id)],
        )
      }
      // A wait the owner reports is a wait as the agent's is: it calls no
      // one, explores nothing and backs off nothing; what it awaits, its
      // followed source or an await the agent named, still ends it
      // (docs/adr/0014).
      if manual_wait {
        tx.execute(
          "UPDATE enrollment SET revision=?,phase='explore',due=NULL,hold=0,why=? WHERE id=?",
          [Int(b.revision), Text("the owner reported a wait"), Text(id)],
        )
      }
      tx.change(
        kind="mandate",
        id~,
        from=before.map(old => old.show()),
        to=Some(b.show()),
      )
      b
    }
    None => {
      tx.change(kind="stale_report", id~, from=None, to=Some(request))
      before.unwrap()
    }
  }
  receipt(current, true, next is None)
}

///|
/// A key of mandate `id` no history row holds, for a write moontractor
/// makes itself: `base`, or `base.2`, `base.3` and on when a caller's
/// `--key` already holds it. A caller picks its keys freely, so an internal
/// write never retries under one and never meets a caller's write as its
/// own (docs/adr/0046).
fn internal_key(tx : @db.Tx, id : String, base : String) -> String raise {
  for n = 1; ; n = n + 1 {
    let key = if n == 1 { base } else { "\{base}.\{n}" }
    if tx
      .query("SELECT 1 FROM history WHERE id=? AND key=?", [Text(id), Text(key)])
      .is_empty() {
      return key
    }
  }
}

///|
fn mandates(tx : @db.Tx) -> Array[@core.Brief] raise {
  let at = now(tx)
  tx.query(latest_briefs, []).map(row => brief(row.text(0), at))
}

///|
/// The latest brief of each mandate, in id order. It steps from one id to
/// the next by the `latest` index, one seek each, instead of grouping every
/// brief ever recorded (docs/adr/0005).
let latest_briefs : String =
  #|WITH RECURSIVE ids(id) AS (
  #| SELECT MIN(id) FROM history WHERE brief IS NOT NULL
  #| UNION ALL
  #| SELECT (SELECT MIN(id) FROM history WHERE brief IS NOT NULL AND id > ids.id) FROM ids WHERE id IS NOT NULL)
  #|SELECT (SELECT brief FROM history WHERE id=ids.id AND brief IS NOT NULL ORDER BY seq DESC LIMIT 1)
  #|FROM ids WHERE id IS NOT NULL ORDER BY id
