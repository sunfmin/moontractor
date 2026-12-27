// Generated from the manual by `MOONTRACTOR_REQUEST=write moon test --target native -p moontractor/cmd/main`: never edit it by hand.

///|
/// A command, as data: what the binary parsed, one variant per command of
/// the manual, each field declared by an argument of the command.
#derive(Eq, Debug)
pub(all) enum Request {
  /// `doctor`, as `--help` says.
  Doctor
  /// `mandate`, as `--help` says.
  Mandate(MandateVerb)
  /// `runner`, as `--help` says.
  Runner(RunnerVerb)
  /// `briefing`, as `--help` says.
  Briefing(BriefingVerb)
  /// `changes`, as `--help` says.
  Changes(since~ : String?, follow~ : Bool)
  /// `db`, as `--help` says.
  Db(DbVerb)
  /// `briefs`, as `--help` says.
  Briefs
  /// `monitor`, as `--help` says.
  Monitor(interval_ms~ : Int32, steps~ : Int32)
  /// `job`, as `--help` says.
  Job(JobVerb)
}

///|
/// The verbs of `mandate`.
#derive(Eq, Debug)
pub(all) enum MandateVerb {
  /// `mandate list`: List mandates.
  List
  /// `mandate show`: Pick up the current brief.
  Show(id~ : String)
  /// `mandate history`: Read up to 50 records oldest first.
  History(id~ : String, since~ : Int32)
  /// `mandate create`: Record the request and your interpretation.
  Create(id~ : String, key~ : String, dry_run~ : Bool, words~ : String, outcome~ : String, scope~ : String, criterion~ : Array[String], priority~ : String?, mode~ : String?, deadline~ : String?, notify_only~ : Bool, next~ : String)
  /// `mandate steer`: Replace the instructions and criteria, keeping omitted
  /// constraints. Revalidate all criteria.
  Steer(id~ : String, key~ : String, revision~ : Int32, dry_run~ : Bool, words~ : String, outcome~ : String, scope~ : String, criterion~ : Array[String], priority~ : String?, mode~ : String?, deadline~ : String?, notify_only~ : Bool, allow_validation~ : Bool, clear_deadline~ : Bool, next~ : String)
  /// `mandate report`: Record findings and the next step.
  Report(id~ : String, key~ : String, revision~ : Int32, dry_run~ : Bool, next~ : String, status~ : String, fact~ : String, reference~ : String?, check~ : Int32?, validation~ : String?, withdraw~ : Int32?, failed~ : String?, hypothesis~ : String?, before~ : String?, after~ : String?, timing~ : String?, resources~ : String?, quality~ : String?, unknowns~ : String?, measured~ : Int32?, value~ : String?, unit~ : String?, subject~ : String?, hold~ : String?, drop~ : String?)
  /// `mandate measure`: Say how a criterion is read: which way is better, and
  /// the file its values are in, read by the runner itself.
  Measure(id~ : String, revision~ : Int32, dry_run~ : Bool, check~ : Int32?, unit~ : String?, better~ : String?, repo~ : String?, git_ref~ : String?, file~ : String?, value_field~ : String?, subject_field~ : String?, time_field~ : String?, off~ : Bool)
  /// `mandate finish`: Require validation of each criterion. Close finite or
  /// time-boxed work, or start another ongoing round.
  Finish(id~ : String, key~ : String, revision~ : Int32, dry_run~ : Bool)
  /// `mandate pause`: Suspend action.
  Pause(id~ : String, key~ : String, revision~ : Int32, dry_run~ : Bool)
  /// `mandate resume`: Continue paused work.
  Resume(id~ : String, key~ : String, revision~ : Int32, dry_run~ : Bool)
  /// `mandate stop`: End without claiming success.
  Stop(id~ : String, key~ : String, revision~ : Int32, dry_run~ : Bool)
}

///|
/// The verbs of `runner`.
#derive(Eq, Debug)
pub(all) enum RunnerVerb {
  /// `runner enable`: Enroll a mandate, start its watcher and prove its first
  /// handoff, without local quotas unless given numbers.
  Enable(id~ : String, budget~ : Int32?, seconds~ : Int32?, unlimited~ : Bool)
  /// `runner disable`: Withdraw a mandate.
  Disable(id~ : String)
  /// `runner explore`: Let an enrolled ongoing mandate explore other directions
  /// while a check waits; --policy sets proactive, evidence or off.
  Explore(id~ : String, off~ : Bool, policy~ : String?, research~ : String?)
  /// `runner research`: Read what an exploring mandate's research concluded:
  /// each thread's current conclusion, its sources, decision, experiment and
  /// what would reopen it.
  Research(id~ : String, decision~ : String?, all~ : Bool)
  /// `runner questions`: Read a mandate's open questions, each by its number,
  /// and those told and not answered or refused, with why.
  Questions(id~ : String)
  /// `runner harms`: Read the harm done to every followed mandate, the greatest
  /// first, then what the runner's own calls cost.
  Harms
  /// `runner requests`: Read what people wrote on a mandate's followed issues
  /// that no report has settled, whole, with no tracker.
  Requests(id~ : String)
  /// `runner resolve`: Record a plan as taken or reconcile an uncertain
  /// attempt.
  Resolve(id~ : String)
  /// `runner compare`: Compare paired timings for one mandate, and read what it
  /// brought and cost.
  Compare(id~ : String)
  /// `runner status`: Read local state.
  Status
  /// `runner once`: Queue one bounded pass.
  Once
  /// `runner start`: Start watching for due work.
  Start
  /// `runner stop`: Cancel all runner jobs.
  Stop
  /// `runner bind`: Make the calling agent conversation in Rex a mandate's
  /// origin, replacing any other.
  Bind(id~ : String)
  /// `runner unbind`: End a mandate's origin: it is parked until bound again.
  Unbind(id~ : String)
  /// `runner turn`: Read the details of a turn delivered to this conversation,
  /// and how to report it.
  Turn(id~ : String, turn~ : Int32, issues~ : Bool)
  /// `runner answer`: Send the report of a turn delivered to this conversation.
  Answer(id~ : String, turn~ : Int32, token~ : String?, report~ : String)
}

///|
/// The verbs of `briefing`.
#derive(Eq, Debug)
pub(all) enum BriefingVerb {
  /// `briefing show`: Read the current picture.
  Show(id~ : String?)
  /// `briefing changes`: Read unacknowledged changes.
  Changes(id~ : String?)
  /// `briefing acknowledge`: Record a local briefing.
  Acknowledge
  /// `briefing follow`: Replace the source and explicit notification policy.
  Follow(mandate~ : String, revision~ : Int32, source~ : String, digest~ : Bool, alerts~ : Bool)
  /// `briefing forget`: Withdraw the source and policy.
  Forget(mandate~ : String, revision~ : Int32)
  /// `briefing tick`: Read crews and prepare any requested digest.
  Tick
  /// `briefing alert`: Prepare an authorized alert for the director.
  Alert(mandate~ : String, revision~ : Int32, key~ : String, reason~ : String, text~ : String, recommend~ : String, without~ : String, card~ : String?)
}

///|
/// The verbs of `db`.
#derive(Eq, Debug)
pub(all) enum DbVerb {
  /// `db export`: The whole store as JSON.
  Export
}

///|
/// The verbs of `job`.
#derive(Eq, Debug)
pub(all) enum JobVerb {
  /// `job list`: Every job.
  List
  /// `job show`: The job's state.
  Show(id~ : String)
  /// `job wait`: Its answer, once it has one.
  Wait(id~ : String, timeout~ : Int32?)
  /// `job follow`: Its events, then its answer.
  Follow(id~ : String)
  /// `job cancel`: Cancel it.
  Cancel(id~ : String)
  /// `job resume`: Queue a lost job again.
  Resume(id~ : String)
}

///|
/// The request as JSON: its command under `command`, its verb under `verb`,
/// its fields beside them, an optional field `null` when `None`.
pub impl ToJson for Request with fn to_json(self) {
  match self {
    Doctor => @help.tagged("doctor", [])
    Mandate(List) => @help.tagged("mandate", [], verb="list")
    Mandate(Show(id~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id))], verb="show")
    Mandate(History(id~, since~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id)), ("since", ToJson::to_json(since))], verb="history")
    Mandate(Create(id~, key~, dry_run~, words~, outcome~, scope~, criterion~, priority~, mode~, deadline~, notify_only~, next~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id)), ("key", ToJson::to_json(key)), ("dry_run", ToJson::to_json(dry_run)), ("words", ToJson::to_json(words)), ("outcome", ToJson::to_json(outcome)), ("scope", ToJson::to_json(scope)), ("criterion", ToJson::to_json(criterion)), ("priority", @help.nullable(priority)), ("mode", @help.nullable(mode)), ("deadline", @help.nullable(deadline)), ("notify_only", ToJson::to_json(notify_only)), ("next", ToJson::to_json(next))], verb="create")
    Mandate(Steer(id~, key~, revision~, dry_run~, words~, outcome~, scope~, criterion~, priority~, mode~, deadline~, notify_only~, allow_validation~, clear_deadline~, next~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id)), ("key", ToJson::to_json(key)), ("revision", ToJson::to_json(revision)), ("dry_run", ToJson::to_json(dry_run)), ("words", ToJson::to_json(words)), ("outcome", ToJson::to_json(outcome)), ("scope", ToJson::to_json(scope)), ("criterion", ToJson::to_json(criterion)), ("priority", @help.nullable(priority)), ("mode", @help.nullable(mode)), ("deadline", @help.nullable(deadline)), ("notify_only", ToJson::to_json(notify_only)), ("allow_validation", ToJson::to_json(allow_validation)), ("clear_deadline", ToJson::to_json(clear_deadline)), ("next", ToJson::to_json(next))], verb="steer")
    Mandate(Report(id~, key~, revision~, dry_run~, next~, status~, fact~, reference~, check~, validation~, withdraw~, failed~, hypothesis~, before~, after~, timing~, resources~, quality~, unknowns~, measured~, value~, unit~, subject~, hold~, drop~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id)), ("key", ToJson::to_json(key)), ("revision", ToJson::to_json(revision)), ("dry_run", ToJson::to_json(dry_run)), ("next", ToJson::to_json(next)), ("status", ToJson::to_json(status)), ("fact", ToJson::to_json(fact)), ("reference", @help.nullable(reference)), ("check", @help.nullable(check)), ("validation", @help.nullable(validation)), ("withdraw", @help.nullable(withdraw)), ("failed", @help.nullable(failed)), ("hypothesis", @help.nullable(hypothesis)), ("before", @help.nullable(before)), ("after", @help.nullable(after)), ("timing", @help.nullable(timing)), ("resources", @help.nullable(resources)), ("quality", @help.nullable(quality)), ("unknowns", @help.nullable(unknowns)), ("measured", @help.nullable(measured)), ("value", @help.nullable(value)), ("unit", @help.nullable(unit)), ("subject", @help.nullable(subject)), ("hold", @help.nullable(hold)), ("drop", @help.nullable(drop))], verb="report")
    Mandate(Measure(id~, revision~, dry_run~, check~, unit~, better~, repo~, git_ref~, file~, value_field~, subject_field~, time_field~, off~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id)), ("revision", ToJson::to_json(revision)), ("dry_run", ToJson::to_json(dry_run)), ("check", @help.nullable(check)), ("unit", @help.nullable(unit)), ("better", @help.nullable(better)), ("repo", @help.nullable(repo)), ("git_ref", @help.nullable(git_ref)), ("file", @help.nullable(file)), ("value_field", @help.nullable(value_field)), ("subject_field", @help.nullable(subject_field)), ("time_field", @help.nullable(time_field)), ("off", ToJson::to_json(off))], verb="measure")
    Mandate(Finish(id~, key~, revision~, dry_run~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id)), ("key", ToJson::to_json(key)), ("revision", ToJson::to_json(revision)), ("dry_run", ToJson::to_json(dry_run))], verb="finish")
    Mandate(Pause(id~, key~, revision~, dry_run~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id)), ("key", ToJson::to_json(key)), ("revision", ToJson::to_json(revision)), ("dry_run", ToJson::to_json(dry_run))], verb="pause")
    Mandate(Resume(id~, key~, revision~, dry_run~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id)), ("key", ToJson::to_json(key)), ("revision", ToJson::to_json(revision)), ("dry_run", ToJson::to_json(dry_run))], verb="resume")
    Mandate(Stop(id~, key~, revision~, dry_run~)) =>
      @help.tagged("mandate", [("id", ToJson::to_json(id)), ("key", ToJson::to_json(key)), ("revision", ToJson::to_json(revision)), ("dry_run", ToJson::to_json(dry_run))], verb="stop")
    Runner(Enable(id~, budget~, seconds~, unlimited~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id)), ("budget", @help.nullable(budget)), ("seconds", @help.nullable(seconds)), ("unlimited", ToJson::to_json(unlimited))], verb="enable")
    Runner(Disable(id~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id))], verb="disable")
    Runner(Explore(id~, off~, policy~, research~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id)), ("off", ToJson::to_json(off)), ("policy", @help.nullable(policy)), ("research", @help.nullable(research))], verb="explore")
    Runner(Research(id~, decision~, all~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id)), ("decision", @help.nullable(decision)), ("all", ToJson::to_json(all))], verb="research")
    Runner(Questions(id~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id))], verb="questions")
    Runner(Harms) => @help.tagged("runner", [], verb="harms")
    Runner(Requests(id~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id))], verb="requests")
    Runner(Resolve(id~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id))], verb="resolve")
    Runner(Compare(id~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id))], verb="compare")
    Runner(Status) => @help.tagged("runner", [], verb="status")
    Runner(Once) => @help.tagged("runner", [], verb="once")
    Runner(Start) => @help.tagged("runner", [], verb="start")
    Runner(Stop) => @help.tagged("runner", [], verb="stop")
    Runner(Bind(id~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id))], verb="bind")
    Runner(Unbind(id~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id))], verb="unbind")
    Runner(Turn(id~, turn~, issues~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id)), ("turn", ToJson::to_json(turn)), ("issues", ToJson::to_json(issues))], verb="turn")
    Runner(Answer(id~, turn~, token~, report~)) =>
      @help.tagged("runner", [("id", ToJson::to_json(id)), ("turn", ToJson::to_json(turn)), ("token", @help.nullable(token)), ("report", ToJson::to_json(report))], verb="answer")
    Briefing(Show(id~)) =>
      @help.tagged("briefing", [("id", @help.nullable(id))], verb="show")
    Briefing(Changes(id~)) =>
      @help.tagged("briefing", [("id", @help.nullable(id))], verb="changes")
    Briefing(Acknowledge) => @help.tagged("briefing", [], verb="acknowledge")
    Briefing(Follow(mandate~, revision~, source~, digest~, alerts~)) =>
      @help.tagged("briefing", [("mandate", ToJson::to_json(mandate)), ("revision", ToJson::to_json(revision)), ("source", ToJson::to_json(source)), ("digest", ToJson::to_json(digest)), ("alerts", ToJson::to_json(alerts))], verb="follow")
    Briefing(Forget(mandate~, revision~)) =>
      @help.tagged("briefing", [("mandate", ToJson::to_json(mandate)), ("revision", ToJson::to_json(revision))], verb="forget")
    Briefing(Tick) => @help.tagged("briefing", [], verb="tick")
    Briefing(Alert(mandate~, revision~, key~, reason~, text~, recommend~, without~, card~)) =>
      @help.tagged("briefing", [("mandate", ToJson::to_json(mandate)), ("revision", ToJson::to_json(revision)), ("key", ToJson::to_json(key)), ("reason", ToJson::to_json(reason)), ("text", ToJson::to_json(text)), ("recommend", ToJson::to_json(recommend)), ("without", ToJson::to_json(without)), ("card", @help.nullable(card))], verb="alert")
    Changes(since~, follow~) =>
      @help.tagged("changes", [("since", @help.nullable(since)), ("follow", ToJson::to_json(follow))])
    Db(Export) => @help.tagged("db", [], verb="export")
    Briefs => @help.tagged("briefs", [])
    Monitor(interval_ms~, steps~) =>
      @help.tagged("monitor", [("interval_ms", ToJson::to_json(interval_ms)), ("steps", ToJson::to_json(steps))])
    Job(List) => @help.tagged("job", [], verb="list")
    Job(Show(id~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id))], verb="show")
    Job(Wait(id~, timeout~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id)), ("timeout", @help.nullable(timeout))], verb="wait")
    Job(Follow(id~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id))], verb="follow")
    Job(Cancel(id~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id))], verb="cancel")
    Job(Resume(id~)) =>
      @help.tagged("job", [("id", ToJson::to_json(id))], verb="resume")
  }
}

///|
/// The request `json` holds, every key known: what [ToJson] writes, an
/// optional field or a flag also left out.
pub impl @json.FromJson for Request with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  let request : Request = match (fields.command(), fields.verb()) {
    ("doctor", None) => Doctor
    ("mandate", Some("list")) => Mandate(List)
    ("mandate", Some("show")) => Mandate(Show(id=fields.need("id")))
    ("mandate", Some("history")) =>
      Mandate(History(id=fields.need("id"), since=fields.or("since", 0)))
    ("mandate", Some("create")) =>
      Mandate(Create(id=fields.need("id"), key=fields.need("key"), dry_run=fields.or("dry_run", false), words=fields.need("words"), outcome=fields.need("outcome"), scope=fields.need("scope"), criterion=fields.need("criterion"), priority=fields.optional("priority"), mode=fields.optional("mode"), deadline=fields.optional("deadline"), notify_only=fields.or("notify_only", false), next=fields.need("next")))
    ("mandate", Some("steer")) =>
      Mandate(Steer(id=fields.need("id"), key=fields.need("key"), revision=fields.need("revision"), dry_run=fields.or("dry_run", false), words=fields.need("words"), outcome=fields.need("outcome"), scope=fields.need("scope"), criterion=fields.need("criterion"), priority=fields.optional("priority"), mode=fields.optional("mode"), deadline=fields.optional("deadline"), notify_only=fields.or("notify_only", false), allow_validation=fields.or("allow_validation", false), clear_deadline=fields.or("clear_deadline", false), next=fields.need("next")))
    ("mandate", Some("report")) =>
      Mandate(Report(id=fields.need("id"), key=fields.need("key"), revision=fields.need("revision"), dry_run=fields.or("dry_run", false), next=fields.need("next"), status=fields.or("status", "ready"), fact=fields.need("fact"), reference=fields.optional("reference"), check=fields.optional("check"), validation=fields.optional("validation"), withdraw=fields.optional("withdraw"), failed=fields.optional("failed"), hypothesis=fields.optional("hypothesis"), before=fields.optional("before"), after=fields.optional("after"), timing=fields.optional("timing"), resources=fields.optional("resources"), quality=fields.optional("quality"), unknowns=fields.optional("unknowns"), measured=fields.optional("measured"), value=fields.optional("value"), unit=fields.optional("unit"), subject=fields.optional("subject"), hold=fields.optional("hold"), drop=fields.optional("drop")))
    ("mandate", Some("measure")) =>
      Mandate(Measure(id=fields.need("id"), revision=fields.need("revision"), dry_run=fields.or("dry_run", false), check=fields.optional("check"), unit=fields.optional("unit"), better=fields.optional("better"), repo=fields.optional("repo"), git_ref=fields.optional("git_ref"), file=fields.optional("file"), value_field=fields.optional("value_field"), subject_field=fields.optional("subject_field"), time_field=fields.optional("time_field"), off=fields.or("off", false)))
    ("mandate", Some("finish")) =>
      Mandate(Finish(id=fields.need("id"), key=fields.need("key"), revision=fields.need("revision"), dry_run=fields.or("dry_run", false)))
    ("mandate", Some("pause")) =>
      Mandate(Pause(id=fields.need("id"), key=fields.need("key"), revision=fields.need("revision"), dry_run=fields.or("dry_run", false)))
    ("mandate", Some("resume")) =>
      Mandate(Resume(id=fields.need("id"), key=fields.need("key"), revision=fields.need("revision"), dry_run=fields.or("dry_run", false)))
    ("mandate", Some("stop")) =>
      Mandate(Stop(id=fields.need("id"), key=fields.need("key"), revision=fields.need("revision"), dry_run=fields.or("dry_run", false)))
    ("runner", Some("enable")) =>
      Runner(Enable(id=fields.need("id"), budget=fields.optional("budget"), seconds=fields.optional("seconds"), unlimited=fields.or("unlimited", false)))
    ("runner", Some("disable")) => Runner(Disable(id=fields.need("id")))
    ("runner", Some("explore")) =>
      Runner(Explore(id=fields.need("id"), off=fields.or("off", false), policy=fields.optional("policy"), research=fields.optional("research")))
    ("runner", Some("research")) =>
      Runner(Research(id=fields.need("id"), decision=fields.optional("decision"), all=fields.or("all", false)))
    ("runner", Some("questions")) => Runner(Questions(id=fields.need("id")))
    ("runner", Some("harms")) => Runner(Harms)
    ("runner", Some("requests")) => Runner(Requests(id=fields.need("id")))
    ("runner", Some("resolve")) => Runner(Resolve(id=fields.need("id")))
    ("runner", Some("compare")) => Runner(Compare(id=fields.need("id")))
    ("runner", Some("status")) => Runner(Status)
    ("runner", Some("once")) => Runner(Once)
    ("runner", Some("start")) => Runner(Start)
    ("runner", Some("stop")) => Runner(Stop)
    ("runner", Some("bind")) => Runner(Bind(id=fields.need("id")))
    ("runner", Some("unbind")) => Runner(Unbind(id=fields.need("id")))
    ("runner", Some("turn")) =>
      Runner(Turn(id=fields.need("id"), turn=fields.need("turn"), issues=fields.or("issues", false)))
    ("runner", Some("answer")) =>
      Runner(Answer(id=fields.need("id"), turn=fields.need("turn"), token=fields.optional("token"), report=fields.need("report")))
    ("briefing", Some("show")) => Briefing(Show(id=fields.optional("id")))
    ("briefing", Some("changes")) => Briefing(Changes(id=fields.optional("id")))
    ("briefing", Some("acknowledge")) => Briefing(Acknowledge)
    ("briefing", Some("follow")) =>
      Briefing(Follow(mandate=fields.need("mandate"), revision=fields.need("revision"), source=fields.need("source"), digest=fields.or("digest", false), alerts=fields.or("alerts", false)))
    ("briefing", Some("forget")) =>
      Briefing(Forget(mandate=fields.need("mandate"), revision=fields.need("revision")))
    ("briefing", Some("tick")) => Briefing(Tick)
    ("briefing", Some("alert")) =>
      Briefing(Alert(mandate=fields.need("mandate"), revision=fields.need("revision"), key=fields.need("key"), reason=fields.need("reason"), text=fields.need("text"), recommend=fields.need("recommend"), without=fields.need("without"), card=fields.optional("card")))
    ("changes", None) =>
      Changes(since=fields.optional("since"), follow=fields.or("follow", false))
    ("db", Some("export")) => Db(Export)
    ("briefs", None) => Briefs
    ("monitor", None) =>
      Monitor(interval_ms=fields.or("interval_ms", 60000), steps=fields.or("steps", 3))
    ("job", Some("list")) => Job(List)
    ("job", Some("show")) => Job(Show(id=fields.need("id")))
    ("job", Some("wait")) =>
      Job(Wait(id=fields.need("id"), timeout=fields.optional("timeout")))
    ("job", Some("follow")) => Job(Follow(id=fields.need("id")))
    ("job", Some("cancel")) => Job(Cancel(id=fields.need("id")))
    ("job", Some("resume")) => Job(Resume(id=fields.need("id")))
    (command, verb) => raise fields.unknown(command, verb)
  }
  fields.end()
  request
}
