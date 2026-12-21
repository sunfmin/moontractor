# Ask about recurring handoff friction

Extends ADR 0027. Reports refused among the last 20 turns grounded a question; `interventions` counts every manual write, ordinary ones too. Neither shows the owner repeatedly took an avoidable step, so a runner whose work succeeded asked nothing while a person helped each handoff along. Installed 0.1.37 also said, beside a followed goal, that the origin awaits "the owner: nothing it follows can end this wait" while `wakes_on` named the goal, and a member landing did wake it.

## Decision

Handoff friction is an extra step the owner took by hand, attributable to the handoff, since the last steer: a turn given up with `runner resolve`, of the last 20; a `mandate report` written right after the agent's accepted report, of the last 50 kept writes. Twice grounds one question each, naming the step, its count, its cost and the before/after comparison of steps a simpler flow is tested by. Once is a mistake.

A steer, pause or other direction change, the owner's own follow-up, a status read, an automatic recovery (interrupted, superseded, undelivered) and other mandates count nothing. A report after a refusal is the refusal's, which keeps its own question. The count's power of two is its evidence: a third asks nothing, a fourth again. No text of either is read or kept, no model polled.

The questions are grounded ones (ADR 0027): proactive only, ordinary benefit, low cost, 30 minutes after the last turn, after a measured anomaly and the queued backlog, and a wait the owner reports explores nothing (ADR 0014).

Awaiting the owner beside a followed source, status says the owner, or a material change of that source, ends the wait, as `wakes_on` and the pass do. With no source, the owner alone.

## Measured

`scripts/friction-bench.sh BINARY tests/standins CASE [SIZE]`: 24 simulated hours, a pass every 5 minutes, each a process of its own; large holds 50 unrelated mandates' 20000 rows and 5000 turns, and 2000 stale retries. 3c2c425 against this change, release builds:

| case, size | owner steps | messages | friction, refusal questions | Rex calls | growth, bytes | wall ms |
|---|---|---|---|---|---|---|
| recovered, small | 4 | 4; 5 | 0, 0; 1, 0 | 294; 300 | 49152; 69632 | 20090; 18241 |
| corrected, small | 2 | 4; 5 | 0, 0; 1, 0 | 294; 300 | 49152; 65536 | 17845; 19550 |
| isolated, small | 1 | 3; 3 | 0, 0; 0, 0 | 294; 294 | 57344; 61440 | 19982; 19216 |
| steered, small | 2 | 4; 4 | 0, 0; 0, 0 | 294; 294 | 49152; 53248 | 18346; 20673 |
| refused, small | 2 | 7; 7 | 0, 1; 0, 1 | 300; 300 | 61440; 65536 | 23977; 21751 |
| off, small | 2 | 3; 3 | 0, 0; 0, 0 | 288; 288 | 40960; 45056 | 19859; 19754 |
| recovered, large | 4 | 5; 6 | 0, 0; 1, 0 | 300; 306 | 77824; 90112 | 20922; 28797 |
| corrected, large | 2 | 5; 6 | 0, 0; 1, 0 | 300; 306 | 65536; 77824 | 30104; 24986 |
| isolated, large | 1 | 4; 4 | 0, 0; 0, 0 | 300; 300 | 65536; 69632 | 23572; 26391 |
| steered, large | 2 | 5; 5 | 0, 0; 0, 0 | 300; 300 | 65536; 69632 | 23432; 26785 |
| refused, large | 2 | 8; 8 | 0, 1; 0, 1 | 306; 306 | 77824; 81920 | 30094; 25756 |
| off, large | 2 | 3; 3 | 0, 0; 0, 0 | 288; 288 | 40960; 45056 | 21195; 20631 |

Every status read, three after each run, wrote nothing; no model was started by the runner, no report refused but the refused case's two. The extra message, Rex calls and bytes are the friction turn's own; wall time is the host's noise. No live conversation was measured.

## Reproducer

`moon test --target native cmd/main/friction_wbtest.mbt` fails at 3c2c425.

## Rollback

A revert: nothing is stored for it, and a told question stays in the backlog as told.
