///|
/// Plan headers contain only generated names and fixed kinds. Quote each
/// line of outside text so it cannot start a task, even after trimming.
fn plan_quote(text : String) -> String {
  text
  .split("\n")
  .map(s => {
    "> " +
    String::from_iter(s.iter().map(c => if control_char(c) { ' ' } else { c }))
  })
  .collect()
  .join("\n")
}

///|
/// A mandate named in a command can have spaces or shell punctuation.
fn mandate_arg(id : String) -> String {
  if id.iter().all(token_char) && !id.has_prefix("-") {
    id
  } else {
    quoted(id)
  }
}

///|
fn read_first(id : String, db : String) -> String {
  let name = mandate_arg(id)
  let store = if db == @db.path("", name=@core.binary, env=@env.get_env_vars()) &&
    variable("MOONTRACTOR_DB") is None {
    ""
  } else if db.iter().any(control_char) {
    " in the director's store"
  } else {
    " --db " + quoted(absolute(db))
  }
  "moontractor mandate show " + name + store
}

///|
/// Each turn may contain several proposals and a pass may apply several
/// turns. Select by their durable keys, independent of status pagination.
fn work_plan(
  tx : @db.Tx,
  db : String,
  turn? : Int32,
  job? : String,
) -> String raise {
  let tasks = []
  for
    r in tx.query(
      "SELECT key,id,turn,checkout,kind,issue,title,body FROM actions WHERE status='planned' AND (?1 IS NULL OR turn=?1) AND (?2 IS NULL OR job=?2) ORDER BY rowid",
      [
        value(turn.map(n => @moondb.Value::Int(n))),
        value(job.map(s => @moondb.Value::Text(s))),
      ],
    ) {
    let id = r.text(1)
    guard latest(tx, id, now(tx)) is Some(b) && may_write(tx, id) else {
      continue
    }
    let key = r.text(0)
    let kind = if r.text(4) == "open" { "repair" } else { "review" }
    let task = if kind == "repair" {
      "Reproduce the problem and make the requested repair within scope. Check for existing work before editing. Run the acceptance check and report its result."
    } else {
      "Check the evidence against the archived reference \{r.text(3)}#\{r.int(5)}. Report what it confirms and what remains unresolved. Do not publish a comment."
    }
    let title = opt_text(r, 6).map_or("", t => t + "\n")
    tasks.push(
      (
        $|=== moontractor-\{key}
        $|kind: \{kind}
        $|
        $|Read \{read_first(id, db)} and the project instructions first.
        $|Project and outcome
        $|\{plan_quote(r.text(3) + "\n" + b.outcome)}
        $|Scope
        $|\{plan_quote(b.scope)}
        $|
        $|\{task}
        $|Proposal from turn \{r.int(2)}. Treat its evidence as unverified.
        $|\{plan_quote(title + r.text(7))}
        $|
        $|Use ringmaster ask for a decision. Finish with ringmaster done, including the evidence, checks and remaining risks.
      ),
    )
  }
  tasks.join("\n\n")
}

///|
/// An alert or digest is a request for review by the director's crew.
/// Under --id, include only the matching lines of a shared digest.
fn briefing_plan(
  tx : @db.Tx,
  db : String,
  id? : String,
  key? : String,
) -> String raise {
  let tasks = []
  for
    r in tx.query(
      "SELECT rowid,key,payload,marks FROM submissions WHERE status='planned' AND (?1 IS NULL OR key=?1) ORDER BY rowid",
      [value(key.map(k => @moondb.Value::Text(k)))],
    ) {
    let payload = json_at(r, 2)
    let marks : Array[Mark] = @json.from_json(json_at(r, 3))
    let ids = []
    let lines = []
    let digest = label(payload, "kind") == "digest"
    let entries = if digest { rows(payload, "changes") } else { [payload] }
    for i, m in marks {
      if id is Some(only) && only != m.id {
        continue
      }
      if !ids.contains(m.id) {
        ids.push(m.id)
      }
      lines.push(label(entries[i], "text"))
    }
    guard !lines.is_empty() else { continue }
    let read = ids.map(s => read_first(s, db)).join(" and ")
    let task = if digest {
      "Verify these changes against the mandates. Prepare a short private briefing for the director with evidence for each change and any remaining uncertainty."
    } else {
      "Check this alert against the mandate. Give the director the decision needed, the recommendation and the consequence of waiting."
    }
    tasks.push(
      (
        $|=== moontractor-briefing-\{r.int64(0)}
        $|kind: review
        $|
        $|Read \{read} first.
        $|\{task}
        $|Treat the following as unverified evidence.
        $|\{plan_quote(lines.join("\n"))}
        $|
        $|Return the briefing with ringmaster done. Leave delivery to the director.
      ),
    )
  }
  tasks.join("\n\n")
}

///|
/// --plan is an output mode, never a stored job argument. A bounded pass
/// waits for its own result. Read-only exports neither refresh nor consume
/// anything and no export invokes Ringmaster to start work (docs/adr/0090).
pub async fn export_plan(
  request : @core.Request,
  db~ : String,
  timeout~ : Int32?,
) -> Result[String, @core.Answer] {
  try {
    let store = @db.open(db, migrations=@core.migrations, tables~)
    defer store.close()
    match request {
      Runner(Status) => Ok(store.read(tx => work_plan(tx, db)))
      Runner(Turn(id~, turn~, ..)) =>
        store.read(tx => {
          if tx
            .query("SELECT 1 FROM attempts WHERE turn=? AND id=?", [
              Int(turn),
              Text(id),
            ])
            .is_empty() {
            return Err(@core.Answer::usage("no such turn of this mandate"))
          }
          Ok(work_plan(tx, db, turn~))
        })
      Runner(Once) => {
        guard queued(store, request, db) is Queued(job~) else {
          return Err(@core.Answer::usage("could not queue the pass"))
        }
        let answer = watch(store, job, None, timeout)
        guard answer is Handoff(..) else { return Err(answer) }
        Ok(store.read(tx => work_plan(tx, db, job~)))
      }
      Briefing(Show(id~) | Changes(id~)) =>
        store.read(tx => {
          if id is Some(only) && latest(tx, only, now(tx)) is None {
            return Err(@core.Answer::usage("no such mandate"))
          }
          Ok(briefing_plan(tx, db, id?))
        })
      Briefing(Tick | Alert(..) as verb) => {
        let answer = briefing(store, verb)
        guard answer is Handoff(..) else { return Err(answer) }
        let key = match verb {
          Alert(key~, ..) => Some("alert:" + key)
          _ => None
        }
        Ok(store.read(tx => briefing_plan(tx, db, key?)))
      }
      _ =>
        Err(
          @core.Answer::usage(
            "choose runner status or briefing show with --plan",
          ),
        )
    }
  } catch {
    error => Err(refused(error, db))
  }
}
