# Read each runner job's build with the job, when status lists them

Extends ADRs 0019 and 0078. Status listed the live runner jobs in two reads, then asked for the build of each job by itself: 10,006 of them cost 10,008 SELECTs.

## Decision

1. Status reads its runner jobs and their builds in two statements, one of `runner start` and one of `runner once`, however many wait. No ended job's build is read.
2. The jobs package keeps the read. `active_with` takes an SQL expression over a job's id and answers its text beside the job, so the package names no table of its caller's, and the caller none of the live jobs' terms.
3. Unchanged: one time judges both lists, and what status prints, its order, its `upgrade` and its held answers. A stamp, `runner answer` and a first handoff read builds as before.

## Considered options

Loading every recorded build in one read grows with the history, which ADR 0052 keeps whole. A join written in the service would repeat the terms `jobs_live` needs. No index is added: a build is found by its table's primary key.

## Measured

`uv run scripts/builds-bench.py BEFORE AFTER 21`: the whole `runner status`, release builds of f9c4a8c and this change, 21 alternating pairs after 2 warm, medians, on a busy host. Ten runner jobs of every state beside those queued, half of these with a build:

| queued, ended | statements finding a build | wall ms | lower in | CPU ms | lower in |
|---|---|---|---|---|---|
| 0, 0 | 8→2 | 5.15→5.03 | 12 | 3.71→3.82 | 10 |
| 37, 0 | 26→2 | 5.03→4.96 | 9 | 3.71→3.78 | 9 |
| 10000, 0 | 5008→2 | 31.2→23.9 | 21 | 29.3→22.1 | 21 |
| 0, 50000 | 8→2 | 4.88→4.84 | 10 | 3.57→3.50 | 9 |
| 37, 50000 | 26→2 | 6.00→5.51 | 14 | 4.25→4.00 | 12 |
| 10000, 50000 | 5008→2 | 44.0→30.6 | 21 | 38.4→26.2 | 21 |

Every answer was the same but for the binary's own version, and no store's dump changed. Short lists show no gain and no loss.

## Rollback

A revert asks for each build again; the store is the same.
