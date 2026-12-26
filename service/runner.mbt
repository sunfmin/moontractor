///|
/// What `read` answers of the runner jobs, those of `runner start` first,
/// each lease judged at one time, `at`: two of the same deadline are both
/// running or both lost (docs/adr/0078).
fn[T] runner_jobs(
  tx : @db.Tx,
  at : Int64,
  read : (@db.Tx, Json, Int64) -> Array[T] raise,
) -> Array[T] raise {
  [
    ..read(tx, ToJson::to_json(@core.Request::Runner(Start)), at),
    ..read(tx, ToJson::to_json(@core.Request::Runner(Once)), at),
  ]
}

///|
async fn control(
  store : @db.Store,
  verb : @core.RunnerVerb,
  build : String,
  db : String,
) -> @core.Answer {
  match verb {
    Compare(id~) => return store.read(tx => compare(tx, id))
    Research(id~, decision~, all~) =>
      return store.read(tx => research_read(tx, id, decision, all))
    Harms => return store.read(harms_read)
    Requests(id~) => return store.read(tx => requests_read(tx, id))
    Questions(id~) => return store.read(tx => questions_read(tx, id))
    Status => return store.read(tx => status(tx, build))
    Bind(id~) => return rebind(store, id, true)
    Unbind(id~) => return rebind(store, id, false)
    Answer(id~, turn~, token~, report~) => {
      // Without a token, the caller's block is confirmed by its Rex
      // server first: the message names none (docs/adr/0014).
      let verified = match token {
        None =>
          match capture() {
            Ok((caller, _)) => Some(caller)
            Err(why) =>
              return @core.Answer::refuse(
                Conflict,
                "this answer's conversation is not confirmed: \{why}",
                "answer from the conversation the turn was delivered to, in its Rex block",
              )
          }
        Some(_) => None
      }
      return with_startup(
        store,
        id,
        answer(store, id, turn, token, report, build, verified?),
      )
    }
    Turn(id~, turn~, issues~) => return details(store, id, turn, issues)
    _ => ()
  }
  let done = store.write(dry_run=false, tx => {
      let id = match verb {
        Enable(id~, budget~, seconds~, unlimited~) => {
          // No count, no timer and no reserve unless the owner gives both
          // numbers: one alone would bring in a limit nobody chose
          // (docs/adr/0009).
          let calls = match (budget, seconds, unlimited) {
            (None, None, _) => None
            (Some(b), Some(s), false) => Some((b, s))
            (_, _, true) =>
              return @core.Answer::usage(
                "give --budget and --seconds or --unlimited, not both",
              )
            _ =>
              return @core.Answer::usage(
                "give --budget and --seconds together, or neither for no local quotas",
              )
          }
          guard (
              calls is None ||
              (calls is Some((b, s)) && b > 0 && s > 0 && s <= 900)
            ) &&
            latest(tx, id, now(tx)) is Some({ order: "validate", .. } as b) else {
            return @core.Answer::usage(
              "choose a validation mandate, positive budget and 1 to 900 seconds",
            )
          }
          // No quota is NULL in both columns, never a large number.
          let (budget, seconds) = match calls {
            Some((b, s)) => (Finite(b), Finite(s))
            None => (Unlimited, Unlimited)
          }
          let newly = tx
            .query("SELECT 1 FROM enrollment WHERE id=?", [Text(id)])
            .is_empty()
          // Newly enrolled, it takes what its owner had chosen before it was
          // disabled, else the default every mandate shares; enabling again
          // changes no enrollment's choice (docs/adr/0056).
          tx.execute(
            (
              #|INSERT INTO enrollment(id,budget,seconds,revision,phase,changed,last_turn,explore,rule,research) VALUES(?,?,?,0,'act',?,(SELECT COALESCE(MAX(turn),0) FROM attempts),
              #| COALESCE((SELECT explore FROM left_choices WHERE id=?1),?),COALESCE((SELECT rule FROM left_choices WHERE id=?1),0),COALESCE((SELECT research FROM left_choices WHERE id=?1),?))
              #|ON CONFLICT(id) DO UPDATE SET budget=excluded.budget, seconds=excluded.seconds, interventions=interventions+1
            ),
            [
              Text(id),
              budget.value(),
              seconds.value(),
              Int64(@jobs.clock(tx)),
              Int(inherited_level(b)),
              // Its research may use the origin's own public search and
              // reading tools; every enrollment from before stays local
              // (docs/adr/0029).
              Int(if b.mode == "ongoing" { 1 } else { 0 }),
            ],
          )
          tx.execute("DELETE FROM left_choices WHERE id=?", [Text(id)])
          owe_startup(tx, id, newly~)
          id
        }
        Explore(id~, off~, policy~, research~) => {
          let policy = match (off, policy, research) {
            (true, None | Some("off"), _) => "off"
            (true, Some(_), _) =>
              return @core.Answer::usage("give --off or --policy, not both")
            (false, Some(p), _) => p
            (false, None, Some(_)) => ""
            (false, None, None) => "on"
          }
          if research is Some(r) && research_set(tx, id, r) is Some(refused) {
            return refused
          }
          if policy != "" && explore(tx, id, policy) is Some(refused) {
            return refused
          }
          id
        }
        Disable(id~) => {
          withdraw_writes(tx, id, "disabled")
          supersede_delivered(tx, id)
          tx.execute("UPDATE following SET wake=NULL WHERE id=?", [Text(id)])
          ungather(tx, id)
          // Its owner's choices outlive the enrollment (docs/adr/0056).
          tx.execute(
            "INSERT OR REPLACE INTO left_choices SELECT id,CASE WHEN rule<>0 THEN explore END,rule,research FROM enrollment WHERE id=?",
            [Text(id)],
          )
          tx.execute("DELETE FROM enrollment WHERE id=?", [Text(id)])
          tx.execute("DELETE FROM startups WHERE id=?", [Text(id)])
          id
        }
        Resolve(id~) => {
          reconcile(tx)
          tx.execute(
            "UPDATE attempts SET outcome='resolved', ended=? WHERE turn=? AND outcome IN ('uncertain','delivered','answered','held')",
            [Int64(@jobs.clock(tx)), Text(id)],
          )
          let attempt = changes(tx)
          // An uncertain tracker write of that turn is released with it,
          // never sent again, recording its `tracker` change event.
          if attempt + resolve_actions(tx, id) == 0 {
            return @core.Answer::usage(
              "resolve an uncertain attempt or write by the turn number runner status shows",
            )
          }
          id
        }
        Stop => {
          tx.execute(
            "UPDATE jobs SET status='canceled' WHERE status IN ('queued','running') AND command IN (?,?)",
            [
              Text(ToJson::to_json(@core.Request::Runner(Start)).stringify()),
              Text(ToJson::to_json(@core.Request::Runner(Once)).stringify()),
            ],
          )
          unrest(tx)
          "stop"
        }
        _ => return @core.Answer::usage("see runner --help")
      }
      tx.change(
        kind="runner",
        id~,
        from=None,
        to=Some(ToJson::to_json(@core.Request::Runner(verb))),
      )
      status(tx, build)
    }).0
  // Enrolled is not followed yet: its first handoff is (docs/adr/0082).
  guard verb is Enable(id~, ..) && done is Handoff(..) else { return done }
  ensure_watcher(store, db, tx => {
    startup_of(tx, id) is Some(Lacking(step="watcher", ..)) &&
    !@jobs.simulated(tx)
  })
  with_startup(store, id, done)
}

///|
fn status(tx : @db.Tx, build : String) -> @core.Answer raise {
  let plans = schedule(tx)
  // The one time each lease is judged at, a job's and its attempt's alike.
  let at = @jobs.clock(tx)
  let (jobs, upgrade) = builds_json(tx, build, at)
  let rows = tx.query(recent, [])
  handoff({
    "runner": "status",
    "actions": tracker_status(tx),
    "totals": totals(tx),
    "build": Json::string(build),
    "jobs": jobs,
    "upgrade": upgrade,
    "cursor": Json::string(tx.cursor()),
    "plans": Json::array(
      plans.map(p => {
        let json = ToJson::to_json(p)
        if json is Object(fields) {
          fields["brief"] = told_brief(tx, p.brief)
        }
        json
      }),
    ),
    "sessions": sessions_json(tx),
    "origins": origins_json(tx),
    "startups": startups_json(tx),
    "reviews": reviews_json(tx),
    "requests": requests_json(tx),
    "attempts": Json::array(
      rows.map(r => {
        let outcome = if r.text(4) == "external" &&
          !@jobs.owns_at(tx, r.text(2), r.int(10), at) {
          "uncertain"
        } else {
          r.text(4)
        }
        {
          "turn": ToJson::to_json(r.int(0)),
          "id": Json::string(r.text(1)),
          "job": Json::string(r.text(2)),
          "phase": Json::string(r.text(3)),
          "outcome": Json::string(outcome),
          "external_pid": json_at(r, 5),
          "wait_ms": Json::number(r.int64(6).to_double()),
          "elapsed_ms": json_at(r, 7),
          "usage": json_at(r, 8),
          "detail": json_at(r, 9),
          "session": json_at(r, 11),
          "wake": text_at(r, 12),
          "prompt_bytes": json_at(r, 13),
          "origin": json_at(r, 14),
        }
      }),
    ),
  })
}

///|
/// Why the running runner job `job`, `driving` the build it recorded, is
/// behind `build`: named with its own, or none when they are the same
/// (docs/adr/0019).
fn mismatch(job : String, driving : String?, build : String) -> String? {
  guard driving != Some(build) else { None }
  Some(
    "runner job \{job} runs " +
    (match driving {
      Some(b) => "\{@core.binary} \{b}"
      None => "a build from before runners recorded theirs"
    }),
  )
}

///|
/// The running runner jobs a build other than `build` drives, each named
/// with its build (docs/adr/0019). No build of a job not running is read.
fn behind(tx : @db.Tx, build : String) -> Array[String] raise {
  runner_jobs(tx, @jobs.clock(tx), @jobs.running).filter_map(job => {
    mismatch(job, driving(tx, job), build)
  })
}

///|
/// The build runner job `job` recorded as driving it, if any.
fn driving(tx : @db.Tx, job : String) -> String? raise {
  tx
  .query("SELECT build FROM runner_builds WHERE job=?", [Text(job)])
  .get(0)
  .map(r => r.text(0))
}

///|
/// The fix of a runner job another build drives: the owner's restart.
let restart : String = "\{@core.binary} runner stop, then \{@core.binary} runner start"

///|
/// The active runner jobs as of `at`, each with the build driving it
/// (`build`, null for a job a build from before drives, which recorded
/// none), and the `upgrade` to take when a running one is not `build`, the
/// binary answering: why, each answer held for it, and how, by whether one is
/// (docs/adr/0019, 0035). Nothing is canceled for it. Both are told from one read of each
/// job, its build in the same statement (docs/adr/0083): a lease that
/// expires meanwhile leaves none listed as running and not named.
fn builds_json(tx : @db.Tx, build : String, at : Int64) -> (Json, Json) raise {
  let behind = []
  let jobs = runner_jobs(tx, at, (tx, command, at) => {
    @jobs.active_with(
      tx, command, at, "(SELECT build FROM runner_builds WHERE job=jobs.id)",
    )
  }).map(listed => {
    let (job, driving) = listed
    if job.status == "running" && mismatch(job.id, driving, build) is Some(why) {
      behind.push(why)
    }
    let json = ToJson::to_json(job)
    if json is Object(fields) {
      fields["build"] = driving.map_or(Json::null(), Json::string)
    }
    json
  })
  if behind.is_empty() {
    return (Json::array(jobs), Json::null())
  }
  let held = tx
    .query("SELECT turn,id FROM attempts WHERE outcome='held' ORDER BY turn", [])
    .map(r => "; the answer to turn \{r.int(0)} of `\{r.text(1)}` waits for it")
  let upgrade : Json = {
    "why": Json::string(
      "\{behind.join("; ")}, not this binary's \{build}: its deliveries and await checks are that build's until it restarts\{held.join("")}",
    ),
    "fix": Json::string(
      (if held.is_empty() {
        "no answer is held, so the runner does not take up the installed build on its own: \{restart}"
      } else {
        "an answer is held, so the runner takes up the installed build on its own, within seconds; if status still names the old build after, \{restart}"
      }) +
      ". Every enrollment is kept, a delivered turn stays delivered, and its answer is applied once by the new runner",
    ),
  }
  (Json::array(jobs), upgrade)
}

///|
/// Each independent review running in Rex and the last 5 ended, newest
/// first: its mandate and turn, its terminal's label, block and server,
/// and how to see it (docs/adr/0015).
fn reviews_json(tx : @db.Tx) -> Json raise {
  Json::array(
    tx
    .query(
      "SELECT a.turn,a.id,a.outcome,a.review_label,a.review_block,o.server,o.rex_session,a.review_until FROM attempts a JOIN origins o ON o.serial=a.origin WHERE a.review_label IS NOT NULL AND (a.outcome='reviewing' OR a.turn IN (SELECT turn FROM attempts WHERE review_label IS NOT NULL ORDER BY turn DESC LIMIT 5)) ORDER BY a.turn DESC",
      [],
    )
    .map(r => {
      let block = text_at(r, 4)
      {
        "turn": ToJson::to_json(r.int(0)),
        "id": Json::string(r.text(1)),
        "outcome": Json::string(r.text(2)),
        "label": Json::string(r.text(3)),
        "block": block,
        "server": Json::string(r.text(5)),
        "rex_session": Json::string(r.text(6)),
        "until_ms": Json::number(r.int64(7).to_double()),
        "find": if r.text(2) == "reviewing" && !r.is_null(4) {
          Json::string("rex -S \{r.text(5)} block focus \{r.text(4)}")
        } else {
          Json::null()
        },
      }
    }),
  )
}

///|
/// The unfinished attempts, by the `unfinished` index, and the last 20.
let recent : String =
  #|SELECT turn,id,job,phase,outcome,CAST(pid AS TEXT),started-due,CAST(ended-started AS TEXT),usage,detail,runner,
  #| CAST(session AS TEXT),wake,CAST(prompt_bytes AS TEXT),CAST(origin AS TEXT)
  #|FROM attempts WHERE ended IS NULL OR turn IN (SELECT turn FROM attempts ORDER BY turn DESC LIMIT 20)
  #|ORDER BY turn DESC

///|
/// Only the probe is safe to repeat. An external call without a committed
/// result remains held even if the mandate changed in the meantime.
fn reconcile(tx : @db.Tx) -> Unit raise {
  for
    row in tx.query(
      "SELECT turn,job,runner,outcome,id,COALESCE(wake,'') FROM attempts WHERE outcome IN ('checking','external')",
      [],
    ) {
    if !@jobs.owns(tx, row.text(1), row.int(2)) {
      tx.execute(
        "UPDATE attempts SET outcome=CASE WHEN outcome='external' THEN 'uncertain' ELSE 'interrupted' END, ended=CASE WHEN outcome='checking' THEN ? END WHERE turn=?",
        [Int64(@jobs.clock(tx)), Int(row.int(0))],
      )
      // It may have been typed: what it carried is asked no more.
      if row.text(3) == "external" {
        told(tx, row.text(4), row.text(5), row.int(0), arrived=false)
      }
    }
  }
}

///|
/// Whether any answer is held, read by the index on outcome.
fn any_held(tx : @db.Tx) -> Bool raise {
  !tx
  .query("SELECT 1 FROM attempts WHERE outcome='held' LIMIT 1", [])
  .is_empty()
}

///|
/// Records `build` as the build driving the job `id`, for status to set
/// beside its own (docs/adr/0019): a job resumed by another build is that
/// build's now, and the answers held for it are released to its pass.
/// Only while this process owns the job: a runner that lost it leaves the
/// stamp of the one that took it over.
fn stamp(store : @db.Store, id : String, build : String) -> Unit raise {
  store.write(dry_run=false, tx => {
    if @jobs.owns(tx, id, @jobs.pid()) {
      tx.execute(
        "INSERT OR REPLACE INTO runner_builds(job,build) VALUES(?,?)",
        [Text(id), Text(build)],
      )
      // An answer held while another build drove the runner is this
      // build's to apply, once, when no other build still runs. With none
      // held, no other job is read (docs/adr/0078).
      if any_held(tx) && behind(tx, build).is_empty() {
        tx.execute(
          "UPDATE attempts SET outcome='answered' WHERE outcome='held'",
          [],
        )
      }
    }
  })
  |> ignore
}

///|
async fn drive(
  job : @jobs.Job,
  continuous : Bool,
  db : String,
  build : String,
) -> @core.Answer {
  let mut result = handoff({ "runner": "idle" })
  let mut check_at = 0L
  stamp(job.store, job.id, build)
  if !continuous {
    with_stage(job.store, meter => follow_links(job, meter))
    with_stage(job.store, meter => check_awaits(job, meter))
    read_sources(job.store)
    watch_blocks(job)
    job.step("one pass", repeatable=false, () => result = pass(job, db))
    return result
  }
  job.store.write(dry_run=false, tx => {
    reconcile(tx)
    unrest(tx)
  })
  |> ignore
  let left = Map([])
  let rest : Rest = { since: None, }
  // A closure missed while no runner watched stops its mandate now.
  watch_blocks(job, left~)
  for ;; {
    // A lease that expired while the host slept is still this runner's:
    // renewed before it is read, it stops only when canceled or taken over.
    @jobs.beat(job.store, job.id, @jobs.pid())
    let snapshot = job.store.read(tx => {
      guard @jobs.owns(tx, job.id, @jobs.pid()) else { return None }
      for
        other in @jobs.active(
          tx,
          ToJson::to_json(@core.Request::Runner(Start)),
          @jobs.clock(tx),
        ) {
        if other.status == "running" &&
          other.id != job.id &&
          @string.parse_int64(other.id) < @string.parse_int64(job.id) {
          return None
        }
      }
      Some((tx.cursor(), next_due(tx)))
    })
    guard snapshot is Some((cursor, due)) else {
      return handoff({ "runner": "stopped" })
    }
    take_up(job, db)
    prove_startups(job)
    if job.store.read(@jobs.clock) >= check_at {
      check_at = job.store.read(@jobs.clock) + 60000L
      with_stage(job.store, meter => follow_links(job, meter))
      with_stage(job.store, meter => check_awaits(job, meter))
      read_sources(job.store)
      prove_startups(job, anew=true)
      continue
    }
    if due is Some(at) && at <= job.store.read(@jobs.clock) {
      result = pass(job, db)
      if ToJson::to_json(result) is { "runner": "idle", .. } {
        @async.sleep(2000)
      } else {
        job.emit(ToJson::to_json(result))
      }
      continue
    }
    while job.store.read(tx => {
            @jobs.clock(tx) < check_at &&
            tx.cursor() == cursor &&
            @jobs.owns(tx, job.id, @jobs.pid()) &&
            (due is None || @jobs.clock(tx) < due.unwrap())
          }) {
      @async.sleep(2000)
      // Each origin's block, with no model call: a confirmed closure
      // stops its mandate, and its change ends this wait. A runner
      // stopped meanwhile writes nothing.
      watch_blocks(job, left~)
      if rest.look(job) is Some(ended) {
        return ended
      }
    }
  }
}

///|
/// While an answer is held for a newer build (docs/adr/0024), the build
/// installed, the binary this runner was started as, takes up this job
/// when it is not the build driving it: the job handed over to the runner
/// it starts, which records itself and applies each held answer once, and
/// this one ends (docs/adr/0035). A held answer the installed build
/// drives already, as when another runner's build holds it, is left.
async fn take_up(job : @jobs.Job, db : String) -> Unit {
  let held = "SELECT build FROM runner_builds WHERE job=? AND EXISTS (SELECT 1 FROM attempts WHERE outcome='held')"
  guard job.store.read(tx => tx.query(held, [Text(job.id)]).get(0)) is Some(row) &&
    exec(@env.args()[0], ["--version"], timeout_ms=5000) is Some(ran) &&
    ran.stdout_text().trim().strip_prefix("\{@core.binary} ") is Some(installed) &&
    installed.trim() != row.text(0) else {
    return
  }
  job.hand_over(@jobs.pid(), () => spawn(job.id, db))
}

///|
/// Check every origin's block while this runner owns its job, emitting
/// each closure and exit: a runner stopped meanwhile writes nothing. `left`
/// is what its looks before saw at a shell, none for a single pass.
async fn watch_blocks(job : @jobs.Job, left? : Map[Int32, Away]) -> Unit {
  with_stage(job.store, meter => {
    if job.store.read(tx => @jobs.owns(tx, job.id, @jobs.pid())) {
      for ended in watch_origins(job.store, meter, left?) {
        job.emit(ended)
      }
    }
  })
}

///|
async fn follow_links(job : @jobs.Job, meter : Meter) -> Unit {
  if job.store.read(tx => {
      @jobs.owns(tx, job.id, @jobs.pid()) &&
      !tx
      .query(
        "SELECT 1 FROM following UNION ALL SELECT 1 FROM submissions WHERE status='queued' LIMIT 1",
        [],
      )
      .is_empty()
    }) {
    briefing(job.store, Tick, meter~) |> ignore
  }
}

///|
/// The engine sessions an earlier runner kept, the last 20, newest first:
/// history only, each retired (docs/adr/0015), with how many turns it held
/// and why it ended.
fn sessions_json(tx : @db.Tx) -> Json raise {
  Json::array(
    tx
    .query(
      "SELECT serial,id,engine,account,session,dir,first_turn,ended,why,turns,context,window FROM sessions WHERE ended IS NULL OR serial IN (SELECT serial FROM sessions ORDER BY serial DESC LIMIT 20) ORDER BY serial DESC",
      [],
    )
    .map(r => {
      "serial": ToJson::to_json(r.int(0)),
      "id": Json::string(r.text(1)),
      "engine": Json::string(r.text(2)),
      "account": Json::string(r.text(3)),
      "session": text_at(r, 4),
      "dir": Json::string(r.text(5)),
      "first_turn": ToJson::to_json(r.int(6)),
      "live": Json::boolean(r.is_null(7)),
      "ended_ms": number_at(r, 7),
      "why": text_at(r, 8),
      "turns": ToJson::to_json(r.int(9)),
      "context_tokens": number_at(r, 10),
      "context_window": number_at(r, 11),
    }),
  )
}
