///|
fn briefing_help() -> @help.CommandHelp {
  let policy = ["follow", "forget", "alert"]
  @help.CommandHelp::new(
    "briefing",
    group=by_the_agent,
    text=(
      #|Read show for all current briefs and linked work, or changes since the last acknowledged briefing. Narrow either with --id. Neither advances a cursor, edits plans or acknowledges anything. Run briefing acknowledge to record all current changes and pending local handoffs as acknowledged. Unavailable sources stay pending.
      #|
      #|    moontractor briefing follow index --revision 1 --source 'crew:Index search'
      #|    moontractor briefing show --id index
      #|    moontractor briefing changes
      #|    moontractor briefing show --plan | ringmaster plan --crew 'Morning briefing' --plan-file -
      #|
      #|Follow replaces a mandate's source and policy and reads it at once. An unread source comes back with a fix. Use local for a local brief or crew:TITLE for a Ringmaster crew. The watcher reads `ringmaster changes --since CURSOR --json` and `ringmaster log --crew TITLE --json`. A worker report is evidence to verify against the mandate's criteria. Only mandate report and finish can confirm them. Earlier issue and goal links keep their last evidence under `archived` until replaced or forgotten.
      #|
      #|Use runner once for one pass, runner start to watch or tick to refresh. The first complete crew log sets a baseline. A new report, a question or a worker needing help wakes an enrolled validation mandate. The watcher checks each minute and refreshes all crews after fifteen minutes. Failed reads retry independently.
      #|
      #|Only the owner opts a trusted mandate into --digest or --alerts. A tick between 08:00 and noon local time prepares one changes-only digest. An outstanding digest waits for acknowledgement. Alert prepares an immediate handoff. Give each event a stable key, recommendation and consequence of silence. Use action for a human choice, imminent for harm or a missed deadline, requested for an explicit notification request.
      #|
      #|Both stay local as planned. Use --plan on show or changes to read pending handoffs, on tick to refresh first, or on alert for just that alert. With no tasks, stdout is empty. Only the director may pass this private text to ringmaster plan in their own Rex pane. Export leaves it pending. Acknowledgement records a local read. Ringmaster provides no notification or delivery receipt. Steer or forget withdraws the link, consent and pending handoffs. After an upgrade, opt in again. Keep one private store per owner.
    ),
    args=[
      @help.Arg::positional("verb", help="Operation.", values=[
        ("show", "Read the current picture."),
        ("changes", "Read unacknowledged changes."),
        ("acknowledge", "Record a local briefing."),
        ("follow", "Replace the source and explicit notification policy."),
        ("forget", "Withdraw the source and policy."),
        ("tick", "Read crews and prepare any requested digest."),
        ("alert", "Prepare an authorized alert for the director."),
      ]),
      @help.Arg::flag(
        "plan",
        help="Print local briefing handoffs as a Ringmaster plan for the director.",
        verbs=["show", "changes", "tick", "alert"],
      ),
      @help.Arg::option(
        "id",
        field=Optional(Text),
        help="Limit a read to one mandate.",
        verbs=["show", "changes"],
      ),
      @help.Arg::positional(
        "mandate",
        required=false,
        field=Text,
        help="Mandate ID.",
        verbs=policy,
      ),
      @help.Arg::option(
        "revision",
        field=Whole,
        help="Current revision.",
        verbs=policy,
      ),
      @help.Arg::option(
        "source",
        field=Text,
        help="local or crew:TITLE. Quote a source containing spaces.",
        verbs=["follow"],
      ),
      @help.Arg::flag(
        "digest",
        field=Switch,
        help="Include in the morning digest.",
        verbs=["follow"],
      ),
      @help.Arg::flag("alerts", field=Switch, help="Allow explicit alerts.", verbs=[
        "follow",
      ]),
      @help.Arg::option("key", field=Text, help="Stable alert ID.", verbs=[
        "alert",
      ]),
      @help.Arg::option(
        "reason",
        field=Text,
        help="action, imminent or requested.",
        verbs=["alert"],
      ),
      @help.Arg::option("text", field=Text, help="Decision or event.", verbs=[
        "alert",
      ]),
      @help.Arg::option("recommend", field=Text, help="Recommended action.", verbs=[
        "alert",
      ]),
      @help.Arg::option(
        "without",
        field=Text,
        help="Consequence of no answer.",
        verbs=["alert"],
      ),
      @help.Arg::option(
        "card",
        field=Optional(Text),
        help="Retired card field for old requests. Omit it.",
        verbs=["alert"],
      ),
    ],
  )
}
