///|
fn briefing_help() -> @help.CommandHelp {
  let policy = ["follow", "forget", "alert"]
  @help.CommandHelp::new(
    "briefing",
    group=by_the_agent,
    text=(
      #|Read show for all current briefs and linked work, or changes since the last confirmed or acknowledged briefing. Narrow either with --id. Neither advances a cursor, edits plans or acknowledges anything. Run briefing acknowledge to record the returned changes as a local briefing. Unavailable sources stay pending.
      #|
      #|    moontractor briefing follow index --revision 1 --source goal:7
      #|    moontractor briefing show --id index
      #|    moontractor briefing changes
      #|
      #|Follow replaces one mandate's source and policy, and reads the source at once: `unread` in its answer says it could not, with the `fix`. Use local without a tracker, a Factorium checkout#number or goal:number. This only observes. Check comments and releases, especially cut waits and closures without finished work. Verify the original criteria directly with mandate report and finish. Never infer verification from tracker state. Before pursuing a proven blocker check scope and search existing issues including closed ones. Attach evidence or file once through the host's authorized workflow. After an interruption reconcile there before any retry. Return to the original outcome. Keep incidental improvements as notes.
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
        help="local, goal:N or checkout#N.",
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
