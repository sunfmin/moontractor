///|
fn runner_help() -> @help.CommandHelp {
  @help.CommandHelp::new(
    "runner",
    group=by_the_agent,
    text=(
      #|Use on trusted local mandates only. Installing and creating mandates leave automation off. Never enroll tasks owned by Factorium. Moon Tractor runs no model of its own (docs/adr/0015): each due turn of an enrolled mandate goes to its origin, the agent conversation in Rex that created it or was bound to it, and only an independent review starts a fresh reviewer, in a Rex terminal of its own beside it. Whether anything is due is decided without a model or a credential. Enabling authorizes showing the current brief and recent evidence to that conversation, and to a review's reviewer. Keep secrets out. Notify-only work stays manual.
      #|
      #|    moontractor runner enable index
      #|    moontractor runner status
      #|    moontractor runner stop
      #|
      #|## The first handoff
      #|
      #|Enabling is how to start following, from the conversation that should take the turns, after create and briefing follow (docs/adr/0082). Enabled is not followed yet: only `"confirmed": true` in `startup` says that it works. Enable starts a watcher when none runs, has the mandate's first useful turn delivered to its origin, and waits at most 15 seconds for that, never for the report. Its `startup` then names the `step` it stands at (mandate, origin, watcher, delivery, answer, report, source, wake), `why`, and the `fix`; at best `answer`: the turn is in the conversation and comes next. Do that turn. Its `runner answer` waits, as long at most, until the watcher has applied the report, read the followed source and checked what wakes the mandate next (an awaited program is asked its version), then answers `startup` too.
      #|
      #|Confirmed, `startup.tell` says in the person's words' language what ran, what came of it and what wakes it next, with what was not tried since trying would publish something, such as a tracker write. Tell the person that, once. It is given once, to a command in the mandate's own conversation, or, when none was there to take it, with the next turn's message; no turn is made for it. Until then tell the person what is lacking, never that the follow works: saved, enabled, queued, typed and received are each no proof.
      #|
      #|After the fix, enable again: it goes on from the step that lacked, tries a refused or deferred delivery at once, and repeats nothing done, across restarts, a new origin and an upgrade. A pause, a stop and a wait set before hold: nothing is typed for the proof's sake, and the turn that ends the wait gives it. Status lists each in `startups`, with its proof (turn, origin, watcher, source, `unverified`) for a handover. A mandate enrolled before this existed owes none.
      #|
      #|## Watching
      #|
      #|    moontractor runner start
      #|    moontractor runner once --wait --timeout 180
      #|
      #|Start queues a detached Tide job that watches this store. Run start again after interruption or reboot. Stop cancels runner jobs in this store and keeps enrollment. Once queues at most one turn. Both return a job ID. Follow with job show, follow or wait. With --wait, once answers the result instead. Timeout bounds the wait only. Keep a job slot free for other commands.
      #|
      #|Use a dedicated store and trusted working directory. A turn delivered to the origin asks the agent already there to take the next step itself: the ordinary edits, runs, verification and improvements it needs, under its own project's rules and the person's actual scope, with no permission ceremony. The read-only step and the tracker grants earlier turns named no longer hold, and a conversation an earlier turn told so hears it once. Explicit restrictions of the person or the mandate, notify-only, pause and stop hold, and a repository Factorium manages changes through its local tracker, never by editing or pushing its base or proving branch. The experiment, a retry, a correction, a timed check and any follow-up stay in that conversation: nothing is delegated through the prompt. The agent reports evidence and can request finish. It cannot steer. A nonblank failed field prevents completion and withdraws evidence for the named check until a successful recheck. A manual report's failed beside a check describes an earlier attempt; it withdraws a check only with `--withdraw`.
      #|
      #|## No origin
      #|
      #|A mandate with no origin (created outside Rex or before origins, a capture that did not verify, or unbound by the owner) is recorded, readable and can be bound, but runs no model and queues nothing on its own: its plan says why in due_reason, with the command that binds it. Nothing is sent to whichever window is focused, and nothing is started in its place. Engine sessions an earlier runner kept are retired as the store upgrades, their history and usage kept in status `sessions`; nothing resumes them, and an uncertain attempt of theirs stays held until resolved, never replayed.
      #|
      #|## Origins
      #|
      #|A mandate created by an agent conversation running in a Rex terminal block has that conversation as its origin (docs/adr/0013): its Rex server's host, the block's session and id, the engine and its conversation id, as the client gives its own tool processes (Codex's CODEX_THREAD_ID, Claude Code's CLAUDE_CODE_SESSION_ID, Antigravity CLI's ANTIGRAVITY_CONVERSATION_ID, engine `agy`), and where the client keeps its state (CODEX_HOME, CLAUDE_CONFIG_DIR, else under HOME), verified by `rex whoami` naming the same block. An ordinary block the person opened with `rex new` is as good as any; run inside another client's tool, so that the environment names two, the one the block shows now is bound, and neither when that is not exactly one. Create answers `origin`: the binding, or why none was made (`bound: false`), or null outside Rex. Origins are identity only: enable still enrolls. Mandates from before have none, and none is guessed. Bind makes the calling conversation the origin, verified the same way, replacing any other; unbind ends it, and the mandate is parked until bound again. Status lists origins and why each ended. `delivers` is what the engine can do (Codex, Claude Code, agy: true); `shown` is what was verified: whether the block, when last checked, showed that very conversation, as each wake requires (null while never checked, as for an origin bound before this check). Create and bind check it at once, and a runner as it starts, before any wake, and while it watches. Unless it is shown, the origin carries a `warning` that says why and how to go on with no setting changed: show the conversation there again (`codex resume THREAD -c 'tui.terminal_title=["thread-id","project"]'`, `claude --resume SESSION`, `agy --conversation ID`) or bind again. What tells it, the client's own signal, read with no model and nothing typed: Codex's terminal title, which names the thread only with a `thread-id` item (else every wake defers); for Claude Code, a process of the block's foreground process group (Rex `process`, then `lsof -a -g PGID`) whose `sessions/PID.json` names the session; for agy, such a process holding `presence/ID.lock` (held idle or busy) or `conversations/ID.db` (held during a turn) open, and no other conversation's of either. The last two are read on the runner's machine, so only for a Rex server on it (a Unix socket).
      #|
      #|    moontractor runner bind index
      #|    moontractor runner unbind index
      #|
      #|A due turn of a mandate with an origin goes to that conversation, never to an engine the runner starts, by the same wake decisions, delivered once, for every engine the same way (docs/adr/0018): `factorium-rex terminal deliver --handle BLOCK --text=MESSAGE` with FACTORIUM_REX_SERVER set to the bound server, whatever server is the default, typing the message, newlines and all, and one Enter into the block. No interrupt, nothing read of or cleared from the input box first: text the person left there may be lost or sent with it, as the owner chose; a busy agent takes it as its client queues typed input. Before it, the block must be live on its verified Rex server and show that very conversation; a shell, another program, another conversation of the client or a server that cannot be verified defers it a minute, sending nothing, and a pending linked wake waits out the same minute, kept. One conversation takes one turn at a time; another mandate's waits for the report. The message is a few sentences in the owner's language, no JSON and no form (docs/adr/0016): what is new since the conversation's last update (a correction, a review's test, the owner's words, a followed topic that moved, each comment by its author, an awaited build the runner saw installed), what it changes and the step it enables; the mandate's purpose only where the conversation meets it or comes back to it after a long gap, another mandate's turn or an update it never answered. Last, apart, the command that reads the turn's details: the rules, the brief, new evidence, anything told once, the checkouts and how to report; `--issues` adds the last 30 issues of each, read now. The conversation sends its report with the command the details name, then tells the person what it found, what that changes and what is next, or the decision needed, without restating the update:
      #|
      #|    moontractor runner turn index --turn 7
      #|    moontractor runner answer index --turn 7 --report '{"fact":"…","next":"…","status":"ready"}'
      #|
      #|Typed is not a receipt, whether factorium-rex answers `submitted` or `queued`: the turn stays `delivered` until its answer, which is kept only from that block and conversation, its block confirmed by `rex whoami` (or with the token a message of 0.1.8 named), while that origin is bound, once. The runner applies it on its next pass, as a reply, under its own lease, and the mandate's revision, read again; a refused report is corrected once on the next delivered turn. A turn whose answer does not come stays visible; runner resolve TURN gives it up, and the next wake delivers a new one. A delivery refused with nothing typed keeps its update: it says why in due_reason and is tried again after 1, then 2 minutes, then waits for a signal; refused for a block Rex no longer holds, it is closure. One that did not answer in time, or answered something else, is uncertain, never sent again, across restarts too.
      #|
      #|A watching runner checks each origin every two seconds, with no model call. Only `rex block inspect` answering "not found", by the block's full id, on the server whose `whoami` names the bound host, is closure; a detached client, a busy or replaced chat, a timeout, a failed lookup or a server down is not. A Codex origin's block is first asked in one `rex do` (the server's host id, then the block's title in its bound session); any other answer than the bound host and a title is asked as above. A `rex do` refused, timed out or garbled while the same pass's whoami names the bound host is not asked of that server for the next 1, then 2, 4, up to 16 passes, kept across restarts; the next probe it answers ends that, and nothing else of the server is kept (docs/adr/0037). A `rex` on the runner's PATH replaced since that refusal (another path, size or time) has the next skipped pass probe once, learning only an answer; the schedule stays (docs/adr/0042). Confirmed closure ends the origin and stops its mandate, if active or paused, as mandate stop does: history kept, the link withdrawn, outstanding turns superseded; a late answer is refused. It is never resumed, run elsewhere or moved to another origin, and a closure of an origin since rebound stops nothing. A runner started again checks first, so a closure missed while none watched stops the mandate then.
      #|
      #|An agent that exited, its block back at the shell, parks its mandate instead (docs/adr/0084): the origin's state is exited, nothing more is tried, and history, wakes and evidence stay. It takes a minute of looks that each find a shell in front and no other process on that terminal, on a server of this machine; an agent idle, signed out, suspended or showing another chat, an outage and a sleep are none, and stay bound. To go on, show the conversation again with the command due_reason names, then run `runner bind ID` there.
      #|
      #|A runner with nothing left to follow for 10 seconds ends by itself: its job is done, its answer `"runner": "ended"`. A bound mandate that only waits, or is paused, keeps it, as do an unsettled turn or review, an undelivered notice and a morning digest asked for. The next enable, bind, follow or alert that brings work starts one again; after `runner stop` only enable or start does.
      #|
      #|## Open requests
      #|
      #|What a person writes on a followed issue of an enrolled mandate, after that issue's first read, is an open request until a report settles it (docs/adr/0060): kept whole in this store, across restarts, a turn given up and a tracker that cannot be reached. Requests reads them, oldest first; status names their issues. A message tells the words it has room for and names the issues with an open request it left out or cut, in at most two messages each; no turn is due for one alone. A report of part of the work gives handled, a list of issues, and settles exactly the requests on these: "handled":["app#6"], or [] for none. Without handled it settles the new ones its own turn's linked evidence gives whole; an older one, or one cut there (…[cut]), stays open, its whole text read here. Stop, finish and briefing forget drop them.
      #|
      #|    moontractor runner requests index
      #|
      #|## Independent reviews
      #|
      #|After repeated stalls a mandate's next turn is an independent review, the one exception to one conversation. It runs only while its origin is bound and shows its conversation, as a delivered turn needs: a fresh reviewer, Codex in the origin's directory (and its home, for a Codex origin), whatever the origin's engine, started directly (`codex exec --ephemeral --no-subagents`), with no shell, in a new window of the origin's Rex session that takes no focus, labelled `moontractor review ID turn N`.
      #|
      #|It works with the rights the host's own Codex configuration gives there, as a Codex the person starts in that directory does: Moon Tractor sets none, neither fewer nor more (docs/adr/0081). It gets the brief, why it was due, linked evidence, the last three results and the tracker, and no history. Under the project's rules and the mandate's scope it may read, run, edit, test, run its experiment itself and use local Factorium; it starts no agent of its own, and finishing or steering stays with the origin.
      #|
      #|Its answer comes back through a file of the runner's and is applied once: review, fact and next, with observation (what the experiment it ran showed) or a new hypothesis, experiment and falsifier for the origin to run; acted, what it did itself; a verified criterion's check; and tracker writes, sent as any turn's. The origin is told all of it once, with the receipts, and repeats nothing it did. The reviewer never becomes the origin. While it runs, status `reviews` and the mandate's due_reason name its terminal and the command that shows it:
      #|
      #|    rex -S SERVER block focus BLOCK
      #|
      #|Rex refusing to start it starts none, and it is tried again in a minute. A launch Rex never confirmed is found again by its label, after a restart too, and never started twice; when Rex holds no terminal by that label, it is tried again in a minute. A terminal that closed without an answer, or one past its lifetime (enable's --seconds, else 1800 seconds), ends the review, the runner closing that terminal if still open, and the review waits for new evidence or an owner update. A steer, pause, stop, disable, rebind or the origin's closure while it runs discards its answer and closes its terminal; no other terminal is touched. Without Rex or without the origin it waits, saying why: never run hidden, and nothing is called independent that is not.
      #|
      #|## Local quotas
      #|
      #|Enable with no numbers holds no local quotas: no count of turns, and each reviewer's terminal lives at most 1800 seconds. --unlimited says the same explicitly. To count, give --budget and --seconds together: --budget turns in all, reviews included, and --seconds, 1 to 900, the lifetime of each reviewer's terminal; one alone is refused, as is either beside --unlimited:
      #|
      #|    moontractor runner enable index --budget 5 --seconds 120
      #|
      #|Enabling again sets the policy again: with numbers, a count and a lifetime; with none, no count. A stored count, a spent 0 among them, stays until the owner enables again. Status shows remaining and seconds as "unlimited", or the numbers. A refused delivery or a review Rex would not start is not counted.
      #|
      #|Each pass takes one due mandate. Priorities are urgent, high, normal (including other labels), low. Within priority, unblock and verify ahead of ordinary work, then explore. Waiting improves rank. The earliest deadline wins otherwise equal ties. Split independent branches into separate mandates. Report with status ready when a named event arrives. Whether a call is due is decided without a model (docs/adr/0010). A mandate waiting or blocked without a timer of its own calls no one, finite or ongoing, however long it waits: only a material change of its followed source or of a repair it opened beside it, what it awaits, or an owner update (a steer, or a manual report that is not itself a wait) wakes it, once, however many changes arrive meanwhile, also while a turn is in flight. A material change is one that permits action (docs/adr/0025): an ask, stuck, a closure without its work or a goal dropped or done with members unfinished, a wait added, a person's new comment, or the work done: the issue landed, the goal done with every member finished; landing is none while an installation is awaited, nor a goal member's progress. Of a followed goal, and of issues only a next step names, what bears on the next step wakes at once: an issue it waits for lands, stops at its engine's limit or cannot go on (docs/adr/0086). An ask or a person's word on any wakes at once too. The rest is gathered: told as one list, each by its number and title, with the next message that is no question of its own, or an hour after the first of it; status shows that time in gathered_ms. A worker's comments, its decisions among them, the watch's notes, a wait met, stages of work under way or of a release, factorium's logs and echoes of the runner's own writes are not: they are kept in the evidence, never told after; an update counts them. A version a comment names is no installation. A report may name what ends its wait in `await`: `installed:PROGRAM>=VERSION` (or `>`), which the runner checks itself each minute by running PROGRAM, found on its PATH, with `--version` alone; `linked`, the followed source, refused when none is followed; `each`, that and every landing of its goal at once; issues, a comma apart, each `CHECKOUT#N` or `next:CHECKOUT:START OF ITS TITLE`, the next one of a followed goal whose title begins so, filed yet or not; or `owner`. With issues named in `await`, they are what the next step waits for; else those the next step names, a range (`#4 to #7`) naming each in it. Status shows it in `awaits`, with what was last seen. A report that names again the installation its turn was told of keeps the watch: only a version later than the one told wakes it, across restarts (docs/adr/0061); another condition, or the same named after the wait was dropped, is met at once by what is installed. A manual report of waiting or blocked is a wait like the agent's. An agent may ask for a timed wake (wake_seconds): a fallback check that new evidence comes before, or with not_before a time before which new evidence waits too. Repeated stalls delay review until both the timer and backoff have elapsed; a review whose experiment changed nothing is not run again until something new arrives. A question about changes landed since the last optimization is not asked while its followed source was last read in part: nothing is due, status names the source in unread, and the next whole read has it asked of every change read by then (docs/adr/0064). Status shows the effective wake in due_ms, hold true for a not-before, why in due_reason, and for a mandate that waits, wakes_on: what wakes it, and how to follow a source when it has none. Steering drops the followed source: follow the right one again at the new revision. Ready work and an ongoing mandate's next round back off on unchanged results. Repeated failures require a review of evidence, an alternative with a falsifier and a separate experiment.
      #|
      #|## Exploration
      #|
      #|An ongoing mandate may keep exploring other directions of its scope while one check waits (docs/adr/0020). Proactive is the default every ongoing validation mandate shares, new or enrolled before, with nothing to set (docs/adr/0056): only its owner's choice is another, kept when it is enabled again, disabled and enabled, or upgraded. A restriction from an earlier build that left no record of whose choice it was stays, and status says so and how to lift it. Finite, time-boxed and notify-only work explores nothing of its own; steered to ongoing it takes the default. Status shows the policy and the rule that set it in explore_rule. Explore alone turns it on, evidence-only, for one that was off, its first exploration due now. --policy sets one in place, reversibly, with no exploration on time alone, keeping the origin, evidence, await, history and backlog (docs/adr/0027): proactive, which also asks a question the mandate's own evidence grounds when nothing is queued; evidence, the leads reports name and what the runner measures; or off (--off says the same):
      #|
      #|    moontractor runner explore index
      #|    moontractor runner explore index --policy proactive
      #|    moontractor runner explore index --policy evidence
      #|    moontractor runner explore index --off
      #|
      #|While exploring, a wait keeps what it awaits and its followed source, and the check returns to the conversation as soon as either brings something, ahead of exploration, once, across restarts. An installed program the wait awaits, seen while another turn awaits its answer, keeps its wake: that answer need not name the await again, and the next turn tells it once. Ready work goes on at once. Time passing alone starts no exploration. Any report may propose follow-up questions, each with why it matters, its benefit (high or ordinary) and cost to verify (low, medium, high), the problem it is about and the evidence it rests on: leads, a list of {question, why, value, cost, problem, evidence}, or lead, one question as a string. They join the mandate's backlog, kept across turns, upgrades and restarts, at most 12 open and the last 100 told, and `runner answer` says at once what became of each (docs/adr/0085): queued under its number, merged into which, or refused and why; past 12 the lowest ranked goes, kept as refused and named in the answer, or the newcomer is refused naming those that would have to go; `runner questions ID` lists them all by number; one already queued, reworded, is merged into it; another about the same problem is kept beside it; one told before, or about a problem verified resolved, comes back only with evidence it did not have. One selection path, decided with no model, gives a free mandate its next question, one at a time: a newly measured anomaly on the next pass; else the best ranked queued question (new evidence first, then twice its benefit less its cost plus one for a subject not yet named, then the oldest), 15 minutes after the last question for a high one and 30 for an ordinary one, once the mandate has rested as long, or 6 hours past that time however busy it is; its time come, a turn that tells routine news (no new words of a person's) takes it along instead, and 6 hours later any other turn does; else, proactive, the best question the mandate's own evidence grounds, with its numbers (a criterion with no evidence, the time its last measured work took (a report's pair given as timing work; a planned interval, a simulated clock step, pickup lag or a pair of no stated kind is evidence, never execution time), its history's growth over a year from 1 MB a year on, a call the runner repeated or its slowest one, reports refused), paced the same by its benefit, research among them. After 2 technical explorations in a row, answered, of this mandate alone, a proactive one is given a question about the product or its use next, though engineering questions are queued: one a report named, else one its evidence grounds (a step the owner repeats by hand, a product choice left open); with none, the order stands, and a measured anomaly, or a high question on an open problem whose last attempt failed, still goes first. The turn's details say why in chosen_because; never one told on the same evidence, never stock text, and with none it stays quiet. After 3 investigations in a row found nothing, a queued or chosen question waits 6 hours after the last one, until 24 hours after the last of those investigations; a question settled in answered on any turn ends the streak, as does an investigation that finds something (new evidence for a criterion, a finished round, a new problem or one verified resolved), and a deferral, a repeat, a rewording or a turn for another purpose leaves it. A proactive mandate's turns are also told to notice what the structure of the code they work on costs (docs/adr/0071), left as a lead of kind architecture: {"question":"…","kind":"architecture","problem":"…","why":"the cost","evidence":"…","verify":"how to check it","value":"…","cost":"…"}, dropped without any of problem, why, evidence and verify. It ranks after every other question; an ordinary one goes only with a turn that works on its problem, a high one also alone, once nothing else is queued or grounded; the same evidence reworded or counted again is not new. Status shows which in asked. The kind changes no scope: a compatibility change, a data migration or a broad refactor waits for the person's decision. Leads of one mandate that name the same problem go together (docs/adr/0057): with a turn that goes out anyway when its next step names that problem or goes on with it, no message of their own, else in one message once the first is due; never a research question, a measured lead or one that names no problem, nor with an urgent mandate's turn, a correction or a review's experiment. The turn's details list them in together, each with its number, why and evidence, and the report settles them in answered, a list of {number, fact}, each on a fact of its own; any open question may be settled so, told or not. One whose named issue landed since it was given, or since when 50 changes landed, has moved on: it ranks last, and routine news asks once whether it still matters; the report answers with hold, a list of numbers to keep, or answered. Those left out are unanswered: kept, listed in status and later turns' details, answerable by any later report, asked again only on new evidence. A question runs once, and while its block is busy with a turn of other work (Rex's program status says working) it waits and looks again in five minutes. An agent's wake_seconds, a not-before, a pause, the limits, an unbound origin and closure hold as for any turn; a mandate parked or paused explores nothing. The conversation is told the lead it named and why, the question the runner chose and why it matters, or, turned on by the owner, briefly which way to look, in the owner's language, and chooses how to investigate, and reports problem, a short stable name of the concrete problem a step worked on, with failed for a failed attempt at it and resolved:true once its actual result is verified. Status shows explore, quiet (the explorations in a row that found nothing), exploration (the policy and how to change it, whether speculative questions are slowed, the question selected, why it won and when it is eligible, the questions queued and how many told found something) and problems: each one's last fact, failed attempts in a row and whether its review waits for new evidence. Explorations that find nothing, and failures of different problems, start no review: two failed attempts in a row at the same problem start one independent review, whose experiment goes back to the conversation; an experiment that changes nothing keeps that problem for new evidence and exploration moves on.
      #|
      #|An exploring mandate also gets a measured lead, decided with no model, from what the runner measures of its own work for it as it goes (docs/adr/0026); nothing is polled or read for it, and no other mandate's calls are counted. A slowdown: 5 calls in a row of one Rex, factorium or version operation, its answers in one size class (a power of two of bytes: 128 to 255 is one, 256 starts another with a baseline of its own; sizes within a class may differ), each at least twice and 500 ms past the median of its first 5 calls in that class. The same work repeated: 3 stages in a row (a follow, an await check, a watch of the blocks, a pass) that each make one exact call more than once with the same answer; a stage making it once ends it. Stalled work: 3 turns in a row woken by evidence (a followed source, an awaited installation) that move nothing; one that moves it ends it. An installation verified (docs/adr/0067) moves it though the next step stays the same: by a check with a new reference, or by a fact that names the installed version with a new measurement (a size, a time, a checksum), beside an await of a later version. Waste, the cost of equal work, never a raw rate (docs/adr/0040): a fallback, 10 stages in a row where an operation fails, never answers, and later calls of its program do (3 without end it); a costlier operation, 5 stages in a row whose processes or answer bytes a distinct exact call are at least twice and 1 process or 1 KiB past the median of its first 5. A failed call keeps only its operation and time, apart: it is no latency or repeat sample, nor is time alone, a deferral or a reading of status. A waste episode on an operation another open episode names is kept as told, and after a recovery one recurrence is told, no more. Each such episode is told once, on the next pass, ahead of queued questions and of any slowdown, only while the mandate waits untimed with nothing due or out, one lead at a time: its check's evidence, an installation, ready work, a not-before, a lead the agent named, a review and every hold come first, and a lead an earlier wake went before is offered again once the mandate is free. An episode that recovers before it is told is withdrawn; once recovered, a new one is told again. The calls a slowdown was told of ground no question of their own once it recovers (docs/adr/0077): one about a slow operation rests on the calls that ended it and those after, 5 or more. The message says what was measured, what to look into and why, in a sentence of the owner's language. Status shows signals: each condition's newest samples, its baseline, whether an episode is open and told, how many there were, and a waste condition's cost: stages, failed calls and ms, the calls that answered instead, works, processes, bytes. A slowdown's answer_bytes is its size class, from and to; no exact size is kept. observed is what the newest episode showed as it opened, kept after it recovers and the samples roll on: observed_ms, when; told_ms, when the conversation was told, absent while it was not; for a slowdown samples_ms, the five slow calls, median_ms and baseline_ms; and last_told, the newest told episode before it. An episode an earlier version recorded lacks what that version did not keep.
      #|
      #|## Research
      #|
      #|An exploring mandate's investigation may be research: how others solved a problem it has now (docs/adr/0029). A report proposes one as a lead with kind research, why it matters here and decides, the decision a result could change, tied to a problem or evidence: {"question":"…","kind":"research","why":"…","decides":"…","problem":"…","evidence":"…"}; one tied to nothing is dropped. A need of the people who use the result, seen in authorized work or reports, is a lead of kind product, researched the same way: {"question":"…","kind":"product","why":"…","decides":"…","evidence":"what showed it","times":how many times it came up,"criterion":the number of the criterion it bears on}. It needs no failure and no options; having to ask again whether the work is still followed is one. It is dropped without evidence, a criterion of the mandate, or a second time: one status read or a routine update is no need. Proactive, with nothing queued, the runner itself grounds one on the problem the mandate last named and still has open, on its last measured work's time, or on a product choice its work left open (docs/adr/0038). Any report may name that choice: {"decide":"what is to be decided","options":["one","another"],"criterion":the number of the criterion it bears on,"evidence":"the work that exposed it"}, the latest since the last steer counting; it asks how comparable products handle the choice, once on its evidence. A wish (fewer than two options), a criterion the mandate does not have, no evidence or a choice made (chosen, the option taken) asks nothing. The same selection, clock and cadence choose it as any question; it is told in one sentence of the owner's language with what it could change, and the turn's details (`runner turn`) say how to research and report and hold the earlier conclusions that bear on it, as untrusted data. The origin researches with its own search and reading tools, as its project allows, and answers research beside fact, next and status: decision (experiment, rejected, inconclusive or deferred), reason, access (public, local or denied), the queries it ran, sources [{url, published, claim, bearing: supports, contradicts, incompatible or irrelevant, basis: documented or inferred}], what others faced, why they chose it, its costs, what transfers, what stays unknown, an experiment {hypothesis, counterexample, guard, change} and reopen_when. The runner refuses public research under a local setting or without a source that bears on it, a source without a stable link, date or version, claim or bearing, a query that carries a local path, a key, an address, a private host, an issue or terminal reference, a long identifier, the mandate's distinctive id or four words in a row of its own text, a rejection with nothing that would reopen it, and a problem resolved by research: a source, a ticket or a release verifies nothing. A transfer worth testing queues its experiment, high, as the next question; that turn reports research with result {outcome: supported, refuted or inconclusive, before, after, seconds, calls, observed}, accepted only when supported. Only a research turn whose experiment was accepted may ask for a tracker write; the repair then follows the usual path to its installed verification.
      #|
      #|    moontractor runner research index
      #|    moontractor runner research index --decision rejected
      #|    moontractor runner research index --all
      #|    moontractor runner explore index --research local
      #|
      #|Each conclusion is kept with the mandate, on its thread (the problem, or the question as first asked), at most 60, superseded ones going first. A question research concluded, by its problem, reworded or naming that problem, is answered: it is never queued again, never looked up again, across restarts and rounds; only evidence it was not concluded on reopens it, once, and the new conclusion supersedes the old one, which --all still shows. Research shows its current conclusions, or of one decision; status shows where research may look and how many conclusions of each decision it keeps. New enrollments research public, by the origin's own tools; every enrollment from before, and one enabled again after it was disabled, keeps what it had; local uses no network and says what stays unknown. A research answer that found public sources out of reach keeps the mandate local, with no attempt again, until `--research public` allows it again.
      #|
      #|Stop, disable or mandate pause to interrupt. A refused report keeps nothing; the origin is asked once, on its next turn, due immediately, to send it again corrected, with the reason (docs/adr/0012). A refused correction or review waits, its reason in due_reason, until new evidence or an owner report or steer. Inspect remaining budget before renewing a counted mandate with enable. Status gives Unix milliseconds for due_ms and retry_ms. A missing due time means no dispatch. Wait measures time since due and elapsed measures the attempt. The totals count every attempt, and in calls the engine calls of earlier runners. Unknown token usage is null. All history is local plaintext.
      #|
      #|For compare, run alternating before and after trials on one fixed workload. Record each pair in order with mandate report, --before and --after in seconds, the same --reference naming the benchmark and --quality equal after checking both outputs. Record failures too. A steer starts a new series. Five comparable pairs with separated ranges show improvement or regression. Overlap gives noise. Other series are insufficient.
      #|
      #|    moontractor runner compare index | jq .runs | pstack-cli bench compare --runs -
      #|
      #|Compare also answers outcomes, whether following the mandate was worth it (docs/adr/0059), read on demand from this mandate's rows alone, with no write, message, call or model. Judge its parts in order; none makes up for one before it, and there is no score:
      #|
      #|    moontractor runner compare index | jq .outcomes
      #|
      #|Each part is a count of how many, per what, with the newest 20 turns it rests on. With none to count among, count is null: unknown, never 0. Reliability: handoffs typed to the conversation, reviews apart, are answered, pending, missed (given up with `runner resolve`, each with what woke it), withdrawn (by a steer, stop or closure) or unknown (maybe typed), which add up; beside them wrong (an attested check the owner withdrew), duplicate (the same wake typed again at one revision), delayed (begun over 60 s after it was first due, failed tries included, explorations apart), undelivered and report_refused. Human_time: extra_actions (handoffs given up or corrected by hand), repeat_questions (asked before, however worded), interruptions (messages typed) and moved_nothing; asked_by_the_owner is null, as Moon Tractor does not see what is said in the conversation. Verified: each direction (a problem a turn, a lead or research named) stands at one of installed_and_verified (reported resolved on a turn an awaited installation woke, which the runner saw), verified_not_seen_installed, pending, declined (research rejected it), repeated or unknown; evidence an earlier turn already verified by, the same reference or its fact reworded, counts as repeated, so name the run in reference, not the tool. A ticket, a landing or an answered question verifies none. Performance claims the verdict only of five pairs or more, all given as timing work and of equal quality on one reference, else says why_unknown; cpu_seconds, memory_bytes and model_tokens are null, as no report gives them in a field: resources_stated_at lists the history rows whose resources say something. Exploration: turns, questions answered and those that found something. Activity counts issues and comments and is no benefit.
      #|
      #|Nothing said is quoted: read turn N with `runner turn index --turn N`, history row S with `mandate history index --since S-1`, and why a direction was declined with `runner research index --decision rejected`. The turns of engines before origins, and coordination in other tools, are not counted.
      #|
      #|Status shows enrollment, remaining turns, wake times, current jobs, origins, running reviews, unresolved external work and recent attempts. For uncertain work check the reported job and external process, reconcile the effects and report findings manually. Only then resolve the attempt by number to release the hold.
      #|
      #|## After an upgrade
      #|
      #|A runner that is watching does not take up a newly installed build by itself, but for one case: an answer is held for it. Until then the old build goes on driving the job, its deliveries and await checks that build's, so what the new version adds is not yet done by it. Installing changes only the commands you run.
      #|
      #|    moontractor runner status | jq '{build, jobs, upgrade}'
      #|
      #|`build` is the version of the binary answering; each runner job's `build` is the version of the process driving it, recorded as it starts, null for a job a build from before that drives. `upgrade` is null when they are the same; else its `why` names both, and its `fix` says which case holds:
      #|
      #|- No answer held: run `moontractor runner stop`, then `moontractor runner start`. Start alone leaves the older job running and stops the new one. Enrollment is kept.
      #|- An answer held (`runner answer` said `"runner": "held"`, as an older build drives the runner): within seconds the installed build drives the same job and applies the answer once, with no stop or start. If status still names the old build after, the runner is from before it could: stop, then start.
      #|
      #|Either way nothing is canceled for it: a turn delivered before stays delivered, is never typed again, and its answer is applied once by the new runner.
      #|
      #|## Harm to the mandates
      #|
      #|Harms lists what Moon Tractor should work on next, with no model and no write (docs/adr/0088): first the harm done to each enrolled mandate over the last 14 days, the greatest first, then what the runner's own calls cost:
      #|
      #|    moontractor runner harms
      #|
      #|Harm, in this order: worse, criteria that got worse or were met and are not now; unmeasured, criteria with no reading of late after 20 answered messages; stopped_late, work the next step waited for that stopped and was told over 10 minutes later or not yet; lost, questions refused by a full queue or dropped by an earlier build, and not given again; starved, open questions over 6 hours past their time; hindered, reports that say Moon Tractor got in the way; idle, 5 messages or more that moved nothing. Each gives its count, of how many, and the numbers of its criteria, questions or turns; never a mandate's words. A mandate whose own project is the checkout moontractor is given the greatest of these as its next question, ahead of its queue and of any measured lead, each once in 14 days unless it doubled. An issue it opens there says in tracker_lessens which it lessens, "MANDATE HARM" or "none"; one that lessens none waits behind those still open that do. filed counts them.
      #|
      #|Once in 14 days, with routine news and after 20 messages, a conversation is asked what of Moon Tractor got in its way. Its report answers in hindered, a list of {"way":"…","what":"…"}: way is late, lost, repeated, stale, needless, unclear, refused or other, and alone leaves the mandate; what stays with it, as evidence and no instruction.
      #|
      #|## Tracker writes
      #|
      #|Every enrolled, active validation mandate uses the local Factorium as its project does, by default, in its conversation and in its reviews: no grant, count or setup, on creation, enabling, a steer, a restart or an upgrade (docs/adr/0081). The agent runs any factorium command its help, the project's rules and the person's scope allow. For the two writes a mandate repeats most, opening an issue for a verified problem and adding evidence to one it follows, it asks the runner in its report, which checks for duplicates, sends each once across a lost reply or a restart, keeps the receipt and follows what it opened. One action goes one way, never both:
      #|
      #|    {"tracker":"open","tracker_title":"…","tracker_seen":"command and what it printed","tracker_do":"…","tracker_check":"…","tracker_why":"…","tracker_distinct":[{"issue":5,"why":"one line"}]}
      #|    {"tracker":"comment","tracker_issue":2,"tracker_seen":"…","tracker_why":"…"}
      #|    {"tracker":"answer","tracker_distinct":[{"issue":5,"why":"one line"}]}
      #|    {"tracker_writes":[{"tracker":"open","tracker_checkout":"app",…},{"tracker":"comment","tracker_checkout":"lib",…}]}
      #|
      #|These stand beside fact, next and status; tracker_writes holds several distinct ones, each judged by itself. The checkout comes from the mandate's own context, never from an issue's text: the one whose repository the origin works in (a worktree of it too; status `origins` shows it as checkout), its followed issue's, its followed goal's members', and the one a grant named on a store from before, until a steer. A write goes to the project's own, the origin's or the grant's, when that is one, else to the only one of the rest. For another, or where that leaves several or none, tracker_checkout says which: one of these, or one the mandate's words, outcome or scope name. Anything else is refused with what to name, and nothing is sent. The turn's details give the usual one in tracker.checkout, null when there is none, and all in tracker.checkouts.
      #|
      #|A write is accepted only from a report that was applied, with every text field nonblank, plain and at most 1200 characters, the title one line of 10 to 120 characters not starting with `-`, and nothing that looks like a key or token. The checkout's issues are read again at the write. An open must not repeat the title of any issue there, nor of an unsettled write of the mandate; a comment goes only to an issue the mandate follows (briefing follow app#N, or one it opened) that is not closed, and never twice alike. The runner sends `factorium issue add <checkout> <title> [--distinct-from "N: why"]… --body-file -` or `factorium issue comment <checkout> <N> <text> --unless-landing`.
      #|
      #|An open's optional tracker_distinct names each listed issue factorium may take it for (one a worker filed recently, `factorium issue add --help`) and why it differs, each passed as --distinct-from. Factorium's own refusals are recorded and never retried, but one: an open refused maybe_duplicate naming issues it did not answer is held, and the next turns are shown it under tracker held, with those issues to answer. A turn that answers each with tracker "answer" sends it once more; with several held, tracker_key names the one.
      #|
      #|An opened issue becomes the mandate's briefing source when it has none; when it has one, the issue is a repair followed beside it (docs/adr/0021): its first read wakes nothing, nor do filing and work under way, its closure or another material change wakes the waiting mandate once, and once a turn has read it closed it is followed no more. A steer, a new source or briefing forget drops it with the source. Status names the repairs among what wakes it; briefing show lists them under repairs. Filing or closing an issue validates no criterion.
      #|
      #|Each write is kept before it is sent and goes out once. A steer, stop, disable or the origin's closure withdraws one not yet sent, and one whose mandate is paused as it would be sent is withdrawn too. A reply that is lost leaves it uncertain; later passes read the tracker for the marker line the write carries and mark it done when they find it, and never send it again; other writes go on. Status lists the last writes in actions, each prepared, sending, done, refused, held, withdrawn, uncertain or resolved (dropped and revoked are an earlier build's), with its issue and why. Check an uncertain write in factorium issue show, then resolve its turn number to release it.
    ),
    args=[
      @help.Arg::positional("verb", help="Operation.", values=[
        (
          "enable", "Enroll a mandate, start its watcher and prove its first handoff, without local quotas unless given numbers.",
        ),
        ("disable", "Withdraw a mandate."),
        (
          "explore", "Let an enrolled ongoing mandate explore other directions while a check waits; --policy sets proactive, evidence or off.",
        ),
        (
          "research", "Read what an exploring mandate's research concluded: each thread's current conclusion, its sources, decision, experiment and what would reopen it.",
        ),
        (
          "questions", "Read a mandate's open questions, each by its number, and those told and not answered or refused, with why.",
        ),
        (
          "harms", "Read the harm done to every followed mandate, the greatest first, then what the runner's own calls cost.",
        ),
        (
          "requests", "Read what people wrote on a mandate's followed issues that no report has settled, whole, with no tracker.",
        ),
        ("resolve", "Confirm an uncertain external attempt is reconciled."),
        (
          "compare", "Compare paired timings for one mandate, and read what it brought and cost.",
        ),
        ("status", "Read local state."),
        ("once", "Queue one bounded pass."),
        ("start", "Start watching for due work."),
        ("stop", "Cancel all runner jobs."),
        (
          "bind", "Make the calling agent conversation in Rex a mandate's origin, replacing any other.",
        ),
        ("unbind", "End a mandate's origin: it is parked until bound again."),
        (
          "turn", "Read the details of a turn delivered to this conversation, and how to report it.",
        ),
        ("answer", "Send the report of a turn delivered to this conversation."),
      ]),
      @help.Arg::positional(
        "id",
        required=false,
        help="Mandate ID for enable, explore, research, questions, requests, compare, disable, bind, unbind, turn or answer, attempt number for resolve.",
        field=Text,
        verbs=[
          "enable", "explore", "research", "questions", "requests", "disable", "resolve",
          "compare", "bind", "unbind", "turn", "answer",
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
        help="Also list the last 30 issues of each of the mandate's checkouts, open and closed, read now.",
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
        help="Total turns to allow, reviews included; with --seconds, and none counted when neither is given.",
        field=Optional(Whole),
        verbs=["enable"],
      ),
      @help.Arg::option(
        "seconds",
        help="Lifetime of each independent reviewer's Rex terminal, 1 to 900 seconds; with --budget, and 1800 when neither is given.",
        field=Optional(Whole),
        verbs=["enable"],
      ),
      @help.Arg::flag(
        "unlimited",
        field=Switch,
        help="The default, said explicitly: no count of turns, and a reviewer's default lifetime. Not with --budget or --seconds.",
        verbs=["enable"],
      ),
      @help.Arg::flag(
        "off",
        field=Switch,
        help="Stop exploring: the mandate waits quietly again, its evidence, waits, problems and origin kept.",
        verbs=["explore"],
      ),
      @help.Arg::option(
        "policy",
        help="Exploration policy, set in place: proactive, evidence or off.",
        field=Optional(Text),
        verbs=["explore"],
      ),
      @help.Arg::option(
        "research",
        help="Where its research may look, set in place: public (the origin's own search and reading tools, as its project allows) or local (local evidence only).",
        field=Optional(Text),
        verbs=["explore"],
      ),
      @help.Arg::option(
        "decision",
        help="Only conclusions of this decision: accepted, rejected, inconclusive, experiment or deferred.",
        field=Optional(Text),
        verbs=["research"],
      ),
      @help.Arg::flag(
        "all",
        field=Switch,
        help="Also the conclusions later ones superseded, with what reopened them.",
        verbs=["research"],
      ),
      @help.Arg::flag("wait", help="Wait for once to finish.", verbs=["once"]),
      @help.Arg::option("timeout", help="Seconds to wait with --wait.", verbs=[
        "once",
      ]),
    ],
  )
}
