# Ground elapsed-work questions on measured work alone

Amends ADRs 0027 and 0029. Installed 0.1.26 asked for before and after with no kind of time, and its two questions on a measured time read the last report's pair alone. A cadence moved from 7200 to 900 s, planned, asked to cut 900 s and to research it, twice the work. Reported after measured work of 1.248 s, it hid that work.

## Decision

A report may name its pair's kind of time, `timing`, beside both timings: work (each a complete, measured execution of the same workload), planned (a scheduled interval or wait), simulated (a virtual clock's step) or lag (the delay before a due step was picked up). Another value, or one with no pair, is refused. The turn's rules list the kinds, say a report with several pairs gives the work's, and never to guess one from a value; `mandate report --timing` is the same.

The question to cut a measured time and its research rest on one pair: the last a report gave as work since the last steer. A later pair of another kind hides none; with none they are not asked. Planned, simulated, lag and a pair of no kind, every report from before among them, stay in findings with their kind, readable, never execution time. No value, keyword or quality decides it, and no model (ADR 0010). Measured leads (ADR 0026), the runner's own latency, awaits, pacing and thresholds are unchanged.

## Measured

`scripts/timing-bench.sh BINARY tests/standins CASE`: 6 simulated hours, an ongoing proactive mandate with public research, one criterion verified, the pair on every turn, one tracker comment arriving twice, tool 1.1.0 installed at 4 hours; every pass a process of its own. 137303a against this change, release builds:

| case | messages | cut, research asked | seconds named | Rex calls | wall ms |
|---|---|---|---|---|---|
| planned, simulated, unstated, 7200 to 900 | 5; 3 | 1, 1; 0, 0 | 900; none | 262; 246 | 4988 to 5113; 4803 to 4868 |
| lag, 62 to 1.5 | 5; 3 | 1, 1; 0, 0 | 1.5; none | 262; 246 | 5049; 4865 |
| work, 7200 to 900 | 5; 5 | 1, 1; 1, 1 | 900; 900 | 262; 262 | 5014; 6031 |
| work, 1.205 to 1.248 | 5; 5 | 1, 1; 1, 1 | 1.248; 1.248 | 262; 262 | 5172; 5551 |
| mixed, work then planned | 5; 5 | 1, 1; 1, 1 | 900; 1.248 | 262; 262 | 5043; 4972 |

In every case the comment was told once, the installation once, no report refused, no model started by the runner. Wall time is the host's noise. No live conversation was measured.

## Reproducer

`moon test --target native cmd/main/timing_wbtest.mbt` fails at 137303a.

## Rollback

A revert; reports keep their `timing`, which a build from before ignores.
