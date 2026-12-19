# A held answer makes the runner take up the installed build

Extends ADR 0019 and ADR 0024, which left the upgrade to the owner. Moon Tractor is cut and installed several times a day, and each time a mandate's answer sat `held` until someone noticed and ran `runner stop`, then `runner start`: on mandate tide-xcode-taste three times in two days (0.1.21 driving with 0.1.22 installed; job 32 on 0.1.28 with 0.1.29; job 33 on 0.1.29 with 0.1.31, turn 15965).

## Decision

A watching runner that sees an answer held asks the binary it was started as (`argv[0]`, the same path that spawns a job's runner) for its `--version`. When that build is not the one recorded as driving its job, it hands the job over: queued again, the installed binary spawned on it as `job run`, and this process ends without finishing it or taking another job. The new process records its build (ADR 0019), and with no other build running applies each held answer once (ADR 0024). The job keeps its id; no turn is typed again.

Nothing is asked of a runner with no answer held: until then its deliveries stay the old build's, as before. A held answer the installed build drives already (another runner's build holds it) is left, so no runner restarts in a loop. A runner from before this change still needs the owner's stop and start, which `runner answer` and status still name.

## Reproducer

`moon test --target native cmd/main/handover_wbtest.mbt`: an answer given while the job's recorded build is 0.1.19 is applied, the same job then recorded as this build, with no stop or start; and `moon test --target native -p jobs -F '*handed over*'`.

## Limits and rollback

The check spawns `<binary> --version` once per loop turn while an answer is held. A revert takes the owner's restart back.
