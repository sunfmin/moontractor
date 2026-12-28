///|
fn mandates() -> @help.CommandHelp {
  let writes = [
    "create", "steer", "report", "measure", "finish", "pause", "resume", "stop",
  ]
  let measure = ["measure"]
  let keyed = writes.filter(v => v != "measure")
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
  fn reading(name : String, help : String) -> @help.Arg {
    @help.Arg::option(name, help~, field=Optional(Text), verbs=measure)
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
      #|For create and steer give words, outcome, scope, at least one criterion and next. Steer keeps the current order, priority, mode and deadline unless explicitly changed. Use `--allow-validation` to lift a notification restriction and `--clear-deadline` to remove a deadline. Change a time box to finite or ongoing in the same call if removing its deadline. For report give fact and next. Use waiting for a named wake event or blocked for an obstacle. The brief keeps the last failure and hypothesis until replaced, dropped or steered.
      #|
      #|On an enrolled mandate, `report --status waiting` or `--status blocked` answers `wake` with the runner's plan for that wait. Read `due_reason`, `awaits` and `wakes_on` to see what can wake it. If only the owner can, `wake.fix` gives the option to go on. Leave it waiting for a decision, or report again with `--status ready`, a fresh `--key` and the current `--revision` for work that can start now. Time alone starts no exploration. A manual wait sets no timer and keeps any await named by the agent. With `--dry-run`, `wake.preview` is true.
      #|
      #|Report one satisfied criterion at a time with check, validation and reference. You attest that the fact verifies that criterion. Inspect the evidence first. This tool cannot check external artifacts. A failed beside a check describes an earlier attempt and still attests the check. To retire a check you attested and now know is refuted, report `--withdraw N --failed WHY`: its evidence goes, finish refuses until a new check N, the direction and other checks stay, and history keeps the original attestation. Finish from ready. An ongoing round clears validation for the next round.
      #|
      #|What a brief says of its goal is the latest observation, dated (docs/adr/0087). Evidence, failure and hypothesis each give their age: the observations, releases and updates since. A pass holds until its criterion is observed again. What is old, or observed again since, moves to `to_settle`: it was so, and is not known to be now. Settle it in a report with `--hold`, `--drop` or a new `--check`. A check verified clears the failure of that check.
      #|
      #|A criterion that is a quantity keeps a series. Say once how it is read, at the mandate's current revision; saying it again replaces it:
      #|
      #|    moontractor mandate measure index --revision 2 --check 1 --better lower --unit s --repo ~/src/index --git-ref origin/main --file bench/runs.jsonl --value-field 'total_s - queue_s' --subject-field version --time-field start
      #|
      #|The file is read at once, then each minute by a running watcher while the mandate is enrolled, with no model. `measured` gives the latest value, and `unread` says why a source gives none. With no file, give each value in a report: `--measured 1 --value 945 --subject 0.1.135`. Once the newest are clearly worse than the best before them, or a verified criterion fails, the mandate is woken and its turn says so first, once each time it turns.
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
          "measure", "Say how a criterion is read: which way is better, and the file its values are in, read by the runner itself.",
        ),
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
      required("key", "Unique retry key per mandate and write.", keyed),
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
        help="Number of a satisfied criterion, starting at 1. Requires validation and reference. For measure, the criterion it reads.",
        field=Optional(Whole),
        verbs=[..report, ..measure],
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
      @help.Arg::option(
        "measured",
        help="Number of the criterion that value observes, when check does not name it: an observation, not a pass.",
        field=Optional(Whole),
        verbs=report,
      ),
      detail("value", "The quantity observed, a number."),
      @help.Arg::option(
        "unit",
        help="The unit of the value.",
        field=Optional(Text),
        verbs=[..report, ..measure],
      ),
      detail("subject", "What it was observed on: a version or a run."),
      detail(
        "hold", "Which of failed and hypothesis you saw still holds, a comma between.",
      ),
      detail(
        "drop", "Which of failed, hypothesis and check N no longer holds or is not known to, a comma between.",
      ),
      reading("better", "Which way is better, lower or higher."),
      reading("repo", "The local git repository its file is in."),
      reading("git-ref", "The ref the file is read at, such as origin/main."),
      reading("file", "The JSON-lines file in that repository, a row a line."),
      reading(
        "value-field", "The field of a row that holds the value, or one less others: total_s - queue_s.",
      ),
      reading("subject-field", "The field that names a row's version or run."),
      reading("time-field", "The field that dates a row, Unix seconds."),
      @help.Arg::flag(
        "off",
        help="Read this criterion no more. What was observed is kept.",
        field=Switch,
        verbs=measure,
      ),
    ],
  )
}
