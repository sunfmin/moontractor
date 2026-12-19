# Explore while a check waits, and review only a repair that fails twice

On installed 0.1.14 an ongoing validation mandate waited over four hours on one cross-client check, its source landed, with no turn for any other direction. An untimed wait gave no delivery in two days. Two unchanged timed reports of different investigations scheduled a review.

## Decision

Enable turns exploring on for an ongoing mandate enrolled for the first time. Every enrollment from before, finite, time-boxed and notify-only work stay as they were. `runner explore ID` turns it on, due now; `--off` keeps evidence, waits, problems, origin, grant and limits.

Code decides, with no model (ADR 0010). A wait keeps its source and await across other turns, until a turn woken for that check names its wait again; new evidence comes first, once. Ready work runs now. Time alone starts no exploration: a report names `lead`, a question not yet tried, what and why, explored 900 s later, then 1800 and 3600 s after explorations that found nothing, hourly after.

A lead runs once, and waits while its block is busy. An installation seen while a turn awaits its answer keeps its wake; the next turn tells it once.

Progress resets it to 900: criterion evidence changed, a round finished, a problem new or verified resolved. Wording, reads, churn and polls are none. Timers, not-before, pause, limits, an unbound origin and closure hold.

A report may name `problem`, with `failed` or `resolved:true`; the store keeps each one's last fact and failures in a row. Explorations that find nothing and failures of different problems start no review. A second failed attempt in a row at one problem starts one review (ADR 0015). That review waits for the timer its report asks for: a not-before holds it against evidence, a fallback check yields to evidence. If its experiment moves nothing, the problem waits for new evidence and exploration goes on.

Turned on by the owner, an exploration says where to look, in the owner's language; a lead's, only the lead. Neither repeats the last result. Grants are unchanged (ADR 0007).

## Measured

`scripts/explore-bench.sh BINARY STANDINS`, simulated: 4 hours, a pass each 5 minutes, client B at 3 hours. Three runs each, identical counts:

| | 0.1.14 (90572e6) | this change |
|---|---|---|
| opted in | refused | yes |
| messages, bytes | 2, 813 | 12, 6083 |
| first turn after the wait | 10800 s | 900 s |
| late evidence latency | 0 s | 0 s |
| reviews, prompt bytes | 0, 0 | 1, 2390 |
| model starts | 2 | 13 |
| other engines started | 0 | 0 |
| criteria evidenced | 1 | 2, a problem resolved, one kept |
| wall seconds | 3 to 5 | 4 to 5 |

No live conversation was measured.

0.1.19 typed 5 explorations in 4 simulated hours into busy and idle blocks, and erased an awaited installation; now none.

## Reproducer

`moon test --target native cmd/main/explore_wbtest.mbt` fails at 90572e6, which has no `runner explore`. `cmd/main/lead_wbtest.mbt` fails at 9897b33.

## Rollback

`runner explore ID --off`. A revert keeps the migration (ADR 0014).
