# Pace a question the runner chooses by its benefit

Amends ADR 0027. A proactive mandate with nothing queued had a high-benefit research question ranked first of two, eligible 7,200 s after the last turn: a lead of the same benefit waits 900. The owner asked that autonomous choices take the same pace.

## Decision

A grounded question, research among them, waits after the last turn by the benefit it was ranked with: high 15 minutes, ordinary 30, the rule a lead takes; a lead still also waits out its seen time. Ranking, source precedence, evidence, deduplication, busy deferral, slowing to 6 hours after 3 empty investigations, awaits, origin and research access are unchanged; no model decides. The benefit is already known and busy, repeated and unproductive work is already held back, so the longer wait bought nothing.

At upgrade, a choice still pending 2 hours after the last turn, not slowed, deferred for a busy block, held by a not-before, replaced by an appointment or in flight, is due by its benefit after that same turn: at once if that is past. Its selection and evidence are kept; a migration runs once, so a restart moves nothing again. The owner's case was already pending.

## Measured

`scripts/backlog-bench.sh` (12 simulated hours) and `scripts/research-bench.sh` (24, every pass a restart), release builds, ad649b9 against this change:

| workload | messages | delivered at, s | Rex calls | wall ms |
|---|---|---|---|---|
| healthy, proactive | 5; 5 | 0, 7200, 14400, 21600, 43200; 0, 1800, 3600, 5400, 27000 | 464; 464 | 11529; 13868 |
| slow, proactive | 5; 5 (1 measured) | 0, 4800, 12000, 19200, 40800; 0, 1800, 3600, 4200, 25800 | 464; 464 | 16715; 22705 |
| evidence or off, both | 1 or 2; the same | the same | 432 or 440; the same | 9359 to 17918; 15198 to 20982 |
| research public, local, evidence | 4, 4, 1; the same | | 888, 888, 864; the same | 26773 to 32361; 18194 to 22589 |

Each proactive row's last question waited 6 hours, slowed after 3 found nothing. No runner-started model, network search past the first 12 hours, or new session. Wall time is the host's noise, its load about 200.

## Reproducer

`moon test --target native cmd/main/pace_wbtest.mbt` fails at ad649b9.

## Rollback

A revert; the migration's due times stay as moved (ADR 0014).
