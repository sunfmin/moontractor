# Find work wasted below every latency threshold

Extends ADR 0026. Installed 0.1.37 checks a Codex origin's block with one `rex do`. On a Rex without `do`, each watch pass's `do` fails and the watch asks the three calls of 0.1.36 after it: 40 Rex calls in 10 passes, not 30. Each call is fast, a failure is no sample, and nothing was said.

## Decision

The runner keeps a failed call's operation and time apart from its successes, never its arguments or output. It compares the cost of equal work, never a raw rate: high throughput can be healthy. Two more conditions, one row an operation:

| condition | a stage counts against it | opens | ends |
|---|---|---|---|
| fallback | an operation fails, never answers, and later calls of its program do | 10 stages in a row | 3 stages of its program without that |
| costlier | an operation's processes or answer bytes a distinct exact call are at least twice the median of its first 5 stages, and 1 process or 1 KiB more | 5 in a row | 3 under |

A retry that answers, an outage with nothing after it, a planned wait (no call) and more distinct calls of the same size count for none. The episode's question names the operation, its rounds and seconds, its totals (failed calls and ms, or processes or bytes), its useful baseline (the calls that answered instead, or the first median), and what to test. Selection offers it as any measured lead, the costliest first among those opened together, its cost in status.

An episode on an operation another open episode of the mandate names (a repeat, a slowdown) is kept as told. A recurrence after recovery is told once more; later ones are kept, not told. Episodes live in the store, so a restart tells none again.

## Thresholds

MEASURED

## Measured

MEASURED2

## Reproducer

`moon test --target native service/signals_wbtest.mbt` and `cmd/main/signal_wbtest.mbt` fail at 0f51ec4: the controlled trace of 30 against 40 calls, a read growing 400 bytes a stage, and their controls.

## Rollback

`runner explore ID --off` stops every measured lead. A revert keeps the `tally` column (ADR 0014). The Rex fix itself lands apart.
