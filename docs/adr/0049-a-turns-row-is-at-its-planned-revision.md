# On upgrade, a turn's row is the one at its planned revision

Moontractor#113. Amends ADR 0047. Its step judged each row alone by second, fact and check. An owner's report under `runner-2` at 1000.2 s, the turn delivered at 1000.4 s, applied at 1000.8 s under `runner-2.2` with the same fact and check (any reference), stayed turn 2's beside it once 0.1.42 had named it and applied the turn: withdrawing it was told as a second correction.

## Decision

1. On upgrade, a row is turn N's only when it is the write N's application made: applied, not stale (`brief` kept), at the revision N was planned on (`attempts.revision`), one more for its finish. Every apply path requires that revision, and each non-stale write moves it on, so at most one report and one finish are. Every other row is the owner's. Keys, contents, retries, waits and attempts are unchanged.
2. It runs after ADR 0047's step, so it repairs stores 0.1.42 and 0.1.43 opened and direct upgrades alike.
3. A correction question chosen and not delivered, with no turn running, is withdrawn as ADR 0047 does.

## Considered options

Seconds, content and reference cannot tell a same-second owner's copy from the answer. The highest `seq` would make a later owner's write the turn's.

## Measured

`scripts/provenance-bench.sh BINARY tests/standins CASE UPGRADE 0.1.41 [0.1.42[:0.1.43]]`, MAKER 0.1.41 (4479a82), MIDDLE 0.1.42 (8868597); release builds, 3 runs each, all alike. Friction questions after 12 passes, installed 0.1.43 → this change:

| case | fresh | direct | 0.1.42 delivered | 0.1.42 answered | 0.1.42, 0.1.43 opened |
|---|---|---|---|---|---|
| same (`runner-T`, same second, fact, check) | 0→0 | 0→0 | 1→0 | 1→0 | –→0 |
| same-ref (same, equal reference) | 0→0 | 0→0 | 1→0 | 1→0 | –→0 |
| runner (ADR 0047) | 0→0 | 0→0 | 0→0 | 0→0 | –→0 |
| agent (2 agent checks withdrawn) | 1→1 | 1→1 | 1→1 | 1→1 | –→1 |

In same and same-ref 0.1.43 kept `runner-T` and `runner-T.2` both turn T's; now `runner-T` is the owner's, `runner-T.2` turn T's. Every case: the mandate waits for the owner, nothing new after pass 9, 18 Rex calls in the 12 passes (same, same-ref; 1 turn delivered) or 24 (runner, agent; 2), unchanged. A run is 1.3–2.9 s wall; BINARY's first command 10–27 ms (0.1.43: 10–28).

## Reproducer

`moon test --target native service/pass_wbtest.mbt` fails at 89adf2e.

## Rollback

A revert: rows keep the turn this step left; a withdrawn question is chosen again by evidence.
