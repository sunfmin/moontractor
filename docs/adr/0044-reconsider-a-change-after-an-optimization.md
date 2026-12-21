# Reconsider a change that landed after the last optimization

Extends ADRs 0027 and 0032; extended by ADR 0047. On 0.1.37 a mandate with all 17 backlog questions told asked nothing at +7 h, +24 h and +7 d, though goal issues landed after optimizations naming their case and what stayed untested.

## Decision

A pass keeps a landing as a followed issue goes from not done to done `landed as SHA`, woken or not: commit and time, the newest 20 a mandate. A first read is a baseline: an upgrade keeps none.

When proactive and every grounded question is told on the same evidence, selection asks one reconsideration: the last optimization since the last steer (measured work, after below before, on a named case) against later landings, in the granted checkout or one the optimization names, that no report since names: its issue, or its number unqualified, not run on; or 7+ hex digits its commit starts or extends. It names the case, its numbers, what it left untested and the rerun that tells. Status shows why now.

None for a covered change, one landed before the optimization, another checkout, a closure without a landing, a source last read in part, or a newer measurement. Told once on its evidence (optimization and commits), kept in the backlog: a restart replays nothing; a new landing renews it once.

A landing after the last look brings a waiting mandate back to selection: one index probe a pass; no tracker read, Rex call, model or session. Waits, busy, not-before, pause, closure, evidence-only and off hold (ADR 0014); pacing is an ordinary grounded question's (ADR 0032); old evidence stays old (ADR 0030).

## Measured

`scripts/reconsider-bench.sh BINARY tests/standins CASE [SIZE]`: 9 simulated days, passes every 15 min for 2 days, then hourly, each a process; year: 105120 reports of the mandate, 37 MB, and 20000 of 50 others. Release builds, 91bc587→346e39c, one run each; small; year:

| case | messages | reconsiderations | Rex calls | growth, KB | wall, s | CPU, s | read steps |
|---|---|---|---|---|---|---|---|
| quiet | 3→3; 4→4 | 0→0; 0→0 | 372→372; 378→378 | 80→80; 92→92 | 27→31; 123→152 | 6.8→7.6; 7.1→7.9 | 102→113; 583→594 |
| changed | 3→4; 4→5 | 0→1; 0→1 | 373→379; 379→385 | 80→100; 92→104 | 34→45; 134→122 | 7.9→9.0; 7.4→6.9 | 102→149; 583→620 |
| covered | 4→4; 5→5 | 0→0; 0→0 | 379→379; 385→385 | 96→96; 100→100 | 34→41; 88→89 | 8.5→8.9; 6.6→6.6 | 124→149; 595→620 |
| irrelevant | 3→3; 4→4 | 0→0; 0→0 | 373→373; 379→379 | 80→80; 92→92 | 38→29; 134→116 | 8.1→7.0; 7.2→6.4 | 102→127; 583→608 |

No run started a model. The extra message, 6 Rex and 2 tracker calls and 20 KB are its turn's; other cases match the base call for call. Read steps: SQLite's, its three reads, final store. Wall and CPU are host noise, load 35 to 80.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt cmd/main/reconsider_wbtest.mbt` fails at 91bc587.

## Rollback

A revert keeps the `landings` table (ADR 0014); one told stays told.
