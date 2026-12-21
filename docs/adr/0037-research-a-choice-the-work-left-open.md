# Research a product choice the work left open

Extends ADR 0029. Proactive research rested on an open problem or measured work alone. Installed 0.1.37, every criterion verified, problems resolved, earlier questions tried and the last work 0.032110 s, chose nothing at +7 h, +24 h or +7 d. A tested handoff that leaves open how to show resumability asked nothing.

## Decision

A turn's report may name `choice`: decide, options, criterion (its number) and evidence (the work that exposed it); `chosen`, the option taken, settles it. The latest since the last steer counts. With two distinct options, evidence and a criterion of this mandate, it grounds one research question: how comparable products handle the choice, why and at what cost, and what transfers. It names the decision a result could change.

A wish (fewer than two options), another criterion, no evidence or a settled choice asks nothing. No model, no market scan, no vendor list (ADR 0010). It is a grounded question, ordinary benefit, 30 minutes after the last turn (ADR 0032), after a measured anomaly and the queued backlog; its thread, conclusion, access and checks are ADR 0029's. The same evidence never asks again, across restarts; new evidence reopens it once.

## Considered options

A periodic market scan, or a generic trend search, could not say what decision here a finding would change.

## Measured

`scripts/choice-bench.sh BINARY tests/standins CASE [RESEARCH]`: 24 simulated hours, a pass every 5 minutes, each a process of its own, research public unless named. Installed 0.1.37 against this change, release builds:

| case | messages | choice questions | searches, reads: first 12 h; after | conclusions | Rex, factorium calls | prompt bytes | growth, bytes | wall ms |
|---|---|---|---|---|---|---|---|---|
| choice | 1; 2 | 0; 1 | 0; 1, 2; 0, 0 | 0; 1 | 288, 576; 294, 578 | 440; 1427 | 32768; 73728 | 22306; 29808 |
| choice, local | 1; 2 | 0; 1 | 0; 0 | 0; 1 | 288, 576; 294, 578 | 440; 1374 | 32768; 73728 | 26599; 27229 |
| wish, settled, none | 1; 1 | 0; 0 | 0; 0 | 0; 0 | 288, 576 both | 440; 459 | 32768 to 36864; 45056 | 24904 to 36749; 25425 to 26948 |

No report refused, no model started by the runner. Extra calls and bytes are the research turn's own; wall time is the host's noise. No live conversation was measured.

## Reproducer

`moon test --target native cmd/main/choice_wbtest.mbt` fails at 0f51ec4.

## Rollback

A revert: reports keep `choice`, which a build from before ignores; conclusions stay.
