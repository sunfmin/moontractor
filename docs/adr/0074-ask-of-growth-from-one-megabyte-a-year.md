# Ask of a history's growth only from one megabyte a year

Amends ADR 0027. A mandate's own history, projected over a year, grounded a question at any size, and every grounded question goes before a reconsideration (ADR 0044). On 0.1.62, with three of 21 landings still to check, the runner asked whether reads stay fast with “about 0 MB” a year, and the check came a pace of 6 hours later.

## Decision

1. The growth question is asked only of a projection of at least 1048576 bytes a year, the first whole MB it shows.
2. Below it nothing is told and no turn is spent: whatever else is eligible, a reconsideration among it, takes that same selection.
3. Unchanged: ten rows over an hour, UTF-8 bytes, a band told once, the order, the pace, and measured anomalies, which go first.

## Considered options

Showing smaller units makes the sentence true, but still spends the turn and defers the check. Ranking growth after a reconsideration changes the order for large projections too, which are worth asking about.

## Measured

`scripts/forecast-bench.sh BINARY tests/standins BYTES SPAN 10 21 [TOLD]`: 21 landings, 18 answered in six batches of three, then a history of 10 rows. 94e1f84→this change, one run each, five at once; the simulated hours at which each question was due, and typed:

| bytes over s, band told | growth | last three checked | Rex | tracker |
|---|---|---|---|---|
| 8537 over 1800000 | 6 (0 MB)→none | 12→6 | 16→13 | 276→253 |
| the same, 2^18 | none→none | 6→6 | 13→13 | 253→253 |
| 131071 over 3942000 | 6 (0 MB), 12 (1 MB)→12 (1 MB) | 18→6 | 19→16 | 299→276 |
| 131072 over 3942000 | 6 (1 MB)→the same | 12→12 | 16→16 | 276→276 |
| 1310720 over 3942000 | 6 (10 MB)→the same | 12→12 | 16→16 | 276→276 |
| the same, 2^24 | none→none | 6→6 | 13→13 | 253→253 |

Every run asked of the last three once, told the installation once, repeated nothing after restarts, wrote nothing to the tracker and started no model.

## Reproducer

`moon test --target native service/backlog_wbtest.mbt`

## Limits and rollback

A projection just under the floor may pass it with the next answer, and is asked about then. A question an older build chose and has not delivered is still told once. Dropping the floor asks as before; nothing is stored.
