# On upgrade, a row is the turn's that applied it

Moontractor#111. Amends ADR 0046's upgrade. 0.1.42 named a row under `runner-N` or `runner-N-finish` turn N's when turn N was not rejected: an owner's report under `runner-2` written before turn 2 was delivered, a turn delivered or answered but not applied, became turn 2's beside its real answer under `runner-2.2`; one under `runner-1-finish` after turn 1 ended finishing nothing, turn 1's. Withdrawing such a check was told as a second correction (ADR 0045).

## Decision

1. On upgrade, a row is turn N's only when turn N's own application wrote it: N ended, not rejected; the row written between its start and end; a report with its answer's fact and check, or a finish its answer asked for. Every other row is the owner's. Keys, contents, retries and attempts are unchanged.
2. The same step repairs a 0.1.42 store: a turn it named that fails 1 is the owner's again, a turn 0.1.42 itself applied stays.
3. A correction question chosen and not delivered, with no turn running, is withdrawn as `reset_to_wait` does; the next pass chooses it again only if it still holds.

## Considered options

A key or adjacency says nothing of the writer (ADR 0046). Editing the released step leaves 0.1.42 stores wrong.

## Measured

`scripts/provenance-bench.sh BINARY tests/standins CASE UPGRADE MAKER [MIDDLE]`, MAKER 0.1.41 (4479a82), MIDDLE 0.1.42 for migrated; release builds, 3 runs each, all alike. Friction questions after 12 passes, 0.1.42 → this change:

| case | fresh | before | delivered | answered | applied | migrated |
|---|---|---|---|---|---|---|
| runner (`runner-T`, withdrawn) | 0→0 | 0→0 | 1→0 | 1→0 | 0→0 | 1→0 |
| finish (`runner-1-finish`) | 0→0 | 0→0 | 0→0 | 0→0 | 0→0 | 0→0 |
| owner (`owner-2`) | 0→0 | 0→0 | 0→0 | 0→0 | 0→0 | 0→0 |
| agent (2 agent checks withdrawn) | 1→1 | 1→1 | 1→1 | 1→1 | 1→1 | 1→1 |

0.1.42 named the owner's `runner-T` and stale `runner-T-finish` turn T after a delivered, answered or migrated upgrade, `runner-1-finish` turn 1 after any; now every owner's row, and another mandate's `runner-T`, is the owner's, each turn's own its turn's. Both: the mandate waits for the owner, turn T's answer kept once (none in runner/applied: 0.1.41 rejected it), 2 turns and 24 Rex calls in the 12 passes, nothing new after pass 9. First command 10–18 ms (0.1.42: 11–28). A 0.1.42 store of 100,000 rows and 50,000 turns migrates in 203 ms (34 ms reopened), all 50,000 of the runner's rows kept.

## Reproducer

`moon test --target native service/pass_wbtest.mbt` fails at 8868597.

## Rollback

A revert: rows keep the turn this step left; a withdrawn question is chosen again by evidence.
