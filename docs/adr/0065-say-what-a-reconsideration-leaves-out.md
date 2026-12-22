# Say what a reconsideration leaves out

Extends ADRs 0044, 0055 and 0058. A reconsideration shows the newest three of the changes it rests on and said nothing of the rest. On 0.1.56 four landed after an optimization, a fifth before it: the message and its turn's details were the same whichever of the last two came before. The linked evidence lists both as closed, and may itself leave one out. Whoever took the work over could not tell a whole list from a part of one.

## Decision

1. The question still names three. When it leaves more out it says how many, and that its turn's details name each.
2. Those details, `changes_left_out`, give each one's issue, its checkout with it, and whole commit. With none left out there is neither count nor field.
3. They are kept with the question as it is chosen and with the turn as it is delivered: read with no tracker, whatever room linked evidence had.
4. Being listed verifies nothing and shows nothing in the sense of ADR 0055: a change left out keeps its first question, asked once a report leaves it room. It wakes no one. The details say that a report naming a change counts it as checked.

## Considered options

Naming all in the question makes a message of up to twenty. Marking the linked evidence by eligibility loses what its room leaves out. Finding the issues again by commit at delivery may name another issue of the same commit than the question counted.

## Measured

`scripts/left-out-bench.sh BINARY tests/standins PREDATING`: five issues closed, those of PREDATING before the optimization. Released 0.1.56→this change, one run each, all at once; question by its text's digest:

| before it | question | says | details name | s |
|---|---|---|---|---|
| 103, 104 | 8402bf7e→8402bf7e | nothing | nothing | 23.1→23.5 |
| 104 | 8402bf7e→16ec0575 | →1 more | →103 | 24.0→22.7 |
| 103 | 8402bf7e→16ec0575 | →1 more | →104 | 24.8→23.8 |
| none | 8402bf7e→6119cf2f | →2 more | →103, 104 | 23.0→23.7 |

Every run asked one question, told the installation once, made 39 Rex and 203 tracker calls and started no model.

## Reproducer

`moon test --target native cmd/main/reconsider_wbtest.mbt` fails without this change.

## Limits and rollback

A question an older build chose and has not delivered says nothing of the rest. A revert reads the same stores and ignores what was kept.
