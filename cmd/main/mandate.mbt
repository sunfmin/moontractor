///|
fn mandates() -> @help.CommandHelp {
  let writes = [
    "create", "steer", "report", "finish", "pause", "resume", "stop",
  ]
  let direction = ["create", "steer"]
  let report = ["report"]
  fn required(
    name : String,
    help : String,
    verbs : Array[String],
  ) -> @help.Arg {
    @help.Arg::option(name, help~, field=Text, verbs~)
  }
  fn detail(name : String, help : String) -> @help.Arg {
    @help.Arg::option(name, help~, field=Optional(Text), verbs=report)
  }
  @help.CommandHelp::new(
    "mandate",
    group=by_the_agent,
    text=(
      #|Hand work to the next agent on this machine. Interpret the owner's words yourself. By default pursue the outcome through validation within existing authority. With `--notify-only`, just observe and notify. Nothing here runs the work or sends messages: a mandate created is only recorded. Asked to follow something, go on with briefing follow, then runner enable, which proves the follow works or says what is lacking.
      #|
      #|    moontractor mandate create index --key start --words 'Which index is faster?' --outcome 'Compare latency' --scope 'Read local samples' --criterion 'Time both indexes' --next 'Benchmark'
      #|    moontractor mandate show index
      #|    moontractor mandate report index --key timing --revision 1 --fact 'B was faster on sample A' --check 1 --validation measurement --reference timings.csv --before 3.2 --after 2 --next 'Review'
      #|    moontractor mandate finish index --key review --revision 2
      #|
      #|For create and steer give words, outcome, scope, at least one criterion and next. Steer keeps the current order, priority, mode and deadline unless explicitly changed. Use `--allow-validation` to lift a notification restriction and `--clear-deadline` to remove a deadline. Change a time box to finite or ongoing in the same call if removing its deadline. For report give fact and next. Use waiting for a named wake event or blocked for an obstacle. The brief keeps the last failure and hypothesis until replaced or steered.
      #|
      #|Report one satisfied criterion at a time with check, validation and reference. You attest that the fact verifies that criterion. Inspect the evidence first. This tool cannot check external artifacts. A failed beside a check describes an earlier attempt and still attests the check. To retire a check you attested and now know is refuted, report `--withdraw N --failed WHY`: its evidence goes, finish refuses until a new check N, the direction and other checks stay, and history keeps the original attestation. Finish from ready. An ongoing round clears validation for the next round.
      #|
      #|Reads answer `cursor` for changes alongside `mandates`, one `mandate` or `history` with `after` for the next page. Read show before acting. Respect status, scope and order. An expired mandate is unfinished. Review missing criteria and the last next step. Deadlines are evaluated on access.
      #|
      #|Writes answer the current mandate, changed and stale. Retry identical arguments with the same key. A stale report is logged without advancing the brief. A changed write is permanent (`undo: null`). Correct with steer or end pursuit with stop. History retains requests in plaintext. Omit secrets.
    ),
    args=[
      @help.Arg::positional("verb", help="Operation on the local store.", values=[
        ("list", "List mandates."),
        ("show", "Pick up the current brief."),
        ("history", "Read up to 50 records oldest first."),
        ("create", "Record the request and your interpretation."),
        (
          "steer", "Replace the instructions and criteria, keeping omitted constraints. Revalidate all criteria.",
        ),
        ("report", "Record findings and the next step."),
        (
          "finish", "Require validation of each criterion. Close finite or time-boxed work, or start another ongoing round.",
        ),
        ("pause", "Suspend action."),
        ("resume", "Continue paused work."),
        ("stop", "End without claiming success."),
      ]),
      @help.Arg::positional(
        "id",
        required=false,
        help="Stable name you choose. Omit for list.",
        field=Text,
        verbs=["show", "history", ..writes],
      ),
      @help.Arg::option(
        "since",
        help="For history, its previous after.",
        field=Whole,
        default="0",
        verbs=["history"],
      ),
      required("key", "Unique retry key per mandate and write.", writes),
      @help.Arg::option(
        "revision",
        help="Current revision for writes after creation.",
        field=Whole,
        verbs=writes[1:].to_owned(),
      ),
      @help.Arg::flag(
        "dry-run",
        help="Preview a write and roll it back.",
        field=Switch,
        verbs=writes,
      ),
      required(
        "words", "Original request or new direction verbatim.", direction,
      ),
      required("outcome", "Your interpretation of success.", direction),
      required("scope", "Boundaries and permissions.", direction),
      @help.Arg::option(
        "criterion",
        help="Measurable condition. Repeat in order.",
        field=List(Text),
        repeatable=true,
        verbs=direction,
      ),
      @help.Arg::option(
        "priority",
        help="Owner's priority. Defaults to normal on create.",
        field=Optional(Text),
        verbs=direction,
      ),
      @help.Arg::option(
        "mode",
        help="finite, ongoing or time-boxed. Defaults to finite on create.",
        field=Optional(Text),
        verbs=direction,
      ),
      @help.Arg::option(
        "deadline",
        help="Unix seconds. Required for time-boxed work.",
        field=Optional(Text),
        verbs=direction,
      ),
      @help.Arg::flag(
        "notify-only",
        help="Observe and notify only.",
        field=Switch,
        verbs=direction,
      ),
      @help.Arg::flag(
        "allow-validation",
        help="For steer, explicitly resume validation within scope.",
        field=Switch,
        verbs=["steer"],
      ),
      @help.Arg::flag(
        "clear-deadline",
        help="For steer, remove the deadline.",
        field=Switch,
        verbs=["steer"],
      ),
      required(
        "next",
        "Next action, wake event or blocker.",
        [..direction, "report"],
      ),
      @help.Arg::option(
        "status",
        help="ready, waiting or blocked.",
        field=Text,
        default="ready",
        verbs=report,
      ),
      required(
        "fact", "Observed result. A ticket status alone is no validation.", report,
      ),
      detail("reference", "Evidence location."),
      @help.Arg::option(
        "check",
        help="Number of a satisfied criterion, starting at 1. Requires validation and reference.",
        field=Optional(Whole),
        verbs=report,
      ),
      detail(
        "validation", "For a check, test, measurement or observation of the outcome.",
      ),
      @help.Arg::option(
        "withdraw",
        help="Number of a criterion whose earlier evidence is refuted, starting at 1. Requires failed. Never the same as check.",
        field=Optional(Whole),
        verbs=report,
      ),
      detail("failed", "Failed approach and why."),
      detail("hypothesis", "Open hypothesis."),
      detail("before", "Baseline seconds for the same workload as after."),
      detail("after", "New seconds. Give both timings or neither."),
      detail(
        "timing",
        "What kind of time before and after are, given with both. " +
        @core.timing_guide(),
      ),
      detail("resources", "Resource use with units."),
      detail("quality", "Quality comparison."),
      detail("unknowns", "What is still unknown."),
    ],
  )
}
