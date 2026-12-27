///|
/// The store's migration steps, in order: step `n` takes it from
/// `user_version` `n - 1` to `n`, each in a transaction of its own, run as
/// the store is opened (`tide-cli help database`). Only ever appended: a
/// released step is never edited, since stores past it never run it again.
/// The runtime keeps its own tables, `changes` and `store_config`, beside
/// these.
pub let migrations : Array[String] = [
  (
    #|CREATE TABLE history (
    #|  seq INTEGER PRIMARY KEY, id TEXT NOT NULL, key TEXT NOT NULL,
    #|  at INTEGER NOT NULL, request TEXT NOT NULL, brief TEXT,
    #|  UNIQUE(id, key)
    #|);
    #|CREATE INDEX latest ON history(id, seq) WHERE brief IS NOT NULL;
  ),
  (
    #|CREATE TABLE enrollment (
    #| id TEXT PRIMARY KEY, budget INTEGER NOT NULL, seconds INTEGER NOT NULL,
    #| revision INTEGER NOT NULL, due INTEGER, phase TEXT NOT NULL,
    #| stalls INTEGER DEFAULT 0, last_turn INTEGER DEFAULT 0,
    #| interventions INTEGER DEFAULT 1, changed INTEGER NOT NULL
    #|);
    #|CREATE TABLE attempts (
    #| turn INTEGER PRIMARY KEY, id TEXT NOT NULL, revision INTEGER NOT NULL,
    #| job TEXT NOT NULL, runner INTEGER NOT NULL, phase TEXT NOT NULL,
    #| due INTEGER NOT NULL, started INTEGER NOT NULL, ended INTEGER,
    #| outcome TEXT NOT NULL, retry INTEGER NOT NULL DEFAULT 0, pid INTEGER, usage TEXT, detail TEXT
    #|);
    #|CREATE INDEX running ON attempts(outcome, id);
    #|CREATE INDEX prior ON attempts(id,turn);
    #|CREATE TABLE capacity (slot INTEGER PRIMARY KEY, retry INTEGER, reason TEXT);
  ),
  (
    #|CREATE TABLE following(id TEXT PRIMARY KEY, source TEXT NOT NULL, digest INTEGER NOT NULL, alerts INTEGER NOT NULL, observed TEXT, evidence TEXT, wake INTEGER, retry INTEGER DEFAULT 0);
    #|CREATE TABLE acknowledged(id TEXT, topic TEXT, stamp TEXT, PRIMARY KEY(id,topic));
    #|CREATE TABLE tracker(slot INTEGER PRIMARY KEY, cursor TEXT, checked INTEGER);
    #|CREATE TABLE submissions(key TEXT PRIMARY KEY, payload TEXT, marks TEXT, status TEXT);
  ),
  // Reads that run on every status, pickup and schedule reach the few
  // unfinished attempts by seek and tally the finished ones without their
  // rows, however long the retained history (docs/adr/0005).
  (
    #|CREATE INDEX unfinished ON attempts(ended, id) WHERE ended IS NULL;
    #|CREATE INDEX tallied ON attempts(id, outcome, phase, pid, started, due, ended, retry);
  ),
  // The card keys Factorium's notice stream has carried, in the order it
  // carried them, up to the cursor kept in tracker slot 2: a digest finds a
  // card on any page by a seek, reading only what came after (docs/adr/0004).
  "CREATE TABLE notices(key TEXT PRIMARY KEY);",
  // The owner's grants of tracker writes, one checkout a mandate, and each
  // write kept before it is sent, its outcome after (docs/adr/0007).
  (
    #|CREATE TABLE grants(id TEXT PRIMARY KEY, checkout TEXT NOT NULL, revision INTEGER NOT NULL, writes INTEGER NOT NULL, granted INTEGER NOT NULL, revoked INTEGER, why TEXT, serial INTEGER NOT NULL);
    #|CREATE TABLE actions(key TEXT PRIMARY KEY, id TEXT NOT NULL, turn INTEGER NOT NULL, checkout TEXT NOT NULL, kind TEXT NOT NULL, issue INTEGER, title TEXT, text TEXT, body TEXT, marker TEXT NOT NULL, status TEXT NOT NULL, job TEXT, runner INTEGER, prepared INTEGER NOT NULL, ended INTEGER, detail TEXT, grant_serial INTEGER);
    #|CREATE INDEX unsettled ON actions(status) WHERE ended IS NULL;
  ),
  // An unlimited mandate, the owner's explicit choice, holds no count of
  // calls and no timer on one (both NULL together), and an unlimited grant
  // no count of writes; a store's finite rows keep their values. A capacity
  // deferral is kept by the stop percent of its policy (docs/adr/0008).
  (
    #|CREATE TABLE enrollment2 (
    #| id TEXT PRIMARY KEY, budget INTEGER, seconds INTEGER,
    #| revision INTEGER NOT NULL, due INTEGER, phase TEXT NOT NULL,
    #| stalls INTEGER DEFAULT 0, last_turn INTEGER DEFAULT 0,
    #| interventions INTEGER DEFAULT 1, changed INTEGER NOT NULL,
    #| CHECK ((budget IS NULL) = (seconds IS NULL))
    #|);
    #|INSERT INTO enrollment2 SELECT id,budget,seconds,revision,due,phase,stalls,last_turn,interventions,changed FROM enrollment;
    #|DROP TABLE enrollment;
    #|ALTER TABLE enrollment2 RENAME TO enrollment;
    #|CREATE TABLE grants2(id TEXT PRIMARY KEY, checkout TEXT NOT NULL, revision INTEGER NOT NULL, writes INTEGER, granted INTEGER NOT NULL, revoked INTEGER, why TEXT, serial INTEGER NOT NULL);
    #|INSERT INTO grants2 SELECT id,checkout,revision,writes,granted,revoked,why,serial FROM grants;
    #|DROP TABLE grants;
    #|ALTER TABLE grants2 RENAME TO grants;
    #|UPDATE capacity SET slot=80 WHERE slot=1;
  ),
  // Whether a mandate's due time is a not-before that new evidence waits
  // for (hold 1) or a fallback check it pre-empts (hold 0), and why the
  // next call is due or waiting. An upgraded store's timed waits keep their
  // old hold (docs/adr/0010).
  (
    #|ALTER TABLE enrollment ADD COLUMN hold INTEGER NOT NULL DEFAULT 0;
    #|ALTER TABLE enrollment ADD COLUMN why TEXT;
    #|UPDATE enrollment SET hold=1 WHERE due IS NOT NULL AND phase='unblock';
  ),
  // Each mandate's main sessions, at most one live (`live`): the engine's
  // own conversation, by its id, on the engine and account that keep it, in
  // the directory it began in; each attempt's session (none for an
  // independent review), why it was due and its prompt's size; what the
  // main session is told once on its next turn (docs/adr/0011).
  (
    #|CREATE TABLE sessions(serial INTEGER PRIMARY KEY, id TEXT NOT NULL, engine TEXT NOT NULL, account TEXT NOT NULL, session TEXT, dir TEXT NOT NULL, first_turn INTEGER NOT NULL, ended INTEGER, why TEXT, turns INTEGER NOT NULL DEFAULT 0, context INTEGER, window INTEGER);
    #|CREATE UNIQUE INDEX live ON sessions(id) WHERE ended IS NULL;
    #|ALTER TABLE attempts ADD COLUMN session INTEGER;
    #|ALTER TABLE attempts ADD COLUMN wake TEXT;
    #|ALTER TABLE attempts ADD COLUMN prompt_bytes INTEGER;
    #|ALTER TABLE enrollment ADD COLUMN pending TEXT;
  ),
  // Each mandate's origin: the agent conversation in a Rex terminal block
  // that created it or was bound to it, by the server's host, the block's
  // session and id, the engine and its conversation id; at most one bound
  // (`bound`). Each attempt delivered to one, by its serial, with the token
  // its answer must carry, the report it answered and the tracker grant it
  // was shown (docs/adr/0013). Stores from before hold none: no origin is
  // guessed.
  (
    #|CREATE TABLE origins(serial INTEGER PRIMARY KEY, id TEXT NOT NULL, server TEXT NOT NULL, host TEXT NOT NULL, rex_session TEXT NOT NULL, block TEXT NOT NULL, engine TEXT NOT NULL, conversation TEXT NOT NULL, home TEXT, dir TEXT, bound INTEGER NOT NULL, ended INTEGER, why TEXT, turns INTEGER NOT NULL DEFAULT 0, state TEXT);
    #|CREATE UNIQUE INDEX bound ON origins(id) WHERE ended IS NULL;
    #|ALTER TABLE attempts ADD COLUMN origin INTEGER;
    #|ALTER TABLE attempts ADD COLUMN token TEXT;
    #|ALTER TABLE attempts ADD COLUMN answer TEXT;
    #|ALTER TABLE attempts ADD COLUMN shown INTEGER;
  ),
  // Whether each origin's block was last seen to show its conversation
  // (`shown`, its engine naming it), else why not and how to go on; NULL
  // while never checked, as for an origin bound before this step.
  "ALTER TABLE origins ADD COLUMN shown TEXT;",
  // What can end a wait, apart from churn (docs/adr/0014): each linked
  // topic's material fingerprint (NULL on a store from before: its whole
  // read stands in once); a mandate's explicit await and what its last
  // local check saw; and each delivered turn's details, which the origin
  // reads on demand (`runner turn`) instead of finding them in its
  // message.
  (
    #|ALTER TABLE following ADD COLUMN material TEXT;
    #|ALTER TABLE enrollment ADD COLUMN awaits TEXT;
    #|ALTER TABLE enrollment ADD COLUMN awaited TEXT;
    #|ALTER TABLE attempts ADD COLUMN context TEXT;
  ),
  // Moon Tractor starts no engine of its own (docs/adr/0015). Each review
  // turn's reviewer terminal in Rex: its label, the file its answer is
  // written to, its block once Rex names it, and the end of its lifetime.
  // Whether an origin has been told the rules that replace the read-only
  // step (1), or may still hold that one from an earlier turn (0). The
  // engine sessions the runner kept are retired, their history and usage
  // kept; no capacity is read any more.
  (
    #|ALTER TABLE attempts ADD COLUMN review_label TEXT;
    #|ALTER TABLE attempts ADD COLUMN review_file TEXT;
    #|ALTER TABLE attempts ADD COLUMN review_block TEXT;
    #|ALTER TABLE attempts ADD COLUMN review_until INTEGER;
    #|CREATE INDEX reviewing ON attempts(review_block) WHERE outcome='reviewing';
    #|ALTER TABLE origins ADD COLUMN rules INTEGER NOT NULL DEFAULT 0;
    #|UPDATE origins SET rules=1 WHERE turns=0;
    #|UPDATE sessions SET ended=CAST(strftime('%s','now') AS INTEGER)*1000, why='retired: Moon Tractor starts no engine session (docs/adr/0015)' WHERE ended IS NULL;
    #|DROP TABLE capacity;
  ),
  // The build of the process driving each runner job, as that process
  // recorded itself when it began (docs/adr/0019); a job driven by a build
  // from before has none, and status says so.
  "CREATE TABLE runner_builds(job INTEGER PRIMARY KEY, build TEXT NOT NULL);",
  // Whether an ongoing mandate explores other directions of its scope while
  // a check waits (`runner explore`, docs/adr/0020), 0 for every enrollment
  // from before; how many explorations in a row found nothing, which sets
  // the next one's delay; and each concrete problem its turns named, with
  // its last evidence, its failed attempts in a row, and whether its
  // independent review waits for new evidence before another.
  (
    #|ALTER TABLE enrollment ADD COLUMN explore INTEGER NOT NULL DEFAULT 0;
    #|ALTER TABLE enrollment ADD COLUMN quiet INTEGER NOT NULL DEFAULT 0;
    #|CREATE TABLE problems(id TEXT NOT NULL, problem TEXT NOT NULL, status TEXT NOT NULL, fact TEXT NOT NULL, failed TEXT, failures INTEGER NOT NULL DEFAULT 0, reviewed INTEGER NOT NULL DEFAULT 0, turn INTEGER NOT NULL, PRIMARY KEY(id, problem));
  ),
  // Whether an issue a mandate's own write opened while it followed
  // another source is followed beside it (1) until it is read closed, the
  // source is dropped or replaced (docs/adr/0021). 0 for every write from
  // before: no repair is guessed.
  "ALTER TABLE actions ADD COLUMN followed INTEGER NOT NULL DEFAULT 0;",
  // The wake builds before the lead wrote for an exploration on time alone
  // (docs/adr/0023), due or not, is retired as this build would have
  // written it: a waiting mandate waits, its await armed; a ready one keeps
  // its time as a backoff. Enrollment, history, turns out, the owner's
  // explorations, leads, timers and wakes are kept.
  (
    #|UPDATE enrollment SET hold=0,
    #| due=CASE WHEN (SELECT json_extract(brief,'$.status') FROM history h WHERE h.id=enrollment.id AND brief IS NOT NULL ORDER BY seq DESC LIMIT 1)='ready' THEN due END,
    #| why=CASE WHEN (SELECT json_extract(brief,'$.status') FROM history h WHERE h.id=enrollment.id AND brief IS NOT NULL ORDER BY seq DESC LIMIT 1)='ready' THEN 'backoff after an unchanged result'
    #|  WHEN awaits IS NOT NULL THEN 'the agent awaits '||awaits
    #|  ELSE 'the agent waits for outside evidence' END
    #|WHERE why LIKE 'an exploration of another direction in the mandate''s scope: no ready work, %';
  ),
  // What each linked topic showed that permits action, as last read: an
  // ask, a stuck or a closure without the work, the waits not met, how
  // many comments people made and whether it is done (docs/adr/0025).
  // NULL on a store from before: a material change is then measured from
  // nothing, once.
  "ALTER TABLE following ADD COLUMN action TEXT;",
  // What the runner measured at its own boundaries for each exploring
  // mandate (docs/adr/0026): a row a condition, its newest samples, the
  // baseline they are compared with, the episode open now and whether its
  // lead was told, and how many episodes it had. Bounded by the conditions,
  // never by time.
  (
    #|CREATE TABLE signals(id TEXT NOT NULL, kind TEXT NOT NULL, key TEXT NOT NULL, samples TEXT NOT NULL, base INTEGER, opened INTEGER, offered INTEGER, episodes INTEGER NOT NULL DEFAULT 0, observed TEXT, PRIMARY KEY(id, kind, key));
    #|CREATE INDEX untold ON signals(opened) WHERE opened IS NOT NULL AND offered IS NULL;
  ),
  // Each exploring mandate's backlog of investigations (docs/adr/0027):
  // the questions its reports name, open until one is told, and those
  // told, kept as history so that a repeat or a rewording is known and
  // revisited only on new evidence; bounded per mandate, never by time.
  // `explore` reads 2 for proactive selection; every enrollment from before
  // keeps its value. What the last selection chose and why, and whether one
  // ran since the last turn, are kept with the enrollment.
  (
    #|CREATE TABLE backlog(serial INTEGER PRIMARY KEY, id TEXT NOT NULL, source TEXT NOT NULL, question TEXT NOT NULL, why TEXT NOT NULL, problem TEXT, evidence TEXT NOT NULL, terms TEXT NOT NULL, value INTEGER NOT NULL, cost INTEGER NOT NULL, state TEXT NOT NULL, seen INTEGER NOT NULL, renewed INTEGER NOT NULL DEFAULT 0, told INTEGER, turn INTEGER, found INTEGER NOT NULL DEFAULT 0);
    #|CREATE INDEX backlog_of ON backlog(id, state);
    #|ALTER TABLE enrollment ADD COLUMN chosen TEXT;
    #|ALTER TABLE enrollment ADD COLUMN looked INTEGER;
  ),
  // What an exploring mandate learned by research (docs/adr/0029): each
  // conclusion, kept with the thread (the problem or question) it answers,
  // its sources, decision and reason, experiment and result, and what would
  // reopen it; a later one on the same thread supersedes it, kept. Bounded
  // per mandate, never by time. `research` reads 1 where research may use
  // public sources, 2 where they were found out of reach; every enrollment
  // from before keeps 0, local. A backlog question that asks for research
  // keeps what it could change.
  (
    #|CREATE TABLE research(serial INTEGER PRIMARY KEY, id TEXT NOT NULL, thread TEXT NOT NULL, question TEXT NOT NULL, terms TEXT NOT NULL, decision TEXT NOT NULL, reason TEXT NOT NULL, evidence TEXT NOT NULL, record TEXT NOT NULL, turn INTEGER NOT NULL, at INTEGER NOT NULL, superseded INTEGER);
    #|CREATE INDEX research_of ON research(id, thread);
    #|ALTER TABLE enrollment ADD COLUMN research INTEGER NOT NULL DEFAULT 0;
    #|ALTER TABLE backlog ADD COLUMN research TEXT;
  ),
  // The evidence a queued backlog question took in before newer evidence
  // replaced it, newline-separated, the newest few (docs/adr/0030): kept
  // when it is told, so none of it is new again. A row from before has none.
  "ALTER TABLE backlog ADD COLUMN earlier TEXT NOT NULL DEFAULT '';",
  // A question the runner chose is paced by its benefit like an agent's
  // lead, 15 minutes after the last turn if high, 30 if ordinary, no longer
  // 2 hours (docs/adr/0032). One chosen before, still pending as chosen,
  // not slowed, deferred, held or in flight, is due that much after the
  // same last turn: at once if that is past. The rest keep their due.
  (
    #|UPDATE enrollment SET
    #| due=due-7200000+CASE WHEN json_extract(chosen,'$.reason') LIKE '%high benefit,%' THEN 900000 ELSE 1800000 END,
    #| chosen=json_set(chosen,'$.eligible_ms',CAST(due-7200000+CASE WHEN json_extract(chosen,'$.reason') LIKE '%high benefit,%' THEN 900000 ELSE 1800000 END AS TEXT))
    #|WHERE why LIKE 'an exploration of another direction in the mandate''s scope, a question the runner chose: %'
    #| AND pending IS NULL AND hold=0 AND phase='explore'
    #| AND json_extract(chosen,'$.source')='runner'
    #| AND due=CAST(json_extract(chosen,'$.eligible_ms') AS INTEGER)
    #| AND due=(SELECT ended+7200000 FROM attempts a WHERE a.turn=enrollment.last_turn AND a.id=enrollment.id);
  ),
  // Typed wake identity stored beside rendered prose in `enrollment.why` so
  // selection, recovery and backlog joins stop parsing English text; NULL on
  // legacy rows, which fall back to prose.
  (
    #|ALTER TABLE enrollment ADD COLUMN wake_kind TEXT;
    #|ALTER TABLE enrollment ADD COLUMN wake_ref TEXT;
  ),
  // What a tracker open answers factorium's duplicate check with: each
  // issue it is not the same as, and why (`distinct_from`, a JSON array of
  // {issue, why}); and, while a write is held for an answer (status
  // `held`), the issues factorium listed that it does not answer yet
  // (`to_answer`, a JSON array of numbers) (docs/adr/0007). Rows from
  // before hold neither.
  (
    #|ALTER TABLE actions ADD COLUMN distinct_from TEXT;
    #|ALTER TABLE actions ADD COLUMN to_answer TEXT;
  ),
  // Each Rex server whose one-call watch (`rex do`) failed while the same
  // pass's whoami named the bound host: how many probes in a row failed,
  // and how many passes still skip it before the next (docs/adr/0037).
  // Gone as a probe is answered. Nothing else of a server is kept here.
  "CREATE TABLE fast_checks(server TEXT NOT NULL, host TEXT NOT NULL, failures INTEGER NOT NULL, skip INTEGER NOT NULL, PRIMARY KEY(server, host));",
  // What the current run of a waste condition cost, a JSON object of
  // counts (docs/adr/0040): its stages, failed calls and time, the calls
  // that answered in their place, works, processes and bytes. NULL for
  // other conditions and for rows from before.
  "ALTER TABLE signals ADD COLUMN tally TEXT;",
  // The local `rex` a fast-check record's last failed probe ran, as
  // `rex_on_path` names it: replaced since, a backed-off server is probed
  // once (docs/adr/0042). NULL when unknown and on rows from before, which
  // keep their schedule.
  "ALTER TABLE fast_checks ADD COLUMN rex TEXT;",
  // Each linked issue a mandate's followed source showed landing, after a
  // read that showed it not done: its commit and when it was seen, clock
  // ms (docs/adr/0044). A first read is a baseline and keeps none, so an
  // upgrade reopens nothing. The newest 20 a mandate, never by time.
  "CREATE TABLE landings(id TEXT NOT NULL, topic TEXT NOT NULL, sha TEXT NOT NULL, at INTEGER NOT NULL, PRIMARY KEY(id, topic, sha));",
  // The runner's turn that wrote a history row, NULL for the owner's and
  // every other write (docs/adr/0046): a key says nothing of who wrote it,
  // as `--key` may name any. A row from before is the turn its key
  // `runner-N` or `runner-N-finish` names when that turn of the mandate was
  // not rejected; a manual write under such a key, which made the turn's
  // own write fail as rejected, stays the owner's.
  (
    #|ALTER TABLE history ADD COLUMN turn INTEGER;
    #|UPDATE history SET turn=CAST(substr(key,8) AS INTEGER)
    #| WHERE key GLOB 'runner-[1-9]*'
    #| AND (substr(key,8) NOT GLOB '*[^0-9]*' OR (key GLOB '*-finish' AND substr(key,8,length(key)-14) NOT GLOB '*[^0-9]*'))
    #| AND EXISTS(SELECT 1 FROM attempts a WHERE a.turn=CAST(substr(history.key,8) AS INTEGER) AND a.id=history.id AND a.outcome<>'rejected');
  ),
  // A row is a turn's only when that turn's own application wrote it
  // (docs/adr/0047): the turn ended, not rejected, the row written between
  // its start and end, a report with its answer's fact and check or a
  // finish its answer asked for. Any other, the owner's under a turn's key
  // before it was delivered, while it ran or after it ended, which the
  // step before named by key, is the owner's again. A correction question
  // chosen and not yet delivered, which such rows may have grounded, is
  // withdrawn as `reset_to_wait` does: the next pass chooses it again only
  // if it still holds. Nothing else changes.
  (
    #|UPDATE history SET turn=NULL WHERE turn IS NOT NULL AND NOT EXISTS(
    #| SELECT 1 FROM attempts a WHERE a.turn=history.turn AND a.id=history.id
    #| AND a.outcome<>'rejected' AND a.ended IS NOT NULL
    #| AND history.at BETWEEN a.started/1000 AND a.ended/1000
    #| AND CASE json_extract(history.request,'$.verb')
    #|  WHEN 'report' THEN json_extract(history.request,'$.fact') IS json_extract(a.detail,'$.fact')
    #|   AND json_extract(history.request,'$.check') IS json_extract(a.detail,'$.check')
    #|  WHEN 'finish' THEN json_extract(a.detail,'$.finish') IS 1
    #|  ELSE 0 END);
    #|UPDATE enrollment SET due=NULL,hold=0,chosen=NULL,looked=NULL,wake_kind=NULL,wake_ref=NULL,
    #| why=CASE WHEN awaits IS NOT NULL THEN 'the agent awaits '||awaits ELSE 'the agent waits for outside evidence' END
    #| WHERE wake_kind='chosen' AND json_extract(chosen,'$.key')='runner:friction:corrected'
    #| AND NOT EXISTS(SELECT 1 FROM attempts a WHERE a.id=enrollment.id AND a.ended IS NULL);
  ),
  // Whether a report kept since a landing named it (docs/adr/0048): the
  // s of the first that did, 0 while none has. NULL on a row from before,
  // judged once, from every report kept since it landed, at its next
  // reconsideration.
  "ALTER TABLE landings ADD COLUMN covered INTEGER;",
  // A row is a turn's only when it is the write that turn's application
  // made (docs/adr/0049): applied, not stale (`brief`), at the revision the
  // turn was planned on (`attempts.revision`), one more for its finish.
  // Every non-stale write moves the revision on, so at most one report and
  // one finish of a turn are; the owner's of the same second, fact, check
  // and reference, which the step before kept, is the owner's again. A
  // correction question chosen and not delivered is withdrawn as there.
  (
    #|UPDATE history SET turn=NULL WHERE turn IS NOT NULL AND (brief IS NULL OR NOT EXISTS(
    #| SELECT 1 FROM attempts a WHERE a.turn=history.turn AND a.id=history.id
    #| AND json_extract(history.request,'$.revision') IS a.revision
    #|  + (json_extract(history.request,'$.verb') IS 'finish')));
    #|UPDATE enrollment SET due=NULL,hold=0,chosen=NULL,looked=NULL,wake_kind=NULL,wake_ref=NULL,
    #| why=CASE WHEN awaits IS NOT NULL THEN 'the agent awaits '||awaits ELSE 'the agent waits for outside evidence' END
    #| WHERE wake_kind='chosen' AND json_extract(chosen,'$.key')='runner:friction:corrected'
    #| AND NOT EXISTS(SELECT 1 FROM attempts a WHERE a.id=enrollment.id AND a.ended IS NULL);
  ),
  // Coverage a build from before kept for a landing whose first seven
  // digits begin another whole commit of the mandate (docs/adr/0051): its
  // digits may have covered both. Judged again, once, from every report
  // since it landed, at its next reconsideration, as a landing from
  // before is (docs/adr/0048). No other coverage changes.
  (
    #|UPDATE landings SET covered=NULL WHERE covered>0 AND EXISTS(
    #| SELECT 1 FROM landings o WHERE o.id=landings.id
    #| AND lower(o.sha)<>lower(landings.sha)
    #| AND lower(substr(o.sha,1,7))=lower(substr(landings.sha,1,7)));
  ),
  // Coverage a build from before kept for a landing whose number another
  // checkout's landing seen by then has too (docs/adr/0053): the number
  // alone may have covered both. Seen in the very second of the coverage,
  // the other was there only if it was covered by then. Judged again, once,
  // from every report since it landed, as a landing from before is
  // (docs/adr/0048). No other coverage changes.
  (
    #|UPDATE landings SET covered=NULL WHERE rowid IN (
    #| SELECT l.rowid FROM landings l JOIN landings o ON o.id=l.id
    #| WHERE l.covered>0 AND instr(l.topic,'#')>0 AND o.topic<>l.topic
    #| AND substr(o.topic,instr(o.topic,'#'))=substr(l.topic,instr(l.topic,'#'))
    #| AND (o.at/1000<l.covered OR o.covered BETWEEN 1 AND l.covered));
  ),
  // Coverage the step of docs/adr/0051 took back and 0.1.47 or 0.1.48 then
  // judged open by whole seconds, where the turn whose report was kept in
  // the second another commit sharing its seven digits landed ended before
  // that landing (docs/adr/0054). Judged again, once, as there. Not with 20
  // landings kept, `LANDINGS_KEPT`: one pushed out may have shared them. A
  // reconsideration chosen and not delivered, which may list what is judged
  // again, is withdrawn: the next pass chooses it again if it still holds.
  (
    #|UPDATE landings SET covered=NULL WHERE covered=0
    #| AND (SELECT COUNT(*) FROM landings k WHERE k.id=landings.id)<20
    #| AND EXISTS(
    #|  SELECT 1 FROM landings o
    #|  JOIN history h ON h.id=o.id AND h.at=o.at/1000 AND h.brief IS NOT NULL
    #|  JOIN attempts a ON a.turn=h.turn AND a.id=h.id
    #|  WHERE o.id=landings.id AND lower(o.sha)<>lower(landings.sha)
    #|  AND lower(substr(o.sha,1,7))=lower(substr(landings.sha,1,7))
    #|  AND a.ended>=landings.at AND a.ended<o.at
    #|  AND json_extract(h.request,'$.verb')='report');
    #|UPDATE enrollment SET due=NULL,hold=0,chosen=NULL,looked=NULL,wake_kind=NULL,wake_ref=NULL,
    #| why=CASE WHEN awaits IS NOT NULL THEN 'the agent awaits '||awaits ELSE 'the agent waits for outside evidence' END
    #| WHERE wake_kind='chosen' AND json_extract(chosen,'$.key')='runner:reconsider'
    #| AND EXISTS(SELECT 1 FROM landings l WHERE l.id=enrollment.id AND l.covered IS NULL)
    #| AND NOT EXISTS(SELECT 1 FROM attempts a WHERE a.id=enrollment.id AND a.ended IS NULL);
  ),
  // Whose choice an exploration policy is (`rule`, docs/adr/0056): 0 the
  // shared default, inherited; 1 the owner's; 2 a restriction from before
  // whose choice is not on record, kept. Read once from the log of changes,
  // since the mandate was last disabled: a policy named there is the
  // owner's; a bare `runner explore`, or a log pruned past the mandate's
  // creation, leaves a restriction unexplained. An inherited one of an
  // ongoing validation mandate not ended takes the shared default. What a
  // disabled mandate's owner had chosen is kept for its next enable
  // (`left_choices`: `explore` NULL when inherited). `product` marks a
  // backlog question about the product or its use.
  (
    #|ALTER TABLE enrollment ADD COLUMN rule INTEGER NOT NULL DEFAULT 0;
    #|ALTER TABLE backlog ADD COLUMN product INTEGER NOT NULL DEFAULT 0;
    #|CREATE TABLE left_choices(id TEXT PRIMARY KEY, explore INTEGER, rule INTEGER NOT NULL, research INTEGER);
    #|CREATE TEMP TABLE said AS SELECT cursor,id,
    #| CASE WHEN json_extract("to",'$.off')=1 THEN 0 ELSE CASE json_extract("to",'$.policy') WHEN 'off' THEN 0 WHEN 'evidence' THEN 1 WHEN 'proactive' THEN 2 END END AS level,
    #| CASE json_extract("to",'$.research') WHEN 'local' THEN 0 WHEN 'public' THEN 1 END AS research
    #| FROM changes WHERE kind='runner' AND json_extract("to",'$.verb')='explore';
    #|INSERT INTO left_choices SELECT id,
    #| (SELECT level FROM said l WHERE l.id=s.id AND level IS NOT NULL ORDER BY cursor DESC LIMIT 1),
    #| MAX(level IS NOT NULL),
    #| (SELECT research FROM said r WHERE r.id=s.id AND research IS NOT NULL ORDER BY cursor DESC LIMIT 1)
    #| FROM said s WHERE id NOT IN (SELECT id FROM enrollment) GROUP BY id;
    #|DELETE FROM said WHERE cursor<(SELECT MAX(cursor) FROM changes c WHERE c.kind='runner' AND c.id=said.id AND json_extract(c."to",'$.verb')='disable');
    #|UPDATE enrollment SET rule=CASE
    #| WHEN explore=(SELECT level FROM said WHERE said.id=enrollment.id AND level IS NOT NULL ORDER BY cursor DESC LIMIT 1) THEN 1
    #| WHEN explore=2 THEN 0
    #| WHEN EXISTS(SELECT 1 FROM said WHERE said.id=enrollment.id AND level IS NULL AND research IS NULL) THEN 2
    #| WHEN EXISTS(SELECT 1 FROM changes c WHERE c.kind='mandate' AND c.id=enrollment.id AND c."from" IS NULL) THEN 0
    #| ELSE 2 END;
    #|DROP TABLE said;
    #|UPDATE enrollment SET explore=2,looked=NULL WHERE rule=0 AND explore<2 AND EXISTS(
    #| SELECT 1 FROM history h WHERE h.seq=(SELECT MAX(seq) FROM history WHERE id=enrollment.id AND brief IS NOT NULL)
    #| AND json_extract(h.brief,'$.mode')='ongoing' AND json_extract(h.brief,'$.order')='validate'
    #| AND json_extract(h.brief,'$.status') NOT IN ('completed','stopped'));
  ),
  // What people wrote on a mandate's followed issues that no report has
  // settled (docs/adr/0060): the issue (`topic`), the comment's `place` as
  // linked evidence counts it, whole (`said`), when it was seen, clock ms,
  // the last `turn` that showed it and how many messages `named` it. A
  // serial is never used again: a turn's report settles none after its last.
  // An upgrade opens none: what was written before it is a baseline.
  "CREATE TABLE requests(serial INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL, topic TEXT NOT NULL, place INTEGER NOT NULL, author TEXT NOT NULL, said TEXT NOT NULL, seen INTEGER NOT NULL, turn INTEGER, named INTEGER NOT NULL DEFAULT 0, UNIQUE(id, topic, place));",
  // Coverage 0.1.49 took back, judging by whole seconds, from a landing
  // whose number another checkout landed after the report that covered it,
  // in the same second (docs/adr/0062): docs/adr/0054's step finds only
  // commits sharing seven digits. Judged again, once, on the same proof, and with
  // the same withdrawal, as there.
  (
    #|UPDATE landings SET covered=NULL WHERE covered=0 AND instr(topic,'#')>0
    #| AND (SELECT COUNT(*) FROM landings k WHERE k.id=landings.id)<20
    #| AND EXISTS(
    #|  SELECT 1 FROM landings o
    #|  JOIN history h ON h.id=o.id AND h.at=o.at/1000 AND h.brief IS NOT NULL
    #|  JOIN attempts a ON a.turn=h.turn AND a.id=h.id
    #|  WHERE o.id=landings.id AND o.topic<>landings.topic
    #|  AND substr(o.topic,instr(o.topic,'#'))=substr(landings.topic,instr(landings.topic,'#'))
    #|  AND a.ended>=landings.at AND a.ended<o.at
    #|  AND json_extract(h.request,'$.verb')='report');
    #|UPDATE enrollment SET due=NULL,hold=0,chosen=NULL,looked=NULL,wake_kind=NULL,wake_ref=NULL,
    #| why=CASE WHEN awaits IS NOT NULL THEN 'the agent awaits '||awaits ELSE 'the agent waits for outside evidence' END
    #| WHERE wake_kind='chosen' AND json_extract(chosen,'$.key')='runner:reconsider'
    #| AND EXISTS(SELECT 1 FROM landings l WHERE l.id=enrollment.id AND l.covered IS NULL)
    #| AND NOT EXISTS(SELECT 1 FROM attempts a WHERE a.id=enrollment.id AND a.ended IS NULL);
  ),
  // What the conversation was last told it had of the installation it
  // awaits, once a report applied after that told version names the same
  // await again (docs/adr/0061): only a later version wakes it.
  "ALTER TABLE enrollment ADD COLUMN acknowledged TEXT;",
  // Builds before 0.1.55 kept a request open from before as the latest
  // turn's whose evidence gave it whole, so that turn's report would settle
  // it unseen (docs/adr/0060). Each that an earlier turn's evidence had shown
  // is no turn's again; of a correction, earlier than the turns it corrects,
  // whose requests are its own.
  (
    #|UPDATE requests SET turn=NULL WHERE turn IS NOT NULL AND EXISTS(
    #| SELECT 1 FROM attempts a WHERE a.id=requests.id
    #| AND a.turn<=(SELECT MAX(b.turn) FROM attempts b WHERE b.id=requests.id AND b.turn<requests.turn
    #|  AND b.origin IS NOT NULL AND b.phase<>'review' AND b.outcome<>'rejected')
    #| AND a.origin IS NOT NULL AND a.phase<>'review' AND COALESCE(a.ended,requests.seen)>=requests.seen
    #| AND json_extract(a.context,'$.requests.upto')>=requests.serial
    #| AND instr(char(10)||COALESCE(json_extract(a.context,'$.linked[0]'),json_extract(a.context,'$.linked')),
    #|  char(10)||a.id||' '||requests.topic||' ')>0);
  ),
  // Every landing stays kept (docs/adr/0063), found by its time, its number
  // or its first seven digits. Of a mandate keeping 20, what 0.1.54 and
  // before deleted is put back where the store still proves it, one ms
  // before the oldest kept, as each deleted was seen no later: a landing a
  // reconsideration showed (its text names the first three, its evidence
  // their whole commits, in one order), and one a turn's linked evidence
  // showed landed after an earlier turn's showed it not done. Coverage of a
  // landing sharing a number with another checkout's put back, or seven
  // digits with another commit's, is judged again, once, from every report
  // since it landed (docs/adr/0048). No other coverage changes, nor history.
  // Evidence is split at its newlines as JSON, no backslash of it left to
  // break that.
  (
    #|CREATE INDEX landings_at ON landings(id,at);
    #|CREATE INDEX landings_number ON landings(id,substr(topic,instr(topic,'#')));
    #|CREATE INDEX landings_digits ON landings(id,lower(substr(sha,1,7)));
    #|CREATE TEMP TABLE pruned AS SELECT id,MIN(at) AS oldest FROM landings GROUP BY id HAVING COUNT(*)>=20;
    #|WITH RECURSIVE shown(id,topics,commits) AS (
    #| SELECT b.id,substr(question,instr(question,'since then ')+11,instr(question,' landed and no report')-instr(question,'since then ')-11)||', ',
    #|  substr(evidence,instr(evidence,' ')+1)||' '
    #| FROM backlog b JOIN pruned p ON p.id=b.id
    #| WHERE problem='runner:reconsider' AND instr(question,'since then ')>0
    #| UNION ALL
    #| SELECT id,substr(topics,instr(topics,', ')+2),substr(commits,instr(commits,' ')+1) FROM shown
    #| WHERE instr(topics,', ')>0 AND instr(commits,' ')>0),
    #|lines(id,turn,line) AS (
    #| SELECT a.id,a.turn,substr(e.value,length(a.id)+2) FROM attempts a JOIN pruned p ON p.id=a.id,json_each(a.context,'$.linked') l,
    #|  json_each('['||replace(json_quote(replace(l.value,'\','/')),'\n','","')||']') e
    #| WHERE a.context IS NOT NULL AND l.type='text' AND substr(e.value,1,length(a.id)+1)=a.id||' '),
    #|told(id,turn,topic,said) AS (SELECT id,turn,substr(line,1,instr(line,' ')-1),substr(line,instr(line,' ')+1,100)||' ' FROM lines),
    #|since(id,turn,topic,said,began) AS (
    #| SELECT id,turn,topic,said,MIN(CASE WHEN said NOT GLOB 'finished in tracker *' AND said NOT GLOB 'closed *' AND said NOT GLOB 'awaiting cut *' THEN turn END)
    #|  OVER (PARTITION BY id,topic) FROM told),
    #|proven(id,topic,sha) AS (
    #| SELECT id,substr(topics,1,instr(topics,' (')-1),substr(commits,1,instr(commits,' ')-1) FROM shown
    #| WHERE instr(topics,' (')>0 AND substr(topics,instr(topics,' (')+2,8)=substr(commits,1,7)||')'
    #| UNION
    #| SELECT id,topic,substr(said,instr(said,'landed as ')+10,instr(substr(said,instr(said,'landed as ')+10),' ')-1) FROM since
    #| WHERE began<turn AND (said GLOB 'finished in tracker landed as *' OR said GLOB 'closed landed as *' OR said GLOB 'awaiting cut landed as *'))
    #|INSERT OR IGNORE INTO landings(id,topic,sha,at,covered)
    #| SELECT n.id,n.topic,lower(n.sha),p.oldest-1,0 FROM proven n JOIN pruned p ON p.id=n.id
    #| WHERE instr(n.topic,'#')>0 AND length(n.sha)=40 AND n.sha NOT GLOB '*[^0-9a-fA-F]*'
    #| AND NOT EXISTS(SELECT 1 FROM landings k WHERE k.id=n.id AND k.topic=n.topic AND lower(k.sha)=lower(n.sha));
    #|UPDATE landings SET covered=NULL WHERE covered>0 AND EXISTS(
    #| SELECT 1 FROM pruned p JOIN landings o ON o.id=p.id AND o.at<p.oldest WHERE p.id=landings.id
    #| AND ((o.topic<>landings.topic AND substr(o.topic,instr(o.topic,'#'))=substr(landings.topic,instr(landings.topic,'#')))
    #|  OR (lower(o.sha)<>lower(landings.sha) AND lower(substr(o.sha,1,7))=lower(substr(landings.sha,1,7)))));
    #|DROP TABLE pruned;
  ),
  // Each distinct text of the rules a delivered turn was given, once
  // (docs/adr/0066). From here a turn's `context` holds its number in
  // `rules`; one from before holds the text itself and stays as it is.
  "CREATE TABLE turn_rules(serial INTEGER PRIMARY KEY, text TEXT NOT NULL UNIQUE);",
  // The landings no report has named, by checkout, newest first
  // (docs/adr/0069): a reconsideration reads those of the checkouts it may
  // be about alone. A proactive mandate with more landings than builds
  // before listed, 20, is selected for once more: one it may be about may
  // have ranked past them, and waited for the next landing.
  (
    #|CREATE INDEX landings_open ON landings(id,substr(topic,1,instr(topic,'#')-1),at DESC,topic) WHERE covered=0;
    #|UPDATE enrollment SET looked=NULL WHERE explore>=2 AND due IS NULL
    #| AND (SELECT COUNT(*) FROM landings l WHERE l.id=enrollment.id)>20
    #| AND EXISTS(SELECT 1 FROM landings l WHERE l.id=enrollment.id AND COALESCE(l.covered,0)=0);
  ),
  // The mandates whose stalls an earlier build may have counted by another
  // key than what woke each turn (docs/adr/0070): counted anew, once, by the
  // next pass.
  (
    #|CREATE TABLE recounts(id TEXT PRIMARY KEY);
    #|INSERT INTO recounts SELECT id FROM enrollment;
  ),
  // Of a backlog question about the cost of the code's structure, how to
  // check it (docs/adr/0071); NULL for every other, those from before too.
  "ALTER TABLE backlog ADD COLUMN architecture TEXT;",
  // A slow-operation question names the size class of the answers it is about
  // (docs/adr/0080). One told before names none: it stands for each size its
  // operation has the 5 samples a question needs of, a line each, so none is
  // asked again.
  // One chosen and not yet typed is of the condition it keeps, when it does.
  (
    #|UPDATE backlog SET evidence=evidence||COALESCE((
    #| SELECT group_concat(char(10)||backlog.evidence||substr(s.key,length(backlog.problem)-11),'') FROM signals s
    #| WHERE s.id=backlog.id AND s.kind='latency' AND json_array_length(s.samples)>=5 AND substr(s.key,1,length(backlog.problem)-8)=substr(backlog.problem,13)||' ~2^'),'')
    #| WHERE problem GLOB 'runner:slow:*' AND evidence GLOB '2^* ms';
    #|UPDATE enrollment SET chosen=json_set(chosen,'$.evidence',json_extract(chosen,'$.evidence')||COALESCE(
    #| substr(json_extract(chosen,'$.said.asked_of.key'),length(json_extract(chosen,'$.key'))-11),
    #| (SELECT group_concat(char(10)||json_extract(chosen,'$.evidence')||substr(s.key,length(json_extract(chosen,'$.key'))-11),'') FROM signals s
    #|  WHERE s.id=enrollment.id AND s.kind='latency' AND json_array_length(s.samples)>=5 AND substr(s.key,1,length(json_extract(chosen,'$.key'))-8)=substr(json_extract(chosen,'$.key'),13)||' ~2^'),''))
    #| WHERE json_extract(chosen,'$.key') GLOB 'runner:slow:*' AND json_extract(chosen,'$.evidence') GLOB '2^* ms';
  ),
  // No permission of Moon Tractor's own (docs/adr/0081). Which checkout each
  // origin works in, once looked up ("" for none), and those of a followed
  // goal's members, read again once for it. What a grant named stays as the
  // mandate's project until a steer; one a steer followed names none. The
  // grants stay as history that nothing reads. A write kept under a grant
  // that ended stays unsent. Each conversation that took a turn hears once
  // that its earlier limits are gone.
  (
    #|ALTER TABLE origins ADD COLUMN checkout TEXT;
    #|ALTER TABLE following ADD COLUMN checkouts TEXT;
    #|UPDATE following SET retry=1 WHERE source LIKE 'goal:%';
    #|CREATE TABLE projects(id TEXT PRIMARY KEY, checkout TEXT NOT NULL);
    #|INSERT INTO projects SELECT id,checkout FROM grants g WHERE COALESCE(why,'')<>'steered'
    #| AND NOT EXISTS(SELECT 1 FROM history h WHERE h.id=g.id AND h.at>=g.granted/1000 AND json_extract(h.request,'$.verb')='steer');
    #|UPDATE actions SET status='revoked',ended=CAST(strftime('%s','now') AS INTEGER)*1000,detail='the grant ended before it was sent'
    #| WHERE status='prepared' AND NOT EXISTS(SELECT 1 FROM grants g WHERE g.id=actions.id AND g.revoked IS NULL AND g.serial=actions.grant_serial);
    #|UPDATE origins SET rules=0 WHERE turns>0;
  ),
  // The first handoff each mandate enrolled from here on owes, one useful
  // turn to its origin and back (docs/adr/0082): the turn applied, what it
  // still lacks, its proof and when it was proved and told. Empty for every
  // mandate from before: an upgrade sends nothing.
  "CREATE TABLE startups(id TEXT PRIMARY KEY, turn INTEGER, lacks TEXT, proof TEXT, proved INTEGER, told INTEGER);",
  // What each mandate's followed issues came to that its next step does not
  // wait for, told together (docs/adr/0086): its state as its line of
  // evidence gives it, and since when it waits to be told.
  "CREATE TABLE gathered(serial INTEGER PRIMARY KEY, id TEXT NOT NULL, topic TEXT NOT NULL, title TEXT NOT NULL, state TEXT NOT NULL, at INTEGER NOT NULL, UNIQUE(id,topic));",
  // Of a backlog question (docs/adr/0085): when its giver last held it or
  // gave it new evidence, when it was last asked whether it still matters,
  // and why it was refused. Of an attempt, what became of each question its
  // report gave; NULL where they were never queued as the report came. Those
  // earlier builds took and kept no row of are put back as refused, matched
  // by their first 60 characters, so that who gave them can ask again.
  (
    #|ALTER TABLE backlog ADD COLUMN held INTEGER;
    #|ALTER TABLE backlog ADD COLUMN checked INTEGER;
    #|ALTER TABLE backlog ADD COLUMN fate TEXT;
    #|ALTER TABLE attempts ADD COLUMN questions TEXT;
    #|INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,fate)
    #| SELECT id,'agent',substr(q,1,200),COALESCE(json_extract(lead,'$.why'),''),NULLIF(json_extract(lead,'$.problem'),''),
    #|  COALESCE(json_extract(lead,'$.evidence'),''),'',CASE json_extract(lead,'$.value') WHEN 'high' THEN 2 ELSE 1 END,1,'refused',MIN(at),
    #|  'an earlier build merged it as a rewording, or dropped it from a full queue, with no word: give it again if it still matters'
    #| FROM (SELECT id,at,lead,trim(json_extract(lead,'$.question')) q FROM (
    #|  SELECT a.id,COALESCE(a.ended,a.started) at,CASE l.type WHEN 'object' THEN l.value ELSE '{}' END lead
    #|  FROM attempts a,json_each(CASE WHEN json_valid(a.answer) THEN a.answer ELSE '{}' END,'$.leads') l
    #|  WHERE a.id IN (SELECT id FROM enrollment))) g
    #| WHERE q<>'' AND NOT EXISTS(SELECT 1 FROM backlog b WHERE b.id=g.id AND substr(b.question,1,60)=substr(g.q,1,60))
    #| GROUP BY id,substr(q,1,60) ORDER BY MIN(at);
  ),
  // What was observed of each criterion, by its words, one row an
  // observation and none replaced; how the runner reads one itself; and what
  // turned for the worse, a row until it recovers, `told` by its turn
  // (docs/adr/0087). The checks of before come from the reports that gave
  // them, and each latest brief's evidence, failure and hypothesis take the
  // date and revision of the report that said them.
  (
    #|CREATE TABLE observations(serial INTEGER PRIMARY KEY, id TEXT NOT NULL, criterion TEXT NOT NULL, mark TEXT NOT NULL, at INTEGER NOT NULL, value REAL, subject TEXT, met INTEGER, UNIQUE(id,criterion,mark));
    #|CREATE INDEX observed_at ON observations(id,at);
    #|CREATE TABLE readings(id TEXT NOT NULL, criterion TEXT NOT NULL, better TEXT NOT NULL, unit TEXT, source TEXT, blob TEXT, unread TEXT, PRIMARY KEY(id,criterion));
    #|CREATE TABLE turnings(id TEXT NOT NULL, criterion TEXT NOT NULL, kind TEXT NOT NULL, said TEXT NOT NULL, due INTEGER NOT NULL, shown INTEGER, told INTEGER, PRIMARY KEY(id,criterion,kind));
    #|INSERT INTO observations(id,criterion,mark,at,met)
    #| SELECT id,criterion,'report:'||key,at,met FROM (
    #|  SELECT seq,id,key,at,json_extract(brief,'$.criteria['||(json_extract(request,'$.check')-1)||']') AS criterion,
    #|   NOT (turn IS NOT NULL AND trim(COALESCE(json_extract(request,'$.failed'),''))<>'') AS met
    #|  FROM history WHERE brief IS NOT NULL AND json_extract(request,'$.verb')='report' AND json_extract(request,'$.check') IS NOT NULL
    #|  UNION ALL SELECT seq,id,key,at,json_extract(brief,'$.criteria['||(json_extract(request,'$.withdraw')-1)||']'),0
    #|  FROM history WHERE brief IS NOT NULL AND json_extract(request,'$.verb')='report' AND json_extract(request,'$.withdraw') IS NOT NULL
    #| ) WHERE criterion IS NOT NULL ORDER BY seq;
    #|CREATE TEMP TABLE said AS SELECT id,seq,at,json_extract(brief,'$.revision') AS revision,json_extract(request,'$.check') AS n,
    #| json_extract(request,'$.failed') AS failed,json_extract(request,'$.hypothesis') AS hypothesis
    #| FROM history WHERE brief IS NOT NULL AND json_extract(request,'$.verb')='report';
    #|CREATE TEMP TABLE last AS SELECT MAX(seq) AS seq FROM history WHERE brief IS NOT NULL GROUP BY id;
    #|UPDATE history SET brief=json_set(brief,'$.evidence',json((
    #| SELECT json_group_array(json_patch(e.value,COALESCE((SELECT json_object('at',s.at,'revision',s.revision) FROM said s WHERE s.id=history.id AND s.n=json_extract(e.value,'$.check') ORDER BY s.seq DESC LIMIT 1),'{}')))
    #| FROM json_each(history.brief,'$.evidence') e))) WHERE seq IN (SELECT seq FROM last);
    #|UPDATE history SET brief=json_set(brief,'$.findings.failed_since',json((
    #| SELECT json_patch('{}',json_object('at',s.at,'revision',s.revision,'check',s.n)) FROM said s WHERE s.id=history.id AND s.failed IS NOT NULL ORDER BY s.seq DESC LIMIT 1)))
    #| WHERE seq IN (SELECT seq FROM last) AND json_extract(brief,'$.findings.failed') IS NOT NULL
    #| AND EXISTS(SELECT 1 FROM said s WHERE s.id=history.id AND s.failed IS NOT NULL);
    #|UPDATE history SET brief=json_set(brief,'$.findings.hypothesis_since',json((
    #| SELECT json_object('at',s.at,'revision',s.revision) FROM said s WHERE s.id=history.id AND s.hypothesis IS NOT NULL ORDER BY s.seq DESC LIMIT 1)))
    #| WHERE seq IN (SELECT seq FROM last) AND json_extract(brief,'$.findings.hypothesis') IS NOT NULL
    #| AND EXISTS(SELECT 1 FROM said s WHERE s.id=history.id AND s.hypothesis IS NOT NULL);
    #|DROP TABLE said;
    #|DROP TABLE last;
  ),
  // When work each mandate's next step waited for was seen to stop, and when
  // it was told (docs/adr/0088). Of an open on Moon Tractor's own checkout,
  // the mandate and harm it says it lessens, or `none`, and the issues one
  // that lessens none waits behind; NULL on every other and on those before.
  (
    #|CREATE TABLE stops(serial INTEGER PRIMARY KEY, id TEXT NOT NULL, at INTEGER NOT NULL, told INTEGER);
    #|CREATE INDEX stops_of ON stops(id,at);
    #|ALTER TABLE actions ADD COLUMN lessens TEXT;
    #|ALTER TABLE actions ADD COLUMN behind TEXT;
  ),
  // Keep jobs, receipts, evidence and both historic cursors as they were.
  // The director must opt into new handoffs. Nothing in flight is a plan
  // and an interrupted write could have taken effect (docs/adr/0090).
  (
    #|UPDATE submissions SET status='retired' WHERE status IN ('prepared','queued');
    #|UPDATE actions SET status='withdrawn',ended=CAST(strftime('%s','now') AS INTEGER)*1000,
    #| detail=COALESCE(detail,'the tracker retired before this write was sent') WHERE status IN ('prepared','held');
    #|UPDATE actions SET status='uncertain',detail=COALESCE(detail,'the tracker retired with this write in flight') WHERE status='sending';
    #|UPDATE actions SET followed=0 WHERE followed=1;
    #|UPDATE following SET digest=0,alerts=0,retry=0,wake=NULL;
  ),
]
