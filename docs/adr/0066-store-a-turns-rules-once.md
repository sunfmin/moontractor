# Store each distinct rules text once, and its number in every turn

Extends ADR 0014. A delivered turn's details are kept whole, so that `runner turn` shows offline what the conversation was given. Most of a short turn's details are its rules, the same text turn after turn, and history is never pruned.

## Decision

1. A table `turn_rules` keeps each distinct rules text once, whole. A turn's kept details hold that text's number in the place of the text, written in the transaction that delivers the turn.
2. `runner turn` puts the text back where the number stands: every byte and the order of the fields are as delivered. The text is the kept one, never the one this build, grant or policy would give now.
3. Details from before hold the text itself. They stay as they are, and read as before.
4. No kept text is changed or deleted.

## Considered options

Rewriting older turns at upgrade frees space once, but rewrites the evidence it is meant to preserve. Naming the build that wrote the rules needs that build to read them. Compressing each row still grows with every turn, and hides the details from SQL. Storing the four parts of the rules apart saves a few more kilobytes in all, and must be put together again exactly as each build did.

## Measured

`scripts/rules-bench.sh OLD NEW tests/standins TURNS`, release builds 0.1.57→this change, each pair side by side: two mandates, one with a tracker grant revoked halfway. Kept is pages in use past the store as enabled (63 and 65 pages), the WAL folded in and free pages apart.

| | 82 turns | 202 turns |
|---|---|---|
| kept, bytes | 1073152→466944 | 2674688→1126400 |
| kept a turn, bytes | 13087→5694 | 13241→5576 |
| rules, bytes | 662515→16233 | 1636495→16233 |
| free pages | 2→0 | 2→0 |
| ms a turn, a read | 406, 8→407, 8 | 475, 12→477, 11 |
| messages | 82→82 | 202→202 |
| Rex calls | 743→743 | 1823→1823 |

Outcomes were equal, a wrong conversation's answer was refused by each, and no model started. Every turn's details were equal between the builds but for the paths of binary and store, and equal when read again by a new process. 0.1.57's store, opened by this change, gave each of its turns as delivered, before and after 10 more turns, which added 7357 bytes of rules.

## Limits

The rest of a turn's details, its brief, evidence and how to answer, is still kept whole in each. `db export` gives a turn's number and the texts in `turn_rules`.

## Reproducer

`moon test --target native cmd/main/turn_rules_wbtest.mbt`.

## Rollback

An older build refuses the newer store. A revert must keep the step and the reading of numbers; writing the text whole again is then safe, as both forms are read.
