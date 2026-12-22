# Find the job to claim without sorting those that wait

Amends ADR 0052, whose index keeps ended jobs out of a claim's reads. The read that finds the job to take ordered every queued job by whether it was the one named, so each claim sorted the whole queue inside its write transaction.

## Decision

1. A claim that names a job reads that job by its primary key. When it is not queued or lost, or no job is named, the claim takes the oldest that is, the first `jobs_live` reaches. Neither read sorts.
2. Both reads are one rule, `eligible`, with a term of their own.
3. Unchanged: the count of those running, which still reads every live job; the caps; the lease; the one write transaction, run again whole after the cores are read.

## Considered options

One statement joining both reads by `UNION ALL` saves a call, but its order is SQLite's to choose unless sorted. An index on the status seen cannot be made: a lease is lost by the clock.

## Measured

SQLite's VM steps of the read behind one job running and 10000 queued, sqlite3 3.54: 170051→22 for the last by name, 170048→52 for the oldest.

37 claims, the last by name and then the oldest 36, old and new in one release build, 15 alternating pairs a case, behind 1000 ended jobs and one running; medians, the claims alone:

| queued, `jobs_max` | wall ms | lower in | CPU ms | lower in |
|---|---|---|---|---|
| 37, 0 | 25→17 | 6 of 15 | 6.8→6.1 | 6 of 15 |
| 37, 2 | 22→20 | 10 of 15 | 7.7→7.2 | 12 of 15 |
| 10000, 0 | 173→112 | 15 of 15 | 102→44 | 15 of 15 |
| 10000, 2 | 131→86 | 12 of 15 | 54→26 | 15 of 15 |

The whole `job run` of those 37, by the reproducer, 11 alternating pairs a case, the four cases side by side on a busy host (load 22 to 27 on 18 cores):

| queued, `jobs_max` | wall s | lower in | CPU s | lower in |
|---|---|---|---|---|
| 37, 0 | 1.80→1.96 | 4 of 11 | 1.25→1.24 | 4 of 11 |
| 37, 2 | 1.83→2.02 | 6 of 11 | 1.25→1.24 | 4 of 11 |
| 10000, 0 | 2.97→2.54 | 6 of 11 | 1.89→1.81 | 9 of 11 |
| 10000, 2 | 2.94→2.60 | 6 of 11 | 1.86→1.80 | 9 of 11 |

Every run, old and new: the same order, 37 done by one runner, 41 Rex calls, 1 message, and the other 9963 untouched.

## Limits

The wall of a whole run is the host's more than the claim's: its pairs are split in every case, and with 37 queued its median rose. No gain is shown there.

## Reproducer

`scripts/claim-bench.sh BINARY tests/standins 1 37 LIMIT 1000 WAITING`, `WAITING` 0 or 9963.

## Rollback

A revert sorts again; the store is the same.
