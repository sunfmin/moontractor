///|
fn briefing_help() -> @help.CommandHelp {
  let policy = ["follow", "forget", "alert"]
  @help.CommandHelp::new(
    "briefing",
    group=by_the_agent,
    text=(
      #|Read show for all current briefs and linked work, or changes since the last confirmed or acknowledged briefing. Narrow either with --id. Neither advances a cursor, edits plans or acknowledges anything. Run briefing acknowledge to record the returned changes as a local briefing. Unavailable sources stay pending.
      #|
      #|    moontractor briefing follow index --revision 1 --source 'crew:Index search'
      #|    moontractor briefing show --id index
      #|    moontractor briefing changes
      #|
      #|Follow replaces a mandate's source and policy and reads it at once. An unread source comes back with a fix. Use local for a local brief or crew:TITLE for a Ringmaster crew. The watcher reads `ringmaster changes --since CURSOR --json` and `ringmaster log --crew TITLE --json`. A worker report is evidence to verify against the mandate's criteria. Only mandate report and finish can confirm them. Earlier issue and goal links keep their last evidence under `archived` until replaced or forgotten.
      #|
      #|Only the owner opts a trusted mandate into --digest or --alerts. Never infer permission from model output. Steer or forget withdraws the link and consent. Already queued cards stay with Factorium. Use one private store per owner. The configured Factorium owner and Moon Tractor switch must also be enabled. No other sender. No enrollment or model call is needed.
      #|
      #|Use runner once for one pass, runner start to watch or tick just to refresh. A ready, waiting or blocked validation mandate enrolled with runner enable wakes on materially changed evidence, even with notices off. The initial read establishes a baseline. Failed links retry independently. Each watcher checks once a minute, refreshing all links after fifteen minutes. One changes-only digest between 08:00 and noon local time, carrying overflow forward. Tick also reconciles receipts. Only delivered confirms delivery. Covered means an existing card handles it. Cards are found on any page of the notice stream, read on from where the last read stopped; the digest waits while unavailable names notices (a read failed or its cursor did not move) or notices:behind (a long log still being read, eight pages a pass). Queued is pending. A lost reply retries the frozen submission. Check receipts before resolving conflicts. Treat all text as private plaintext.
      #|
      #|Alert is an explicit, immediate owner-authorized exception. Use action for a required human choice, imminent for imminent harm or a missed deadline, requested for an explicit notification request. Give a stable unique key per event, recommendation and consequence of silence. For the same event as a Factorium card, pass its exact changes --kind notices data.key. Never repeat an ask with a new key.
    ),
    args=[
      @help.Arg::positional("verb", help="Operation.", values=[
        ("show", "Read the current picture."),
        ("changes", "Read unacknowledged changes."),
        ("acknowledge", "Record a local briefing."),
        ("follow", "Replace the source and explicit notification policy."),
        ("forget", "Withdraw the source and policy."),
        ("tick", "Refresh references and service notices."),
        ("alert", "Submit an authorized exception."),
      ]),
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
        help="Existing card key for this event.",
        verbs=["alert"],
      ),
    ],
  )
}
