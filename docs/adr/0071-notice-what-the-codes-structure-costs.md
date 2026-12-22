# Notice what the code's structure costs, in the work at hand

Extends ADRs 0027, 0056 and 0057. The owner wants maintainability work found before a failure, with fewer interruptions. An observation about the code left as an ordinary lead was asked alone 30 minutes later, and competed with product questions. They decided to put it "on the existing origin's work and use backlog selection to control interruptions".

## Decision

1. Every turn of a proactive mandate is told, beside its other rules, to notice a change that edits one rule in several places, or behaviour hard to test through its interface, in the code its step touches. An origin bound before reads it on its next turn.
2. A finding is a lead of kind architecture. Without its problem, cost, evidence and check it is dropped.
3. Such a lead ranks after every other question, and is the first to go from a full backlog.
4. An ordinary one goes only with a turn that works on its problem. A high one is asked alone too, once, when nothing else is queued or grounded, at the usual pace, never in a busy block.
5. The same evidence reworded or counted again brings none back.
6. The kind asks for no extra step: a follow-up is filed as any other write (ADR 0081), once.

## Enforced or guidance

The runner enforces 2 to 6. Guidance the agent is trusted with: staying in the entrusted feature and its dependencies, churn and size as no finding, rejecting a cosmetic move, plain words, no diagram unasked, and the owner's decision before a compatibility change, a data migration or a broad refactor.

## Considered options

Recurring scans of the project to seed the queue need a second scheduler and interrupt for places, not costs. A quota of architecture turns takes them from other questions.

## Measured

`scripts/architecture-bench.sh BINARY tests/standins CASE`: one lead, 12 simulated hours, release builds, 8115e42→this change, one run each, six at once.

| case | messages | rule named | Rex | CPU, s |
|---|---|---|---|---|
| ordinary, related step | 3→3 | 1→1 | 93→93 | 2.63→2.62 |
| ordinary, idle | 3→2 | 1→0 | 93→87 | 2.60→2.56 |
| high, idle | 3→3 | 1→1 | 93→93 | 2.63→2.64 |
| high, reworded each answer | 4→3 | 2→1 | 99→93 | 2.67→2.64 |
| high, fresh evidence | 4→4 | 2→2 | 99→99 | 2.70→2.70 |
| no evidence or check | 3→2 | 1→0 | 93→87 | 2.68→2.61 |

Beside an ordinary question the high lead went first; now second. No model or tracker call; the installation was told once.

## Limits

Whether two wordings are the same evidence is judged by shared words: a new fact in nearly the old words is missed until more is said.

## Reproducer

`moon test --target native service/architecture_wbtest.mbt cmd/main/architecture_wbtest.mbt`

## Rollback

`runner explore ID --policy evidence` for one mandate. A revert must keep the store's step; leads kept then go as ordinary ones, and no mandate, evidence or wait changes.
