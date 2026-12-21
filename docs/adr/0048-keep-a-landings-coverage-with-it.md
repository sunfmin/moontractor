# Keep a landing's coverage with it

Extends ADR 0044. A reconsideration counted a landing covered when one of the mandate's newest 50 reports since it landed named it. On 0.1.41 a landing an answer named was asked about again once 50 later reports, unrelated waits among them, pushed that answer out: two reconsiderations, the second about the change already checked. On 0.1.42 two commits sharing their first seven digits were one change: the second landing, never asked about.

## Decision

1. Each landing keeps its coverage: when a report is kept, each landing of the mandate seen by then that it names, by the rules of ADR 0044, is covered from then on, however many reports follow, across restarts and upgrades. Nothing else uncovers it; a later distinct landing is uncovered until a report names it.
2. A reconsideration reads the kept landings and the last work, and no report: its cost does not grow with the history.
3. A change is its whole commit: open changes are grouped, and the evidence a reconsideration is told on kept, by the whole commit; its text shows seven digits. Evidence a build from before kept, seven digits a commit, stays told while one kept landing of the mandate begins with each.
4. A landing from before (coverage NULL) is judged once, at its next reconsideration, from every report kept since it landed, and the verdict kept: a store from before neither loses a covering report older than 50 nor gains one.

## Considered options

A wider window moves the edge. Reading each report since the oldest kept landing at each reconsideration grows with the history, a year's in one pass.

## Measured

`scripts/reconsider-bench.sh BINARY tests/standins CASE [SIZE [SAYS [SHA [FILLERS]]]]`, ADR 0044's workload; `filled`: the stand-in issue lands, the answer names it, the owner reports FILLERS waits, it lands again as another commit, answered naming neither. Release builds, 8868597→a706717, one run each; covered: reconsiderations naming the first commit.

| case | asked | covered | Rex | tracker | read steps |
|---|---|---|---|---|---|
| filled 48 | 1→1 | 1→0 | 398→398 | 736→736 | 1229→727 |
| filled 49 | 1→1 | 1→0 | 398→398 | 736→736 | 1241→739 |
| filled 50 | 1→1 | 1→0 | 398→398 | 736→736 | 1253→751 |
| filled 51 | 1→1 | 1→0 | 398→398 | 736→736 | 1265→763 |
| filled 50, full SHA | 1→1 | 1→0 | 398→398 | 736→736 | |
| covered | 0→0 | 0→0 | 379→379 | 728→728 | 149→96 |
| changed | 1→1 | 1→1 | 379→379 | 728→728 | 149→96 |
| filled 50, year | 1→1 | 1→0 | 398→398 | 736→736 | 1253→751 |
| covered, year | 0→0 | 0→0 | 385→385 | 730→730 | 620→108 |

Base loses the cover from 48: the waking turn's answers count too. No model ran. Wall: host noise. Decision 3 came after these builds; its tests show it.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt cmd/main/reconsider_wbtest.mbt` fails at 8868597.

## Rollback

A revert keeps the `covered` column, unread; reconsideration reads the newest 50 reports again.
