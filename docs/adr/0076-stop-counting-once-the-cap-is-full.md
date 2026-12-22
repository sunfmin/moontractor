# Stop counting the running jobs once the cap is full

Amends ADR 0073, which left the count of running jobs reading every live one. A claim refused for want of a slot walked the whole queue inside its write transaction, and held every other writer off meanwhile.

## Decision

1. The claim reads the cap first, then counts the running jobs no further than the cap: the read ends at the job that fills it.
2. With the cap automatic and the cores unread, one may run whatever they are, so the first running job found ends the read and the claim asks for the cores. The claim after them is a whole transaction again: job, config and leases are read anew.
3. Unchanged: which jobs are eligible, the one named else the oldest, and when a lease is past.

## Considered options

A count kept in the store goes stale, as a lease is lost by the clock with no write. An index on the lease is a migration, for a read that is short whenever the running jobs are the oldest, as they mostly are.

## Measured

SQLite's VM steps of the count, sqlite3 shell: one running before 10000 queued 60041→50; before 37 263→50; before none 41→50; one running after 10000 60041→60050; a free slot, one running before 10000, 60041→60051.

37 refusals, old and new claim in one release build, 2 warm pairs then 13 alternating, medians, on a busy host:

| case | wall ms | lower in | CPU ms | lower in |
|---|---|---|---|---|
| 1 running, 10000 queued, cap 1, oldest | 20.1→0.62 | 13 of 13 | 19.7→0.61 | 13 of 13 |
| the same, the last by name | 19.5→0.58 | 13 of 13 | 19.3→0.56 | 13 of 13 |
| the same, automatic cap reached | 41.9→1.24 | 13 of 13 | 40.9→1.19 | 13 of 13 |
| 1 running, 37 queued | 0.57→0.49 | 10 of 13 | 0.56→0.48 | 10 of 13 |
| 1 running, none queued | 0.30→0.30 | 6 of 13 | 0.30→0.30 | 4 of 13 |
| 10000 queued, then 1 running | 20.5→20.4 | 7 of 13 | 20.2→20.0 | 6 of 13 |

A second process's mean wait for the write lock, 150 writes a batch beside a loop of refusals: 6567→556 µs, lower in 13 of 13.

## Limits

A claim that finds a slot free, or its running jobs behind the queue, still reads every live job: no gain there.

## Rollback

A revert counts them all again; the store is the same.
