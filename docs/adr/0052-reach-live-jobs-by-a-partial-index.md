# Reach the live jobs by a partial index, however many have ended

A runner claims each job in one transaction that finds the job to take and counts those running, and its active version is checked by the jobs of `runner start` and `runner once` queued or running. On 0.1.46 each of these reads scanned every row of `jobs`, the done, canceled and failed kept whole among them. A busy runner paid for its whole history on each short job it took.

## Decision

1. `jobs.tables` makes the index `jobs_live` on `jobs(id)`, partial on `live`, `status IN ('queued', 'running')`: the stored statuses of a job queued, running or lost. It runs on every open, so a store made before it has it from its next open. Nothing migrates and nothing is rewritten.
2. The claim's two reads and `active` add `live` to their terms, the same string, as SQLite uses a partial index only for a query whose terms include the index's own. `seen` still decides lost from the lease; one claim is still one transaction.
3. History is kept whole. `jobs/jobs_wbtest.mbt` holds each read's plan, `SCAN jobs USING INDEX jobs_live`, and the claims behind 10000 ended jobs.

## Considered options

Moving ended jobs to a table of their own bounds the reads too, but gives a job two homes and every reader of history a union. An index on `status` alone leaves the count and the candidate to filter by `seen` row by row all the same, and serves no other read.

## Measured

SQLite's VM steps of the candidate, the count and `active`, one job queued and one running, in sqlite3 3.54: 62/44/27 with no ended jobs and 80062/50044/70027 with 10000 before; 65/47/21 at both after.

`scripts/claim-bench.sh BINARY tests/standins 1 37 0 ENDED`, release builds 265ee00 and this change, 11 interleaved runs a case, medians, CPU user+sys with children's:

| case | ran, runners | Rex | messages | wall s | CPU s |
|---|---|---|---|---|---|
| 0 ended | 37, 1→37, 1 | 41→41 | 1→1 | 1.28→1.27 | 1.03→1.05 |
| 10000 ended | 37, 1→37, 1 | 41→41 | 1→1 | 1.40→1.22 | 1.05→1.02 |
| 10000, first open by this change (`MAKER`) | 37, 1 | 41 | 1 | 1.24 | 1.03 |

The runners and stand-ins it starts dominate its CPU: no pair differs at p < 0.3 (rank-sum). The reads alone, 37 rounds in one sqlite3 behind 10000 ended jobs, took 0.07 to 0.16 s wall and 0.05 to 0.06 s CPU before, 0.01 s or less after, in 5 runs each.

## Rollback

A revert leaves `jobs_live` in the store, unused and harmless; `DROP INDEX jobs_live` takes it away.
