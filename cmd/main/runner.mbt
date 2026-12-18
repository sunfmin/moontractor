///|
fn runner_help() -> @help.CommandHelp {
  @help.CommandHelp::new(
    "runner",
    group=by_the_agent,
    text=(
      #|Use on trusted local mandates only. Installing and creating mandates leave automation off. Never enroll tasks owned by Factorium. Enabling authorizes sending the current brief and recent evidence to fresh agents via stablehand. Keep secrets out. Notify-only work stays manual.
      #|
      #|    moontractor runner enable index --budget 5 --seconds 120
      #|    moontractor runner once --wait --timeout 180
      #|    moontractor runner status
      #|    moontractor runner start
      #|    moontractor runner stop
      #|
      #|Start queues a detached Tide job that watches this store. Run start again after interruption or reboot. Stop cancels runner jobs in this store and keeps enrollment. Once queues at most one turn. Both return a job ID. Follow with job show, follow or wait. With --wait, once answers the result instead. Timeout bounds the wait only. Keep a job slot free for other commands.
      #|
      #|Use a dedicated store and trusted working directory. Stablehand picks Codex (read-only sandbox) or Claude Code (tools disabled) and supplies its login. The agent gets a bounded history and can report evidence and request finish. It cannot steer. A nonblank failed field prevents completion and withdraws evidence for the named check until a successful recheck. A manual report's failed beside a check describes an earlier attempt; it withdraws a check only with `--withdraw`. Missing or stale windows and usage of 80 percent or more defer work. Diagnose reads the books. Refresh with stablehand read ACCOUNT, which can spend a turn on Claude. Old Codex readings refresh on demand.
      #|
      #|Each pass takes one due mandate. Priorities are urgent, high, normal (including other labels), low. Within priority, unblock and verify ahead of ordinary work, then explore. Waiting improves rank. The earliest deadline wins otherwise equal ties. Split independent branches into separate mandates. Report with status ready when a named event arrives. An agent may request a timed wake even when nothing changed. Repeated stalls delay review until both the timer and backoff have elapsed. Status shows the effective wake in due_ms and explains review delays in due_reason. A finite wait without a timer needs a signal. Ongoing work also explores after quiet periods, backing off on unchanged results. Repeated failures require a review of evidence, an alternative with a falsifier and a separate experiment.
      #|
      #|Stop, disable or mandate pause to interrupt. A failed process or incomplete engine turn is uncertain even if it printed a report. A rejected report requires a fresh manual report or steer. Inspect remaining budget before renewing with enable. Status gives Unix milliseconds for due_ms and retry_ms. A missing due time means no dispatch. Wait measures time since due and elapsed measures the attempt. The totals count launches, including failed ones. Unknown token usage is null. All history is local plaintext.
      #|
      #|For compare, run alternating before and after trials on one fixed workload. Record each pair in order with mandate report, --before and --after in seconds, the same --reference naming the benchmark and --quality equal after checking both outputs. Record failures too. A steer starts a new series. Five comparable pairs with separated ranges show improvement or regression. Overlap gives noise. Other series are insufficient.
      #|
      #|    moontractor runner compare index | jq .runs | pstack-cli bench compare --runs -
      #|
      #|Status shows enrollment, remaining calls, wake times, current jobs, unresolved external work and recent attempts. Diagnose checks stablehand without starting an agent. For uncertain work check the reported job and external process, reconcile the effects and report findings manually. Only then resolve the attempt by number to release the hold.
    ),
    args=[
      @help.Arg::positional("verb", help="Operation.", values=[
        ("enable", "Enroll a mandate or renew its call budget."),
        ("disable", "Withdraw a mandate."),
        ("resolve", "Confirm an uncertain external attempt is reconciled."),
        ("compare", "Compare paired timings for one mandate."),
        ("status", "Read local state."),
        ("diagnose", "Check measured capacity."),
        ("once", "Queue one bounded pass."),
        ("start", "Start watching for due work."),
        ("stop", "Cancel all runner jobs."),
      ]),
      @help.Arg::positional(
        "id",
        required=false,
        help="Mandate ID for enable, compare or disable, attempt number for resolve.",
        field=Text,
        verbs=["enable", "disable", "resolve", "compare"],
      ),
      @help.Arg::option(
        "budget",
        help="Total fresh calls to allow, including reviews.",
        default="8",
        field=Whole,
        verbs=["enable"],
      ),
      @help.Arg::option(
        "seconds",
        help="Time limit per call, at most 900 seconds.",
        default="120",
        field=Whole,
        verbs=["enable"],
      ),
      @help.Arg::flag("wait", help="Wait for once to finish.", verbs=["once"]),
      @help.Arg::option("timeout", help="Seconds to wait with --wait.", verbs=[
        "once",
      ]),
    ],
  )
}
