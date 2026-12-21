# Read the online cores in process, afresh for each claim they decide

Extends moontractor#104. A runner draining a queue beside a job another runner runs, with `jobs_max` 0, decides each claim by half the online cores. On 0.1.43 it learned them by starting `getconf _NPROCESSORS_ONLN` for each: 37 launches for 37 queued jobs, in one process.

## Decision

1. The cores are read in the runner's own process: sysconf(3) `_SC_NPROCESSORS_ONLN`, what getconf answers, through `jobs/cores.c` (`GetActiveProcessorCount` on Windows). No helper is started.
2. They are read afresh for each claim they decide, never kept: a host whose cores go on or off line is followed by the next claim.
3. Unchanged: the claim asks for them only when a job waits, another runs and the config holds 0; half of them, at least one; 2 when the host answers none; a fixed limit decides alone; the claim is one transaction.

## Considered options

Reading them once per runner saves as much but freezes the limit for a drain's whole life. Keeping getconf keeps a launch per claim.

## Measured

`scripts/claim-bench.sh BINARY tests/standins [COMPETITORS [JOBS [LIMIT]]]`: 37 queued `runner once` jobs behind one running under a live lease, one `job run` timed through its exit, no tracing. Release builds, 89adf2e→34d2612, 18 cores online, a busy host; 11 interleaved pairs, medians; CPU is user+sys, children's included.

| case | getconf | Rex | messages | ran, runners | wall s | CPU s |
|---|---|---|---|---|---|---|
| 1 running | 37→0 | 41→41 | 1→1 | 37, 1→37, 1 | 2.26→1.87 | 1.36→1.22 |
| 2 running | 37→0 | 41→41 | 1→1 | 37, 1→37, 1 | one run each | |
| alone | 0→0 | 41→41 | 1→1 | 37, 1→37, 1 | | |
| `jobs_max` 4 | 0→0 | 41→41 | 1→1 | 37, 1→37, 1 | | |
| empty queue | 0→0 | 0→0 | 0→0 | 0→0 | | |

Changing counts, invalid counts, changing limits, expired leases and racing drains: `jobs/jobs_wbtest.mbt`, the cores injected.

## Rollback

A revert starts getconf again for each claim the cores decide.
