///|
fn runner_help() -> @help.CommandHelp {
  @help.CommandHelp::new(
    "runner",
    group=by_the_agent,
    text=(
      #|Use on trusted local mandates only. Installing and creating mandates leave automation off. Never enroll tasks owned by Factorium. Enabling authorizes sending the current brief and recent evidence to fresh agents via stablehand. Keep secrets out. Notify-only work stays manual.
      #|
      #|    moontractor runner enable index
      #|    moontractor runner once --wait --timeout 180
      #|    moontractor runner status
      #|    moontractor runner start
      #|    moontractor runner stop
      #|
      #|Start queues a detached Tide job that watches this store. Run start again after interruption or reboot. Stop cancels runner jobs in this store and keeps enrollment. Once queues at most one turn. Both return a job ID. Follow with job show, follow or wait. With --wait, once answers the result instead. Timeout bounds the wait only. Keep a job slot free for other commands.
      #|
      #|Use a dedicated store and trusted working directory. Stablehand picks Codex (read-only sandbox) or Claude Code (tools disabled) and supplies its login. The agent gets a bounded history and can report evidence and request finish. It cannot steer. A nonblank failed field prevents completion and withdraws evidence for the named check until a successful recheck. A manual report's failed beside a check describes an earlier attempt; it withdraws a check only with `--withdraw`. Missing or stale windows, a window at its limit and, for a mandate with numbers, usage of 80 percent or more defer work; when stablehand's pick is unusable, the other engine is asked once under the same stop and its own reading judged. Diagnose reads the books. Refresh with stablehand read ACCOUNT, which can spend a turn on Claude. Old Codex readings refresh on demand.
      #|
      #|## Main sessions
      #|
      #|Each enrolled mandate has one main session: the engine's own conversation, started on its first real turn and resumed by its explicit id on every later one, in the directory it began in (docs/adr/0011). A resumed turn gets a delta: why it woke, the brief as the store holds it now, new linked evidence, the tracker it may write now, and once anything pending, such as an independent review's answer. The same read-only sandbox or disabled tools hold on every turn. A review runs outside the session and keeps nothing. The store, never the session, is the authority. A steer, stop, disable, lost reply, missing session, change of engine or account, or a context past half its window closes the session; the next turn starts a new one from the store's checkpoint: the brief, the last six requests and three results, linked evidence. No turn runs and nothing is charged when the engine no longer holds the session. Status lists sessions (id, engine, account, dir, turns, context, why each ended) and gives each attempt its session, wake and prompt_bytes. To continue one by hand, run `claude --resume ID` or `codex resume ID` in its dir on its account, while the runner is stopped. Reset closes the session and keeps everything else:
      #|
      #|    moontractor runner reset index
      #|
      #|## Origins
      #|
      #|A mandate created by an agent conversation running in a Rex terminal block has that conversation as its origin (docs/adr/0013): its Rex server's host, the block's session and id, the engine and its conversation id (Codex's CODEX_THREAD_ID, Claude Code's CLAUDE_CODE_SESSION_ID), verified by `rex whoami` naming the same block. Create answers `origin`: the binding, or why none was made (`bound: false`), or null outside Rex. Origins are identity only: enable still enrolls, and grant still gives tracker writes; what the person's conversation could do is no grant. Mandates from before have none, and none is guessed. Bind makes the calling conversation the origin, verified the same way, replacing any other; unbind ends it, and the mandate runs headless as before (main sessions). Status lists origins and why each ended. `delivers` is what the engine can do (Codex: true); `shown` is what was verified: whether the block, when last checked, showed that very conversation, as each wake requires (null while never checked, as for an origin bound before this check). Create and bind check it at once, and a runner as it starts, before any wake, and while it watches. Unless it is shown, the origin carries a `warning` that says why and how to go on with no setting changed: a Codex whose title has no `thread-id` item defers every wake, until resumed there as `codex resume THREAD -c 'tui.terminal_title=["thread-id","project"]'`, rebound or unbound.
      #|
      #|    moontractor runner bind index
      #|    moontractor runner unbind index
      #|
      #|A due turn of a mandate with an origin goes to that conversation, never to an engine the runner starts, by the same wake decisions, delivered once by the engine's own path to that exact conversation (Codex: `codex queue --thread`, which waits for a busy turn and leaves a draft alone). Before it, the block must be live on its verified Rex server and show the engine; a shell, another program or a server that cannot be verified defers it a minute, sending nothing, and a pending linked wake waits out the same minute, kept. No supported path reaches a live Claude Code conversation: its mandates wait, saying so, until unbound. One conversation takes one turn at a time; another mandate's waits for the report. The message is a few lines in the owner's language, no JSON (docs/adr/0014): the mandate, why now, what changed, the next step, the tracker grant when it changed since the last turn there, and one command that reads the turn's details: the rules, the brief, new evidence, anything told once, the grant and how to report; `--issues` adds the granted checkout's last 30 issues, read now. The conversation sends its report with the command the details name, then tells the person the outcome in a line or two:
      #|
      #|    moontractor runner turn index --turn 7
      #|    moontractor runner answer index --turn 7 --report '{"fact":"…","next":"…","status":"ready"}'
      #|
      #|A queued message is not a receipt: the turn stays `delivered` until its answer, which is kept only from that block and conversation, its block confirmed by `rex whoami` (or with the token a message of 0.1.8 named), while that origin is bound, once. The runner applies it on its next pass, as a reply, under its own lease, the mandate's revision and the grant the turn was shown, read again; a refused report is corrected once on the next delivered turn. A turn whose answer does not come stays visible; runner resolve TURN gives it up, and the next wake delivers a new one. A failed delivery says why in due_reason and waits for a signal; one that did not answer in time is uncertain, never sent again.
      #|
      #|A watching runner checks each origin every two seconds, with no model call. Only `rex block inspect` answering "not found", by the block's full id, on the server whose `whoami` names the bound host, is closure; a detached client, a busy or replaced chat, a timeout, a failed lookup or a server down is not. Confirmed closure ends the origin and stops its mandate, if active or paused, as mandate stop does: history kept, the link withdrawn, the grant revoked, outstanding turns superseded; a late answer is refused. It is never resumed, run headless or moved to another origin, and a closure of an origin since rebound stops nothing. A runner started again checks first, so a closure missed while none watched stops the mandate then.
      #|
      #|## Local quotas
      #|
      #|Enable with no numbers holds no local quotas: no count of calls, no timer on a call and no 80 percent reserve. Stablehand picks its account with --stop-percent 100, and a window at 100 percent, a missing or stale reading, no eligible account or stablehand unavailable still defer it five minutes. Every other rule holds: one call a turn, duplicate checks, holds on uncertain work, backoff, review, the time box, and the end of a call on pause, steer, stop, disable or a lost lease. --unlimited says the same explicitly. To opt one mandate into a count, a timer and the reserve, give --budget and --seconds together; one alone is refused, as is either beside --unlimited:
      #|
      #|    moontractor runner enable index --budget 5 --seconds 120
      #|
      #|Enabling again sets the policy again: with numbers, a count and a timer; with none, no quotas. A stored count, a spent 0 among them, stays until the owner enables again. Each mandate keeps its own policy in a shared store; a deferral at one policy does not hold the other. Status shows remaining and seconds as "unlimited" and stop_percent 100, or the numbers and 80; diagnose adds unlimited_capacity while a mandate without quotas is enrolled. Calls are still counted in totals. Enabling grants no tracker writes.
      #|
      #|Each pass takes one due mandate. Priorities are urgent, high, normal (including other labels), low. Within priority, unblock and verify ahead of ordinary work, then explore. Waiting improves rank. The earliest deadline wins otherwise equal ties. Split independent branches into separate mandates. Report with status ready when a named event arrives. Whether a call is due is decided without a model (docs/adr/0010). A mandate waiting or blocked without a timer of its own calls no one, finite or ongoing, however long it waits: only a material change of its followed source, what it awaits, or an owner update (a steer, or a manual report that is not itself a wait) wakes it, once, however many changes arrive meanwhile, also while a turn is in flight. A material change is one that can end a wait (docs/adr/0014): a status past work under way (ready, working, landing and parked are one), a reason, a wait added or met, stuck, an ask, or a comment by a person, the watch or a worker's decision; factorium's logs, workers' progress notes and echoes of the runner's own writes are not. A report may name what ends its wait in `await`: `installed:PROGRAM>=VERSION` (or `>`), which the runner checks itself each minute by running PROGRAM, found on its PATH, with `--version` alone; `linked`, the followed source, refused when none is followed; or `owner`. Status shows it in `awaits`, with what was last seen. A manual report of waiting or blocked is a wait like the agent's. An agent may ask for a timed wake (wake_seconds): a fallback check that new evidence comes before, or with not_before a time before which new evidence waits too. Repeated stalls delay review until both the timer and backoff have elapsed; a review whose experiment changed nothing is not run again until something new arrives. Status shows the effective wake in due_ms, hold true for a not-before, why in due_reason, and for a mandate that waits, wakes_on: what wakes it, and how to follow a source when it has none. Steering drops the followed source: follow the right one again at the new revision; a tracker grant never makes one. Ready work and an ongoing mandate's next round back off on unchanged results. Repeated failures require a review of evidence, an alternative with a falsifier and a separate experiment.
      #|
      #|Stop, disable or mandate pause to interrupt. A failed process or incomplete engine turn is uncertain even if it printed a report. A refused report keeps nothing; the main session is asked once, on its next turn, due immediately, to send it again corrected, with the reason (docs/adr/0012). A refused correction or review waits, its reason in due_reason, until new evidence or an owner report or steer. Inspect remaining budget before renewing a counted mandate with enable. Status gives Unix milliseconds for due_ms and retry_ms. A missing due time means no dispatch. Wait measures time since due and elapsed measures the attempt. The totals count launches, including failed ones. Unknown token usage is null. All history is local plaintext.
      #|
      #|For compare, run alternating before and after trials on one fixed workload. Record each pair in order with mandate report, --before and --after in seconds, the same --reference naming the benchmark and --quality equal after checking both outputs. Record failures too. A steer starts a new series. Five comparable pairs with separated ranges show improvement or regression. Overlap gives noise. Other series are insufficient.
      #|
      #|    moontractor runner compare index | jq .runs | pstack-cli bench compare --runs -
      #|
      #|Status shows enrollment, remaining calls, wake times, current jobs, unresolved external work and recent attempts. Diagnose checks stablehand without starting an agent. For uncertain work check the reported job and external process, reconcile the effects and report findings manually. Only then resolve the attempt by number to release the hold.
      #|
      #|## Tracker writes
      #|
      #|Fresh agents stay read-only unless the owner grants one enrolled validation mandate writes to the local Factorium tracker of one checkout. Grant names the mandate's current revision, as briefing follow does, and touches no budget, no seconds and no other mandate. Enable alone, notify-only work and an upgraded store grant nothing. Steer, stop, disable and revoke end a grant; grant again at the new revision to renew it.
      #|
      #|    moontractor runner grant index --checkout app --revision 4
      #|    moontractor runner revoke index
      #|
      #|A grant with no --writes, or with --unlimited, allows any number of writes under that one grant, still at most one a turn; status and the agent's tracker context show writes "unlimited". Give --writes, 1 to 20, for a count; grant again or revoke to change it. A grant spent to 0 stays spent until the owner grants again.
      #|
      #|A granted turn's prompt carries the checkout's last 30 issues, open and closed, untrusted; a turn delivered to an origin reads them on demand (`runner turn --issues`), and a requested write reads them again, fresh, for its duplicate checks. The agent may then ask for one write in its report, as flat fields beside fact, next and status:
      #|
      #|    {"tracker":"open","tracker_title":"…","tracker_seen":"command and what it printed","tracker_do":"…","tracker_check":"…","tracker_why":"…"}
      #|    {"tracker":"comment","tracker_issue":2,"tracker_seen":"…","tracker_why":"…"}
      #|
      #|The runner accepts it only after a successful turn whose report was applied, under the very grant the turn was shown and still live, with every text field nonblank, plain and at most 1200 characters, the title one line of 10 to 120 characters not starting with `-`, and nothing that looks like a key or token. A refused request is not charged. An open must not repeat the title of any listed issue; a comment goes only to an issue the mandate follows (briefing follow app#N, or one it opened) that is not closed. The runner, never the agent, chooses the checkout and the command: `factorium issue add <checkout> <title> --body-file -` or `factorium issue comment <checkout> <N> <text> --unless-landing`. Factorium's own refusals, maybe_duplicate among them, are recorded and never retried. An opened issue becomes the mandate's briefing source when it has none. Filing or closing an issue validates no criterion.
      #|
      #|Each write is kept before it is sent, at most one a turn and at most --writes per grant, and goes out once, only under the grant that kept it: one kept before a revoke or a new grant is never sent. A reply that is lost leaves it uncertain; later passes read the tracker for the marker line the write carries and mark it done when they find it, and never send it again. While one of a mandate's writes is unsettled it asks for no other. Status lists grants and the last writes, each prepared, sending, done, refused, revoked, uncertain or resolved, with its issue and why. Check an uncertain write in factorium issue show, then resolve its turn number to release it.
    ),
    args=[
      @help.Arg::positional("verb", help="Operation.", values=[
        (
          "enable", "Enroll a mandate, without local quotas unless given numbers.",
        ),
        ("disable", "Withdraw a mandate."),
        ("resolve", "Confirm an uncertain external attempt is reconciled."),
        ("compare", "Compare paired timings for one mandate."),
        ("status", "Read local state."),
        ("diagnose", "Check measured capacity."),
        ("once", "Queue one bounded pass."),
        ("start", "Start watching for due work."),
        ("stop", "Cancel all runner jobs."),
        ("grant", "Let one mandate write one checkout's tracker."),
        ("revoke", "End a mandate's tracker grant."),
        (
          "reset", "Close a mandate's main session: its next turn starts a new one from the store.",
        ),
        (
          "bind", "Make the calling agent conversation in Rex a mandate's origin, replacing any other.",
        ),
        ("unbind", "End a mandate's origin: it runs headless."),
        (
          "turn", "Read the details of a turn delivered to this conversation, and how to report it.",
        ),
        ("answer", "Send the report of a turn delivered to this conversation."),
      ]),
      @help.Arg::positional(
        "id",
        required=false,
        help="Mandate ID for enable, compare, disable, grant, revoke, reset, bind, unbind, turn or answer, attempt number for resolve.",
        field=Text,
        verbs=[
          "enable", "disable", "resolve", "compare", "grant", "revoke", "reset",
          "bind", "unbind", "turn", "answer",
        ],
      ),
      @help.Arg::option(
        "turn",
        help="The turn number the delivered message names.",
        field=Whole,
        verbs=["turn", "answer"],
      ),
      @help.Arg::flag(
        "issues",
        field=Switch,
        help="Also list the granted checkout's last 30 issues, open and closed, read now.",
        verbs=["turn"],
      ),
      @help.Arg::option(
        "token",
        help="The turn's token, from a message of a version before 0.1.8; none is needed now.",
        field=Optional(Text),
        verbs=["answer"],
      ),
      @help.Arg::option(
        "report",
        help="The turn's report: one flat JSON object, as the delivered message asks.",
        field=Text,
        verbs=["answer"],
      ),
      @help.Arg::option(
        "budget",
        help="Total fresh calls to allow, including reviews; with --seconds, and none counted when neither is given.",
        field=Optional(Whole),
        verbs=["enable"],
      ),
      @help.Arg::option(
        "seconds",
        help="Time limit per call, 1 to 900 seconds; with --budget, and no timer when neither is given.",
        field=Optional(Whole),
        verbs=["enable"],
      ),
      @help.Arg::option(
        "checkout",
        help="The one Factorium checkout whose tracker the mandate may write.",
        field=Text,
        verbs=["grant"],
      ),
      @help.Arg::option(
        "revision",
        help="The mandate's current revision.",
        field=Whole,
        verbs=["grant"],
      ),
      @help.Arg::option(
        "writes",
        help="Tracker writes the grant allows in all, 1 to 20; none counted when not given.",
        field=Optional(Whole),
        verbs=["grant"],
      ),
      @help.Arg::flag(
        "unlimited",
        field=Switch,
        help="The default, said explicitly. Enable: no call count, no call timer and no 80 percent reserve for this mandate. Grant: no count of writes. Not with --budget, --seconds or --writes.",
        verbs=["enable", "grant"],
      ),
      @help.Arg::flag("wait", help="Wait for once to finish.", verbs=["once"]),
      @help.Arg::option("timeout", help="Seconds to wait with --wait.", verbs=[
        "once",
      ]),
    ],
  )
}
