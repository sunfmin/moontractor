# List the landings a reconsideration may be about

Extends ADRs 0044 and 0063. A reconsideration read the mandate's newest 20 landings, then left out those of other checkouts, and a report covered only among the same 20. On 0.1.57 21 issues landed in one pass, one of them in the checkout its optimization names: ranked 21st by time and name, that one was never asked about, across restarts, until something else landed. With 20 landings, or the others' checkout named to rank after it, it was.

## Decision

1. A reconsideration lists the newest 20 landings it may be about: open, since the measurement, in the project's checkout (ADR 0081) or one the optimization names. What lands elsewhere takes none of their places. It still shows three (ADR 0065).
2. A report covers each landing it names, however many landed since. A number or digits stay ambiguous by every landing kept (ADR 0063).
3. Neither reads the record of landings. The open ones are found by checkout: one seek for each checkout, then at most 20 rows of each relevant one. Those a report may name are found by the numbers and first seven digits it holds.
4. At upgrade a proactive mandate that waits, with more than 20 landings and one open, is selected for once more: what was passed over is asked then, once, and not at the next landing.

## Considered options

A larger window moves the edge. Marking relevance as a landing is kept is wrong once a grant or an optimization changes it. Covering only among the relevant 20 forgets a verification made before the grant.

## Measured

`scripts/crowded-bench.sh BINARY tests/standins TOTAL [PLACE [NAME [SEEN [CASE [HISTORY]]]]]`, release builds, eeb10aa→this change, one run each, six at once; the others' checkout ranks before or after by name:

| landings, others, seen | questions | Rex | tracker | s |
|---|---|---|---|---|
| 20, before, tied | 1→1 | 31→31 | 462→462 | 18.6→17.4 |
| 21, before, tied | 0→1 | 25→31 | 460→483 | 17.7→17.8 |
| 22, before, tied | 0→1 | 25→31 | 480→504 | 17.9→18.2 |
| 21, after, tied | 1→1 | 31→31 | 483→483 | 19.6→19.9 |
| 22, after, staggered | 0→1 | 25→31 | 504→528 | 20.4→22.6 |
| 21, none relevant | 0→0 | 25→25 | 460→460 | 18.5→19.3 |
| 22, before the measurement | 0→0 | 25→25 | 480→480 | 18.9→20.0 |

First, 11th or last in the goal's list is the same. Each question names the relevant landing alone, the answer covers it alone, restarts are quiet, the installation is told once, no model runs. With 20000 reports and 40000 landings before, 20 landings, three runs each: 39.7 to 42.2 s→41.1 to 42.6 s, the same calls.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt cmd/main/reconsider_wbtest.mbt`

## Limits and rollback

Of more than 20 relevant ones the oldest wait until a report covers newer ones. A revert that keeps the step: the index stays, unread, and the newest 20 of all are read again.
