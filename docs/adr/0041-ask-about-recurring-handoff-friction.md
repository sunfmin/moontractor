# Ask about recurring handoff friction

Extends ADR 0027. Refused reports grounded a question; `interventions` counts every manual write. Neither shows the owner repeatedly took an avoidable step: work succeeded while a person helped each handoff along. Installed 0.1.37 also said the origin awaits "the owner: nothing it follows can end this wait" while `wakes_on` named its goal, which did wake it. ADR 0045 narrows what counts as a correction.

## Decision

Handoff friction is an extra step the owner took by hand, attributable to the handoff, since the last steer: a turn given up with `runner resolve`, of the last 20; a check the agent's accepted report attested, withdrawn by hand, of the last 50 kept writes (ADR 0045). Twice grounds one question each, naming the step, its count, its cost and the before/after comparison of steps a simpler flow is tested by. Once is a mistake.

A steer, pause or other direction change, the owner's own follow-up, a status read, an automatic recovery (interrupted, superseded, undelivered) and other mandates count nothing. A refusal keeps its own question. The count's power of two is its evidence: a third asks nothing, a fourth again. No text of either is read or kept, no model polled.

The questions are grounded ones (ADR 0027): proactive only, ordinary benefit, low cost, 30 minutes after the last turn, after a measured anomaly and the queued backlog, and a wait the owner reports explores nothing (ADR 0014).

Awaiting the owner beside a followed source, status says the owner, or a material change of that source, ends the wait, as `wakes_on` and the pass do. With no source, the owner alone.

## Measured

`scripts/friction-bench.sh BINARY tests/standins CASE [SIZE]`: 24 simulated hours, a pass every 5 minutes, each a process of its own; large holds 50 unrelated mandates' 20000 rows and 5000 turns, and 2000 stale retries. 3c2c425→this change, release builds; each cell small; large:

| case | owner steps | messages | friction, refusal questions | growth, KB | wall, s |
|---|---|---|---|---|---|
| recovered | 4 | 4→5; 5→6 | 0, 0→1, 0; 0, 0→1, 0 | 48→68; 76→88 | 19→20; 24→18 |
| corrected | 2 | 4→5; 5→6 | 0, 0→1, 0; 0, 0→1, 0 | 48→64; 64→76 | 21→22; 18→20 |
| isolated | 1 | 3→3; 4→4 | 0, 0→0, 0; 0, 0→0, 0 | 56→60; 64→68 | 20→19; 20→19 |
| steered | 2 | 4→4; 5→5 | 0, 0→0, 0; 0, 0→0, 0 | 48→52; 64→68 | 22→26; 18→19 |
| refused | 0 | 7→7; 8→8 | 0, 1→0, 1; 0, 1→0, 1 | 64→68; 72→76 | 20→19; 22→22 |
| off | 2 | 3→3; 3→3 | 0, 0→0, 0; 0, 0→0, 0 | 40→44; 40→44 | 19→24; 19→19 |

Every status read, three after each run, wrote nothing; no model was started by the runner, no report refused but the refused case's two. The extra message, Rex calls and bytes are the friction turn's own; wall time is the host's noise.

## Reproducer

`moon test --target native cmd/main/friction_wbtest.mbt` fails at 3c2c425.

## Rollback

A revert: nothing is stored for it, and a told question stays in the backlog as told.
