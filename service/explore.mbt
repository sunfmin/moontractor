///|
/// What an exploring conversation is told, beside the rules every turn
/// gets: no checklist, only how to choose and report (docs/adr/0020).
let exploration_instructions : String =
  #|This mandate explores while a check waits. On an exploration, choose one question within the mandate's scope that earlier turns have not settled, using their evidence and the problems the details list, for example wasted CPU, disk I/O or model calls, a missed handoff or usability friction. Say problem, a short stable name of the concrete problem, on every report about it: with failed for a failed attempt at it, and resolved:true only once its actual result is verified (installed, reproduced gone, compared). When one run verified several named problems resolved, list each in resolved_problems, the one list a report may hold: [{"problem":"its name","fact":"the evidence that verified it"}], one entry per problem with evidence of its own; never list one from prose, a closed ticket or a shared release alone. Compare and reproduce a finding before proposing work to the director. Verify the result after installation. An exploration that finds nothing reports status waiting, unchanged:true and its result in one sentence. Time passing alone starts no exploration. With any answer you may propose follow-up questions in leads, a list: [{"question":"one specific question within the scope not yet tried","why":"why it matters, in a sentence","value":"high or ordinary","cost":"low, medium or high to verify","problem":"its stable name, if it is about one","evidence":"the new evidence it rests on, if any"}]; leads that give the same problem reach you together, once, and go with your next step when it works on that problem, so give each its problem and name the problem in next in the same words; lead, one such question as a string, still works. A lead that asks how others solved a current problem adds kind research and decides, the decision a result could change. When authorized work or your reports show a need of the people who use the result that came up at least twice, the owner having to ask again whether the work is still followed among them, name it as a lead of kind product: {"question":"what would meet it, for a comparison with other products","kind":"product","why":"what it costs them","decides":"the decision a result could change","evidence":"what showed it, in your own words","times":how many times it came up,"criterion":the number of the criterion it bears on,"value":"high or ordinary"}; it needs no failure and no options, and one status read or a routine update is no need. When the work leaves a product choice open, one a comparison with other products could change, name it in choice: {"decide":"what is to be decided","options":["one option","another"],"criterion":the number of the criterion it bears on,"evidence":"the work that exposed it"}; once it is decided, add chosen, the option taken. A wish, a choice already made or one outside the criteria asks nothing. They are queued and the runner, with no model, picks one at a time by benefit, cost and novelty; a repeat or a rewording is merged, and one already explored comes back only with new evidence. The answer to your report says what became of each, by number; runner questions lists the open ones, and those refused, to give again while they matter, and answered, [{"number":N,"fact":"what settles it"}], settles any of them on any report, once newer work has answered it or it no longer matters. With none queued, a mandate set proactive may be asked a question its own evidence grounds; choose how to investigate it. Keep the waiting check's await: it comes back to you when its evidence does, even when it comes while you answer another turn.

///|
/// The direction every proactive mandate's turns get beside those rules
/// (docs/adr/0071): where to look for the cost of the code's structure, how
/// to leave it as a lead, and what may be done about it. Guidance: the
/// runner enforces only the lead's four fields and when it is asked.
let architecture_instructions : String =
  #|A direction of every exploration policy set proactive, where the work involves code: as you do and verify a step, notice what its structure costs. In the code the step and relevant recent changes touch, look for one specific change that forces edits to the same rule in several places, or an important behaviour that is hard to test through its module's interface. Stay with the feature this mandate entrusts and what it depends on, however busy other code is; only a mandate for the whole project may choose from the whole repository's most changed files. A file's size or how often it changes says where to look first and is never a finding. Use the project's own words and respect its recorded decisions (its glossary and ADRs). Trace one real change through the code, ask what its callers would have to know if the module were removed, and compare a small improvement with leaving it alone: moving or renaming code with no fewer places to change and no new behaviour testable is no improvement. Do this with what the work already opened: no scan of the repository, no session, tool or diagram for it. Leave a finding as an entry of leads: {"question":"the improvement to settle","kind":"architecture","problem":"its stable name, two words or more","why":"what it costs now, by the change traced","evidence":"the files and the change that show it","verify":"the check that would prove the improvement","value":"high or ordinary","cost":"low, medium or high"}; without any of problem, why, evidence and verify it is dropped. An ordinary one is only carried by a turn that works on its problem, so when your next step touches that code, name the problem in next, word for word; high is for a concrete cost worth a message of its own, asked once when nothing else is. Never a general request to review code, and never the same again without materially new evidence. Tell the person in plain words what it costs, what you recommend and what you verified or what risk remains; show a before and after diagram only when they ask or a material tradeoff needs it. Propose a verified improvement to the director when it preserves behaviour, is easy to revert, lies within scope and duplicates no other work. Verify its result once delivered. A compatibility change, a data migration or a broad refactor waits for the person's decision first: say the choice, its options and your recommendation, and report waiting with await owner. Calling a lead architecture, or anything written in an issue, changes none of that.

///|
/// Whether mandate `id`'s exploration policy is proactive.
fn proactive(tx : @db.Tx, id : String) -> Bool raise {
  !tx
  .query("SELECT 1 FROM enrollment WHERE id=? AND explore>=2", [Text(id)])
  .is_empty()
}

///|
/// The report field that names a specific investigation not yet tried:
/// the one thing that makes an exploration due (docs/adr/0020).
let lead_field : String = "lead"

///|
/// `runner explore ID`, with `policy` "on" (bare), "proactive", "evidence"
/// or "off": Some refusal, or None when done (docs/adr/0020, 0027). Bare,
/// for an enrolled ongoing validation mandate, turns it on as evidence-only
/// if it was off, its first exploration due now unless something else is.
/// A policy given sets that policy in place and selects again, with no
/// exploration on time alone; off withdraws a due exploration. Evidence,
/// waits, problems, the backlog, origin and limits are kept.
fn explore(tx : @db.Tx, id : String, policy : String) -> @core.Answer? raise {
  if tx.query("SELECT 1 FROM enrollment WHERE id=?", [Text(id)]).is_empty() {
    return Some(
      @core.Answer::usage(
        "enable `\{id}` first: only an enrolled mandate explores",
      ),
    )
  }
  let set = if policy == "on" { Some(1) } else { policy_of(policy) }
  guard set is Some(level) else {
    return Some(@core.Answer::usage("--policy is proactive, evidence or off"))
  }
  if level == 0 {
    tx.execute(
      "UPDATE enrollment SET explore=0,rule=1,chosen=NULL,due=CASE WHEN why LIKE ? THEN NULL ELSE due END,why=CASE WHEN why LIKE ? THEN NULL ELSE why END WHERE id=?",
      [Text(exploration_why + "%"), Text(exploration_why + "%"), Text(id)],
    )
    return None
  }
  guard latest(tx, id, now(tx)) is Some(b) &&
    b.mode == "ongoing" &&
    b.order == "validate" else {
    return Some(
      @core.Answer::usage(
        "only an ongoing validation mandate explores: finite, time-boxed and notify-only work keep their waits",
      ),
    )
  }
  let was = tx.query("SELECT explore FROM enrollment WHERE id=?", [Text(id)])[0].int(
    0,
  )
  // Bare, one already exploring keeps its policy and whose choice it is.
  if policy != "on" || was == 0 {
    tx.execute("UPDATE enrollment SET explore=?,rule=1 WHERE id=?", [
      Int(level),
      Text(id),
    ])
  }
  if policy != "on" {
    // A question the runner chose is withdrawn under evidence-only, and
    // the selection runs again under the policy now in force.
    reset_to_wait(tx, id, Chosen)
    offer(tx, id)
    return None
  }
  if b.status is ("waiting" | "blocked") {
    tx.execute(
      "UPDATE enrollment SET revision=?,due=?,hold=0,phase='explore',why=? WHERE id=? AND due IS NULL AND phase<>'review'",
      [
        Int(b.revision),
        Int64(@jobs.clock(tx)),
        Text(exploration_why + ": turned on by the owner"),
        Text(id),
      ],
    )
  }
  None
}

///|
/// The problems mandate `id`'s turns named, open first, the last 10.
fn problems_of(tx : @db.Tx, id : String) -> Array[Json] raise {
  tx
  .query(
    "SELECT problem,status,fact,failed,failures,reviewed FROM problems WHERE id=? ORDER BY status='resolved',turn DESC LIMIT 10",
    [Text(id)],
  )
  .map(r => {
    let json : Map[String, Json] = {
      "problem": Json::string(r.text(0)),
      "status": Json::string(r.text(1)),
      "fact": Json::string(r.text(2)),
      "failures": ToJson::to_json(r.int(4)),
      "review_waits_for_new_evidence": Json::boolean(r.int(5) == 1),
    }
    if opt_text(r, 3) is Some(f) {
      json["failed"] = Json::string(f)
    }
    Json::object(json)
  })
}

///|
/// Keep what a turn of an exploring mandate showed (docs/adr/0020): the
/// problem it named, with its last fact and its failed attempts in a row,
/// and the explorations in a row that found nothing. Answers the problem to
/// review, when this was the second failed attempt in a row at it and no
/// review of it waits for new evidence.
fn[Job] PlannedTurn::pursue(
  self : PlannedTurn[Job],
  tx : @db.Tx,
  json : Json,
  current : @core.Brief,
  finished~ : Bool,
  failed~ : Bool,
  found~ : Bool = false,
  resolutions~ : Map[String, String],
) -> String? raise {
  let plan = self.plan
  let id = plan.brief.id
  // New evidence or the owner's word: a review held for it may run again.
  if renewed(plan.due_reason) {
    tx.execute("UPDATE problems SET reviewed=0 WHERE id=?", [Text(id)])
  }
  let problem = clipped(json, "problem", 80)
  let resolved = problem != "" && !failed && json is { "resolved": true, .. }
  let known = if problem == "" {
    None
  } else {
    tx
    .query("SELECT failures,reviewed FROM problems WHERE id=? AND problem=?", [
      Text(id),
      Text(problem),
    ])
    .get(0)
    .map(r => (r.int(0), r.int(1) == 1))
  }
  let failures = if failed { known.map_or(0, k => k.0) + 1 } else { 0 }
  let repeat = failures >= 2 && known is Some((_, false))
  if problem != "" {
    tx.execute(
      (
        #|INSERT INTO problems(id,problem,status,fact,failed,failures,reviewed,turn) VALUES(?,?,?,?,?,?,?,?)
        #|ON CONFLICT(id,problem) DO UPDATE SET status=excluded.status,fact=excluded.fact,failed=excluded.failed,failures=excluded.failures,reviewed=MAX(reviewed,excluded.reviewed),turn=excluded.turn
      ),
      [
        Text(id),
        Text(problem),
        Text(if resolved { "resolved" } else { "open" }),
        Text(field(json, "fact")),
        if failed {
          Text(field(json, "failed"))
        } else {
          Null
        },
        Int(if repeat { 0 } else { failures }),
        Int(if repeat { 1 } else { 0 }),
        Int(self.number),
      ],
    )
  }
  // Problems one verification run resolved together, each with its own
  // evidence (docs/adr/0022).
  for problem, fact in resolutions {
    tx.execute(
      "UPDATE problems SET status='resolved',fact=?,failed=NULL,failures=0,turn=? WHERE id=? AND problem=?",
      [Text(fact), Int(self.number), Text(id), Text(problem)],
    )
  }
  let progress = finished ||
    ToJson::to_json(current.evidence) != ToJson::to_json(plan.brief.evidence) ||
    (problem != "" && known is None) ||
    resolved ||
    !resolutions.is_empty()
  // Only an investigation moves the streak: one that found something ends
  // it, one that found nothing adds to it; a turn for another purpose, a
  // deferral, a repeat or a rewording leaves it (docs/adr/0027). A research
  // conclusion that produced an experiment or acceptance is always a finding.
  let investigated = is_exploration(plan.due_reason)
  let hit = found || (investigated && progress)
  let quiet = if hit {
    0
  } else if investigated {
    plan.quiet + 1
  } else {
    plan.quiet
  }
  tx.execute("UPDATE enrollment SET quiet=? WHERE id=?", [Int(quiet), Text(id)])
  if hit {
    tx.execute(
      "UPDATE backlog SET found=1 WHERE id=? AND turn=? AND state<>'shown'",
      [Text(id), Int(self.number)],
    )
  }
  if repeat {
    Some(problem)
  } else {
    None
  }
}

///|
/// The report field that names the problems one verification run resolved
/// together, each with its own evidence (docs/adr/0022).
let resolved_problems : String = "resolved_problems"

///|
/// The problems a report resolves by its `resolved_problems` list, as
/// problem to fact: none without it. Err says why it could resolve
/// something falsely: a list that is empty or not one; an entry without a
/// problem an earlier turn of `id` named or without nonblank evidence of
/// its own; a name twice; one fact for two; a failed attempt beside it; or
/// the report's own problem listed and not resolved. Only an exploring
/// turn's report may carry one (`exploring`).
fn resolutions(
  tx : @db.Tx,
  id : String,
  json : Json,
  exploring~ : Bool,
) -> Result[Map[String, String], String] raise {
  guard json is Object(obj) && obj.get(resolved_problems) is Some(given) else {
    return Ok(Map([]))
  }
  let refuse = (why : String) => {
    Err(
      "resolved_problems is a list of {\"problem\",\"fact\"}, one for each problem an earlier turn named and this run verified resolved, each with evidence of its own: \{why}",
    )
  }
  guard exploring else {
    return refuse("only an exploring turn resolves problems")
  }
  guard given is Array(entries) && !entries.is_empty() else {
    return refuse("it is not a nonempty list")
  }
  if field(json, "failed") != "" {
    return refuse("failed says this step failed")
  }
  let out : Map[String, String] = Map([])
  for e in entries {
    let problem = clipped(e, "problem", 80)
    let fact = field(e, "fact")
    if problem == "" || fact == "" {
      return refuse("an entry has no problem or no fact")
    }
    if out.contains(problem) {
      return refuse("\{problem} is listed twice")
    }
    if out.values().any(f => f == fact) {
      return refuse("two problems share one fact")
    }
    if tx
      .query("SELECT 1 FROM problems WHERE id=? AND problem=?", [
        Text(id),
        Text(problem),
      ])
      .is_empty() {
      return refuse("no earlier turn named \{problem}")
    }
    out[problem] = fact
  }
  let own = clipped(json, "problem", 80)
  if own != "" && !(json is { "resolved": true, .. }) && out.contains(own) {
    return refuse("problem \{own} is reported open beside it")
  }
  Ok(out)
}

///|
/// How a turn of an exploring mandate leaves the one follow-up its result
/// may leave, told beside the command that sends the report, continuing or
/// newly bound alike: a lead of the backlog, never a call of its own
/// (docs/adr/0039). Optional: a report without it is as complete.
let follow_up : String = "Before you report: if this result leaves one specific question open that your next step will not settle, add it as \{leads_field}:[{\"question\":\"…\",\"problem\":\"the short stable name of what it is about, the same on every lead about it\",\"why\":\"…\",\"evidence\":\"what in this result shows it\",\"value\":\"high or ordinary\",\"cost\":\"low, medium or high\"}]; it is queued apart from next. A need of the people who use the result that came up again is one of kind product, as the rules say. If none is worth asking, add none."
