# Reconsider a change that landed after the last optimization

Extends ADRs 0027 and 0032. On 0.1.37 an ongoing mandate had tried all 17 backlog questions, resolved 23 problems and evidenced its criteria; checks at +7 h, +24 h and +7 d asked nothing. Its last optimization reports named a healthy case and what stayed untested, and issues of its goal landed after them; selection read only fresh candidates, so nothing asked whether the two interact.

## Decision

A landing is kept as the pass sees a followed issue go from not done to done with `landed as SHA`, woken or not: its commit and time, the newest 20 a mandate. A first read is a baseline, so an upgrade keeps none.

When proactive and every grounded question is told on the same evidence, selection asks one reconsideration: the last optimization since the last steer (measured work, after below before, on a named case) against the landings after it, in the granted checkout or one the optimization names, that no report since its landing names by issue or commit. The question names the case, its numbers, what it left untested and the rerun that tells: a time past the old after, or another outcome, shows they interact. Status shows why now.

None for a covered change, one landed before the optimization, another checkout, a closure without a landing, a source the last pass could not read whole, or a newer measurement. Told once on its evidence (the optimization and the commits), kept in the backlog, so a restart replays nothing; a new landing renews it once.

A landing after the last look brings a waiting mandate back to selection: one index probe a pass, no tracker read, Rex call, model or session. The wait, busy deferral, not-before, pause, closure, evidence-only and off hold (ADR 0014); it is paced as an ordinary grounded question, 30 minutes after the last turn, 6 hours once slowed (ADR 0032); old evidence stays old (ADR 0030).

## Measured

`scripts/reconsider-bench.sh BINARY tests/standins CASE [SIZE]`: 9 simulated days, a pass every 15 minutes for 2 days then hourly, each a process; year holds 105120 reports of the mandate (37 MB) and 20000 of 50 others. Release builds of 91bc587→346e39c, one run each; small; year:

| case | messages | reconsiderations | Rex calls | tracker calls | growth, KB | wall, s | CPU, s | read steps |
|---|---|---|---|---|---|---|---|---|
| quiet | 3→3; 4→4 | 0→0; 0→0 | 372→372; 378→378 | 724→724; 726→726 | 80→80; 92→92 | 27→31; 123→152 | 6.8→7.6; 7.1→7.9 | 102→113; 583→594 |
| changed | 3→4; 4→5 | 0→1; 0→1 | 373→379; 379→385 | 726→728; 728→730 | 80→100; 92→104 | 34→45; 134→122 | 7.9→9.0; 7.4→6.9 | 102→149; 583→620 |
| covered | 4→4; 5→5 | 0→0; 0→0 | 379→379; 385→385 | 728→728; 730→730 | 96→96; 100→100 | 34→41; 88→89 | 8.5→8.9; 6.6→6.6 | 124→149; 595→620 |
| irrelevant | 3→3; 4→4 | 0→0; 0→0 | 373→373; 379→379 | 726→726; 728→728 | 80→80; 92→92 | 38→29; 134→116 | 8.1→7.0; 7.2→6.4 | 102→127; 583→608 |

No run started a model. The extra message, its 6 Rex and 2 tracker calls and 20 KB are the reconsideration turn's own; quiet, covered and irrelevant runs match the base call for call. Read steps are SQLite's for the three reads, on the final store: a year adds about 480 to them before and after. Wall and CPU time are the host's noise, its load 35 to 80.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt cmd/main/reconsider_wbtest.mbt` fails at 91bc587.

## Rollback

A revert keeps the `landings` table (ADR 0014); a told reconsideration stays in the backlog as told.
