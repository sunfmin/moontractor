# Ask for the follow-up a result leaves, in the same turn

Extends ADRs 0020 and 0027. On 0.1.37 one ongoing mandate's last 26 sampled answers since 0.1.22 named no lead, its 17 backlog questions all tried. The only word on leads was an optional clause in a long rule of the details. Replayed, a concrete question put in next alone started no exploration in 24 hours; the same as a high lead ran once after 900 s, ordinary after 1800 s. The queue works; the origin was not asked.

## Decision

1. An exploring mandate's report instruction, beside the command that sends the report, says on every turn how to leave the one follow-up its result leaves open: leads, with question, why, the evidence in this result, value and cost, queued apart from next. None is fine.
2. Its typed update, unless an exploration, ends by pointing to that in one sentence. A lead's or question's update still says only itself (ADR 0020).
3. A report without leads is as complete: it asks no correction and starts no turn. Next is never read as a question. A rewording merges (ADR 0027). Pacing, busy deferral, off, awaits and the installation's one wake hold (ADRs 0015, 0032). No call asks for ideas; no session is started.

Both are made per turn, so an origin bound before the upgrade reads them on its next turn: no rebind, no migration.

## Considered options

A later turn to brainstorm costs a call when there is nothing to ask, and the result is no longer in hand. The whole ask in every typed update costs over 300 bytes a turn and ends a lead's brevity.

## Measured

`scripts/followup-bench.sh BINARY tests/standins ANSWERS`, 24 simulated hours, evidence-only, release builds of 0f51ec4 and this change run from paths of one length; three runs each, the same counts:

| answers | messages | pointing to a follow-up | leads queued, run | install told | typed bytes | details bytes | Rex calls |
|---|---|---|---|---|---|---|---|
| none | 3; 3 | 0; 3 | 0, 0; 0, 0 | 1; 1 | 1496; 1766 | 23411; 24422 | 117; 117 |
| lead | 4; 4 | 0; 3 | 1, 1; 1, 1 | 1; 1 | 1909; 2182 | 31254; 32606 | 123; 123 |

The answers are scripted: none is what the origin on 0.1.37 sent, lead the report this change asks for, resting on the 14 fallback calls the turn measured while tool 1.1.0 was awaited. No live agent ran, so whether origins now leave leads is not measured here.

## Reproducer

`moon test --target native cmd/main/follow_wbtest.mbt` fails at 0f51ec4.

## Rollback

A revert: the store is unchanged, and answers and the backlog stay readable.
