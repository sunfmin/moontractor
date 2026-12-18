# Run enrolled mandates under a Tide lease

A recurring review died with its terminal. A detached local job survives that terminal and needs no system scheduler. Installation spends no quota. The owner enrolls trusted work in one store, outside Factorium's queue. Fresh agents reason and validate read-only. Executing stored shell text would grant a later report the authority of the operator.

## Recovery

A pass reserves the shared slot under the writer lock. It checks the lease and revision again before charging a call and before committing evidence. A lost probe can be repeated. An uncertain external call is never retried automatically. Repeating a call after losing its response could duplicate an effect. A PID aids inspection but cannot prove what happened. A report needs both a successful terminal event for its engine and exit zero.

## Capacity and wakeups

One concurrent call per store limits how far actual usage can outrun readings. At 80 percent used we reserve the remaining fifth for interactive sessions. Absent or exhausted readings defer probes for five minutes. Two ten-second probes normally suffice. Refreshing old Codex readings can take two more. Use `stablehand pick --engine codex --engine claude-code --stop-percent 80` and `stablehand status` to inspect availability.

The default eight calls allow two failures, review, experiment and four further steps. Two minutes per call by default and a fifteen-minute ceiling bound hangs. Check the lease and direction twice a second in flight. While idle, check the cursor and due time every two seconds beside Tide's heartbeat. A cursor read avoids rescanning history or launching a model.

Three points per priority level outrank two for verification, unblocking or review and one for ordinary work. A point per two turns waited prevents starvation. The earliest deadline breaks a tie before mandate ID. Ongoing checks start a minute apart and double after fruitless attempts up to 64 minutes. A timer from one second to a day survives an unchanged observation. Honor the first stalled wake exactly. From the second consecutive stall, schedule evidence review at the later of the requested wake and the same exponential backoff. This avoids rapid retries without reading a sample before it is ready. A finite wait without a timer still needs an external signal. Keep the last six requests and three results in the prompt to bound repeated input. Status shows twenty attempts plus open ones.

## Measurement

Run `moon test --target native cmd/main/runner_wbtest.mbt cmd/main/followup_wbtest.mbt` with the simulated clock and controlled programs. For idle cost compare job, event and attempt counts in `moontractor db export` and runner CPU time with `ps -p PID -o time=` before and after twelve seconds.

Alternate the binaries on identical stores. Check returned briefs for equality. Use `pstack-cli bench compare --runs -` on the samples. Its five-pair minimum and disjoint ranges avoid calling an overlapping result a speedup. A different workload or changed quality invalidates the series. The benchmark reference identifies one fixed unit of work.
