# Ask nothing more of calls a slowdown was told of

Extends ADRs 0026 and 0027. A slowdown is a measured lead, told once. When it ended, its samples stayed in the window of ten the slow-operation question reads, and their median was still slow: after 3 fast calls and no new slowdown, the origin was asked about the same calls again.

## Decision

1. Once a slowdown that was told ends, the calls it was told of ground no slow-operation question. Only the 3 that ended it and those after are evidence, 5 or more as ever.
2. Its samples stay, in status too: the row's `observed` counts, as `since_told`, how many of the newest came since. Nothing migrates, and no threshold or cadence changes.
3. A slowdown that ends before it is told covers nothing. Nor does one kept as told because another open episode names its operation: nobody was told of it, and `observed` says `folded`.
4. Each operation and answer size counts its own.

## Considered options

Emptying the window as it ends loses the diagnostic. Withholding the question for a time hides later slow calls. Keeping the slowdown as a told question under the same key silences new evidence of the same size.

Leaving out the 3 calls that ended it lets a relapse's first four slow calls be asked about just before the fifth tells it.

## Measured

`scripts/recover-bench.sh BINARY tests/standins CALLS`: a pass each 600 simulated seconds, each its own process, 1 a pass whose Rex calls take 0.65 s more. Release builds of 94e1f84 and this change, seven at once on a loaded host:

| slow passes | slowdowns told | slow-operation questions | Rex calls |
|---|---|---|---|
| none | 0 | 0 | 33 |
| 5 | 1 | 0 | 35 |
| 6 | 1 | 1→0 | 37→35 |
| 14 | 1 | 1→0 | 37→35 |
| 16, to the end | 1 | 0 | 35 |
| 1110111 | 0 | 1 | 35 |
| 6, 5 fast, 5 | 2 | 1→0 | 39→37 |

Every run told the installation once, its wait kept until then, made 24 tool probes and started no model. Wall time, 7 to 19 s, does not differ beyond noise.

## Rollback

A revert ignores both fields, and asks again after a recovery. A slowdown an earlier build kept as told for another, still open at the upgrade, is taken as told: at most ten calls are not asked about.
