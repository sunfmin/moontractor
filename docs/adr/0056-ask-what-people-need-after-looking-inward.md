# Ask what people need after looking inward

Amends ADRs 0027, 0032 and 0038. Only a mandate first enrolled since ADR 0027 was proactive, and any queued engineering lead went before a product question. The owner had to ask again and again whether work was followed. They decided: "All projects inherit this policy, with existing explicit restrictions respected."

## Decision

1. Every ongoing validation mandate inherits proactive, new or upgraded. The store keeps whose choice a policy is: inherited, the owner's, or unexplained. The owner's outlives enabling again and disabling, with its research access. `explore_rule` in status names the rule.
2. The upgrade reads the log of changes once. A policy named there is the owner's. A bare `runner explore`, or a log pruned past the mandate's creation, leaves a restriction unexplained: kept, with how to lift it.
3. Finite, time-boxed and notify-only work explores nothing of its own, as before; steered to ongoing it inherits.
4. A report names a need as a lead of kind product: why, what it decides, evidence, a criterion, and `times`, two or more. Once is no need, as in ADR 0041. No failure and no options are asked. It is researched as ADR 0029 says, under the same access, privacy checks, experiment and grant.
5. After two technical explorations in a row, answered, a proactive mandate's next question is one about the product: such a lead, handoff friction, or a choice left open. With none, the order stands. The row is read from the mandate's own attempts, so nothing counts it twice or across projects.
6. A measured anomaly goes first, then a high question on an open problem whose last attempt failed. Evidence wakes, reviews, holds, pacing and the slowdown to 6 hours are unchanged. `chosen_because` in the turn's details says why.

## Considered options

A pilot, or existing proactive mandates only, leaves projects to set up by hand. Counting status reads would make a read write; the agent, whom the owner asks, reports it instead. A stored counter could disagree with the attempts.

## Measured

`scripts/product-bench.sh BINARY tests/standins CASE`: 12 simulated hours, a pass every 5 minutes, two unrelated mandates enabled with no flag, engineering leads that never run out, a tool awaited until 8:00. Release builds, 15c57c5→this change, all four at once:

| case | messages: app, lib | asks of the need, first at message | wait told after | Rex | wall, s | CPU, s |
|---|---|---|---|---|---|---|
| need | 81, 1→80, 1 | 0→1, none→4 | 0 s→0 s | 868→861 | 35.6→35.6 | 6.2→6.2 |
| none | 81, 1→81, 1 | 0→0 | 0 s→0 s | 868→868 | 35.6→35.6 | 6.2→6.2 |

No run started a model or searched. Whether live agents name needs is not measured.

## Reproducer

`moon test --target native cmd/main/product_wbtest.mbt`.

## Rollback

`runner explore ID --policy evidence` for one mandate. A revert restores the order; the migration's policies, choices and history stay (ADR 0014).
