# Research a current problem within exploration, and keep the conclusion

Extends ADR 0027. Installed 0.1.20 running `scripts/action-bench.sh` delivered 6 messages, 3 routine. Nothing asked how others group alerts, nor remembered it.

## Decision

Research is an exploration: a backlog question under the same selection, clock, deduplication and holds (ADRs 0010, 0015, 0016, 0018, 0020 to 0025, 0027). A research lead names why, decides and a problem or evidence, else is dropped. Proactive with nothing queued, the runner grounds one on the open problem or the last measurement.

The bound origin researches with its own tools, as its project allows ("The bound origin researches with its available tools within the approved mandate"). New enrollments are public; older ones stay local, which uses no network. `--research public|local` sets it in place; denied access keeps it local until set public.

The report's `research` holds decision, reason, access, queries, sources (link, date or version, claim, bearing, basis), transfers, unknowns, experiment and reopen_when. Refused: public research under local or citing nothing that bears; a malformed source; a query carrying a path, key, address, private host, reference, identifier or four words of the mandate; a rejection without reopen_when; a problem resolved by research. Sources are data.

A conclusion is kept per mandate on its thread, at most 60 ("Keep decisions and reconsideration criteria with the relevant mandate"). A question it answers, by problem, rewording or naming it, is never queued or looked up again; new evidence reopens it once and supersedes it, kept for `--all`. A promising transfer queues its experiment. Accepted needs a supported local result. Only then may a tracker write follow, and only an installed check resolves the problem.

## Measured

`scripts/research-bench.sh BINARY tests/standins RESEARCH [HISTORY]`, 24 simulated hours, every pass a restart, release builds; ccfe94b against this change:

| research, retained | messages | research questions | searches, reads: first 12 h; after | Rex calls | prompt bytes | growth, bytes | wall ms |
|---|---|---|---|---|---|---|---|
| public, 0 | 3; 4 | 0; 1 | 0; 1, 4; 0, 0 | 880; 888 | 1316; 2013 | 73728; 90112 | 17530; 18895 |
| local, 0 | 3; 4 | 0; 1 | 0; 0 | 880; 888 | 1316; 1960 | 73728; 86016 | 18505; 19720 |
| evidence, 0 | 1; 1 | 0; 0 | 0; 0 | 864; 864 | 425; 424 | 45056; 45056 | 17771; 17453 |
| public, 30000 | 3; 4 | 0; 1 | 0; 1, 4; 0, 0 | 880; 888 | 1326; 2028 | 73728; 90112 | 17651 to 17712; 17857 to 18030 |
| evidence, 30000 | 1; 1 | 0; 0 | 0; 0 | 864; 864 | 425; 424 | 45056 to 49152; 49152 | 18043 to 18187; 17858 to 18981 |

Extra calls are the research turn's own. `scripts/backlog-bench.sh` healthy, every policy: identical messages and calls. No runner-started model, live conversation or network.

## Reproducer

`moon test --target native cmd/main/research_wbtest.mbt` fails at ccfe94b.

## Rollback

`runner explore ID --research local`, or `--policy evidence`; a revert keeps the migration (ADR 0014).
