# Count a correction only when the agent's check is withdrawn

Narrows ADR 0041. Its correction was any `mandate report` written by hand right after the agent's accepted report. On installed 0.1.39 a proactive ongoing mandate with two criteria, its owner reporting ready with a new passing check (1, then 2) after each of two accepted waits, was told in 3 of 3 runs that the owner corrected its handoff twice, though nothing was corrected: adjacency is no evidence of rework.

## Decision

1. A correction is the owner's withdrawal (`mandate report --withdraw N`) of check N while the attestation it removes is the one an accepted report of the agent's wrote. It names that report's turn; each turn counts once, whatever withdraws it again.
2. A check the owner attested, or the agent withdrew itself (its own failed check), or a round's finish cleared, is no longer the agent's: withdrawing it counts nothing. A report beside the agent's, a new check, a milestone, a ready report after a ready one and any other update count nothing, adjacent or not.
3. Read from the structured fields of the latest 50 kept writes since the last steer (check, validation, failed, withdraw): no text, model, transcript or write. Recovery, refusal, threshold, waits and deduplication stay as ADR 0041 decided.

## Considered options

Adjacency minus reports adding a check still counts ambiguous updates and names no reworked turn. Reading report text is inference.

## Measured

`scripts/friction-bench.sh BINARY tests/standins CASE`: 24 simulated hours, a pass every 5 minutes, each its own process; new cases on two criteria. 10166cb→this change, release builds, small:

| case | owner steps | friction questions | grounded questions told | turns delivered | Rex calls | wall, s |
|---|---|---|---|---|---|---|
| corrected (2 plain ready reports) | 2 | 1→0 | 2→1 | 2→1 | 300→294 | 19→19 |
| milestones (new check 1, then 2) | 2 | 1→0 | 1→0 | 1→0 | 294→288 | 19→26 |
| together (both after one wait) | 2 | 0→0 | 0→0 | 0→0 | 288→288 | 18→28 |
| progress (ready after ready) | 2 | 0→0 | 0→0 | 25→25 | 438→438 | 20→31 |
| unrelated (own check, withdrawn, twice) | 4 | 1→0 | 4→3 | 4→3 | 312→306 | 24→32 |
| mixed (1 withdrawal, 1 milestone) | 2 | 1→0 | 2→1 | 2→1 | 300→294 | 19→29 |
| withdrawn (2 agent checks withdrawn) | 2 | 1→1, turns 1 and 2 | 3→3 | 3→3 | 306→306 | 17→30 |
| recovered, isolated, steered, refused, off | 4, 1, 2, 0, 2 | 1, 0, 0, 0, 0 both | same | same | same | |

The refused case's refusal question stays 1. In every run after, the runner started no model and status reads wrote nothing; `cmd/main/friction_wbtest.mbt` shows both new checks and the owner's wait kept. Saved calls and turns are the false question's; wall time is host load (after ran beside other gates).

## Reproducer

`moon test --target native service/friction_wbtest.mbt` fails at 10166cb.

## Rollback

A revert: nothing is stored for it. A question told under ADR 0041 stays in the backlog as told.
