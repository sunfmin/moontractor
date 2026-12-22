# Recover a bare number another checkout landed later

Extends ADRs 0053 and 0054. 0.1.49 judged a bare number again by whole seconds. An issue verified by its number alone lost its coverage when another checkout landed that number after the report, in the same second, and was itself verified in that second. The recovery of ADR 0054 looks only for commits sharing seven digits, so 0.1.50 left the first issue open, and the next question listed it again.

## Decision

1. At upgrade, a landing left open is judged again, once, where a turn's report of the second another checkout landed its number ended before that landing. The proof is ADR 0054's, and so is the judgment: at the millisecond the turn ended.
2. What nothing kept orders stays open: a number landed before the report or in its very millisecond, a report by hand, a turn not kept, a mandate keeping 20 landings.
3. Coverage kept is not touched, so the other checkout's own confirmation stays with its time, and no report changes. A reconsideration chosen and not yet delivered is withdrawn, and chosen again if it still holds.

## Considered options

Widening the step of ADR 0054 would miss each store 0.1.50 opened: a released step is never edited. Judging every open landing again also reads those no such report can cover.

## Measured

`scripts/coverage-bench.sh OLD NEW tests/standins REPORT LANDING VIA "Verified #1" "app 1 123456ab" "THEN:…"`, the last naming the second landing in full: what the question after the third landing lists, #1 the verified landing, #3 the third. OLD 0.1.48, one run each; VIA 0.1.49, and 0.1.49 then 0.1.50, alike.

| report, landing, then, ms | NEW 0.1.50 | this build | this build, no VIA |
|---|---|---|---|
| 100, 400, 700 | #1 #3 | #3 | #3 |
| 997, 998, 999 | #1 #3 | #3 | #3 |

24 Rex and 70 tracker calls either build, one message for the installation, none after three restarts, no model.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt cmd/main/reconsider_wbtest.mbt` fails at 15c57c5.

## Rollback

A revert: recovered coverage stays as written.
