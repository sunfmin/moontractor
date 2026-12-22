# Ask again only to show a change not shown

Extends ADRs 0044 and 0048. A reconsideration shows at most three changes, but was told again whenever its list of open commits differed from each told before. On 0.1.49, two issues landed after an optimization were asked about together; the answer named one, and the other, already shown, was asked about again: a message, a model turn and six Rex calls with no new work.

## Decision

1. A reconsideration is asked only when it would show a change that none told before, for the same optimization, has shown. A report that leaves only shown changes asks nothing, whatever the order they landed or were named in.
2. A change listed but not shown, a fourth, stays unseen: it is asked about once a report leaves it room among the newest three open.
3. What was left open stays open: the next landing's question shows it beside the new one, as ever.
4. The evidence kept is unchanged: the optimization and every open commit, those shown first. So the first three commits of each evidence told are what it showed, in a store from before too; seven digits are read by ADR 0051. Nothing migrates.
5. A reconsideration an earlier build chose and has not delivered is judged by the same rule once it is due: one that would show only shown changes is withdrawn, untold, and its mandate is selected for in the same pass. One with a change not shown, one of a mandate with a turn out, and every other wake stay as they are.

## Considered options

Keeping only the shown commits as evidence loses the open ones from status and makes a reverted build ask again. Keeping them in a column of their own says twice what the order says. Covering what was shown would claim a check nobody made. Withdrawing every chosen one by a migration loses an unshown change if a source cannot be read at the next pass.

## Measured

`scripts/reconsider-bench.sh BINARY tests/standins partial small SAYS`: two commits land before the first reconsideration, which shows both; its answer names SAYS; 9 simulated days. Release builds, 0.1.49→this change, one run each, several at once; upgraded: 0.1.49 until that question is typed, this change after.

| named | reconsiderations | messages | Rex | tracker | wall, s | CPU, s |
|---|---|---|---|---|---|---|
| first | 2→1 | 5→4 | 387→381 | 734→732 | 43.1→42.9 | 9.4→9.3 |
| second | 2→1 | 5→4 | 387→381 | 734→732 | 43.1→42.9 | 9.3→9.3 |
| both | 1→1 | 4→4 | 381→381 | 732→732 | 46.5→46.8 | 9.7→9.6 |
| neither | 1→1 | 4→4 | 381→381 | 732→732 | 46.7→46.8 | 9.6→9.6 |
| first or second, upgraded | 1 | 4 | 381 | 732 | 46.4 | 10.6 |
| first or second, upgraded after it chose the next; 0.1.50 alike; 0.1.51→this | 2→1 | 5→4 | 388→382 | 736→734 | 41.3→46.2 | 9.1→9.3 |

No run started a model itself. Wall and CPU do not differ beyond noise.

## Reproducer

The command ADR 0054 gives also runs this decision's eight tests, which fail without this change.

## Rollback

A revert reads the same evidence, and asks again when a list shrinks.
