# Run enrolled mandates under a Tide lease

A recurring review died with its terminal. A detached local job survives that terminal and needs no system scheduler. Installation spends no quota. The owner enrolls trusted work in one store, outside Factorium's queue. Agents work in the conversation that took the mandate (ADR 0015). Executing stored shell text would grant a later report the authority of the operator.

## Recovery

Reserve the slot under the writer lock. Recheck lease and revision before charging a call and committing evidence. A lost probe can be repeated. An uncertain external call is never retried automatically. A lost response can hide an effect: a queue call that does not say it queued is held uncertain.

## Capacity and wakeups

One turn at a time per conversation. The runner reads no capacity and probes no engine: the conversation's agent spends its own quota (ADR 0015).

A count of turns is the owner's choice (ADR 0009); a reviewer's lifetime bounds a hang (ADR 0015). Check the lease and direction twice a second in flight. While idle, check the cursor and due time every two seconds beside Tide's heartbeat. A cursor read avoids rescanning history or launching a model.

Score three per priority level, two for verification, unblocking or review, one for ordinary work and one per two turns waited. Break ties by earliest deadline then ID. Keep the last six requests and three results in the prompt. Status shows twenty attempts plus open ones.

Ongoing checks start a minute apart and double after stalls up to 64 minutes. A timer from one second to a day survives an unchanged observation. Honor the first stalled wake exactly. From the second consecutive stall, schedule evidence review at the later of the requested wake and the same exponential backoff. This bounds retries without waking early. Untimed finite waits need a signal.

An agent’s reported failure withdraws evidence for the named check. Keep the failure for review and require a successful recheck. A manual report withdraws a check only when it names it (ADR 0006).

## Measurement

Run `moon test --target native cmd/main/runner_wbtest.mbt cmd/main/followup_wbtest.mbt cmd/main/failed_check_wbtest.mbt`. For idle cost compare job, event and attempt counts in `moontractor db export` and runner CPU time with `ps -p PID -o time=` before and after twelve seconds.

Alternate the binaries on identical stores. Compare briefs. Use `pstack-cli bench compare --runs -` on the samples. Require five pairs and disjoint ranges to claim a speedup. A different workload or changed quality invalidates the series. The reference identifies the workload.
