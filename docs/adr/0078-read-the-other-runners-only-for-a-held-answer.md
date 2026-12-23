# Read the other runners only for a held answer

Amends ADR 0024, whose release of held answers ran with every stamp. A runner recording its build (ADR 0019) listed every runner job queued or running, and read each one's build, inside its write transaction, though no answer was held.

## Decision

1. A stamp asks first whether any answer is held, by the index on `outcome`. With none held it reads no other job.
2. With one held, the running jobs alone are listed, by the read itself: no build of a queued or lost job is read. `runner answer` names the builds behind by the same read. Status names in `upgrade` exactly the jobs it lists as running another build or an unknown one, from one read of each job, though a lease expires meanwhile. Each of these reads judges the leases of `runner start` and `runner once` at one time: two of the same deadline are both running or both lost.
3. Status judges the runner of each unfinished external attempt at the time it judges its jobs: `external` while that runner's lease holds then, else `uncertain`. A write, a recovery and a takeover ask the clock afresh.
4. Unchanged: ownership, the record and the release are one write transaction; a lost job holds nothing back; a running job whose build is unknown does; and what status prints.

## Considered options

Releasing in a transaction of its own shortens the stamp too, but an older runner could start between the two. An index on the running jobs is a migration, for a read made only while an answer is held.

## Measured

37 stamps, old and new body in one release build, timed inside the write transaction, 2 warm pairs then 11 alternating, medians. Held: an older build's runner runs, so the answer stays held. The old reads were counted; the new follow from the jobs running, two a stamp with one held.

| answer, 10000 behind | builds read | wall ms | CPU ms | lower in |
|---|---|---|---|---|
| none held, none | 703→0 | 1.87→0.25 | 1.84→0.25 | 11 of 11 |
| none held, `runner once` | 370703→0 | 486→0.27 | 481→0.27 | 11 of 11 |
| none held, `monitor` | 703→0 | 26.1→0.24 | 26.0→0.24 | 11 of 11 |
| held, none | 740→74 | 1.62→0.78 | 1.62→0.78 | 11 of 11 |
| held, `runner once` | 370740→74 | 496→26.3 | 490→25.8 | 11 of 11 |
| held, `monitor` | 740→74 | 36.9→32.2 | 33.1→29.6 | 7 of 11 |

The whole `job run` of 37, 0.1.64 and this change, 5 alternating pairs on a busy host, CPU s: none behind 0.56→0.58, `runner once` 1.16→0.56 (lower in 5 of 5), `monitor` 0.60→0.56. Wall s: 1.61→1.71, 2.43→1.64 (5 of 5), 1.46→2.16. Every run: 37 done in order by one runner, 41 Rex calls, 1 message, the 10000 untouched.

`LEFT='{"command":"monitor"}' scripts/claim-bench.sh BINARY tests/standins 1 37 0 0 10000`; without `LEFT`, `runner once`.

## Limits

With an answer held, the read still passes over every live job in SQLite. The whole run's wall is the host's more than the stamp's: no gain is shown but behind `runner once`.

## Rollback

A revert reads them all again; the store is the same.
