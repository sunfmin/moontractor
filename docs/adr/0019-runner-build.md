# Name the build that drives each runner job

An installed upgrade leaves a watching runner on its old build. On this host `moontractor --version` printed 0.1.13 while `lsof -d txt` showed the runner's process on `Cellar/moontractor/0.1.11`, and `runner status` named no build. A wake from the old build could pass for one from the new delivery path (ADR 0018).

## Decision

Each runner job's process records its own stamped version, as it begins to drive the job, in `runner_builds`; a job resumed by another build is that build's. Status shows `build`, the answering binary's version, and each job's `build`, null when a build from before recorded none. When a running job's build is not the answering binary's, `upgrade` names both and the fix: `runner stop`, then `runner start`.

Detection is local, reads no PATH and calls no agent. Nothing is canceled or restarted for it: the owner restarts. `installed:` awaits still run the program on PATH (ADR 0014). A turn delivered before the restart stays delivered and is never typed again (ADR 0018).

## Measured

Three release builds in a temporary Cellar, behind a symlinked `bin/moontractor` relinked while the runner watched, with the stand-ins of `tests/standins`:

| | 0.1.13 to 0.1.14 | 0.1.11 (base 411ca5b) to 0.1.14 |
|---|---|---|
| job's build, read by 0.1.14 | 0.1.13, upgrade named | null, upgrade named |
| read by the running build | 0.1.13, no upgrade | refused: store newer |
| stop to new build recorded | 1.82 s | 1.91 s |
| answer applied by new runner | 2.03 s | 1.99 s |
| typed, applied, second answer | 1, 1, refused (exit 20) | 1, 1, refused (exit 20) |

`lsof` named the old Cellar before the restart and the new one after. Status took 12 to 14 ms. Engines started: 0.

## Reproducer

`moon test --target native cmd/main/origin_wbtest.mbt -F 'status names*'`, which fails at 411ca5b: status has no `build`.
