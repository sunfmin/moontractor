# Judge a turn's report at its millisecond

Clarifies ADRs 0048 and 0051. A report covers by digits only what one whole commit among the landings seen by then has. Judged again at upgrade, "by then" was the report's whole second: a commit sharing the digits that landed after the report, in the same second, made them ambiguous. 0.1.47 and 0.1.48 took back a valid verification so, and told its conversation that no report named the change.

## Decision

1. A turn's report is judged again at the millisecond its turn ended, found by the turn its history row names (ADR 0049): a landing after it was not seen. A report by hand, or one whose turn is not kept, has only its second, and each landing of that second counts as seen, as does a landing of the turn's very millisecond.
2. So digits stay ambiguous, and both landings open, where nothing kept proves the order; an issue or longer digits named still cover their own.
3. At upgrade, a landing 0.1.47 or 0.1.48 left open is judged again, once, where a turn's report of the second another commit sharing its seven digits landed ended before that landing. A mandate keeping 20 landings is left as it is: one pushed out may have shared the digits. A reconsideration chosen and not yet delivered is withdrawn with it, and chosen again if it still holds.

## Considered options

Editing the step of ADR 0051 to keep coverage the old build gave one of the two would keep reports by hand too; a released step is never edited. Keeping milliseconds in history changes every row for a tie the turns already settle. Guessing the order of a tie drops a check unseen.

## Measured

`scripts/coverage-bench.sh OLD NEW tests/standins REPORT LANDING [VIA]`: what the two questions after the upgrade list, #1 the verified landing. OLD 0.1.45 (0.1.44 and 0.1.46 alike at 100, 700), one run each, the same with VIA 0.1.48.

| report, landing, ms | NEW 0.1.48 | this build |
|---|---|---|
| 100, 700 | #1 #2; #1 #2 #3 | #2; #2 #3 |
| 998, 999 | #1 #2; #1 #2 #3 | #2; #2 #3 |
| 500, 1100 | #2; #2 #3 | #2; #2 #3 |
| 999, 1000 | #2; #2 #3 | #2; #2 #3 |
| 700, 100 | #1 #2; #1 #2 #3 | #1 #2; #1 #2 #3 |
| 700, 700 | #1 #2; #1 #2 #3 | #1 #2; #1 #2 #3 |

30 Rex and 75 tracker calls either build, one message for the installation, none after three restarts, no model.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt cmd/main/reconsider_wbtest.mbt` fails at fc5a826.

## Rollback

A revert: recovered coverage stays as written.
