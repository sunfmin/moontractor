# Local Factorium is open to every mandate, and a review works as its origin does

Supersedes the grant of ADR 0007, the write counts of ADRs 0008 and 0009 and the read-only review of ADR 0015. The owner wants the authority the project already gives in both conversations. A grant had to be made again after every steer, one write went out a turn, and a reviewer that saw the fault could neither prove nor file it.

## Decision

1. Moon Tractor has no permission of its own for Factorium: no grant, revoke, count or prompt, on creation, enabling, a steer, a restart or an upgrade. Factorium's checks, the project's rules, the person's scope, pause and stop hold as before.
2. An independent review starts only when due, in its own Rex terminal, with the rights the host's Codex configuration gives. No flag narrows or widens them. It may run the experiment, act and file. The origin hears its answer once, what it did included, and stays in charge: a review never finishes a mandate.
3. The agent runs any Factorium command itself. An open, a comment and an answer to a held open may go through its report, several at once, for the duplicate check, the receipt and the follow-up.
4. A write goes to the project's checkout: the one whose repository the origin works in, or an earlier grant named. Another is named, and only from what the mandate follows or its own words. Missing or ambiguous, it is refused with what to name. Issue text names none.
5. A write is sent once. An uncertain one holds back only the same action.
6. An upgrade reads no old grant but for its checkout, keeps grants, waits, receipts and history, sends nothing kept under an ended grant, and tells each conversation once that earlier limits are gone.

## Considered options

Granting by default keeps a permission to lose, count and explain. A workspace-only reviewer cannot reach the tracker's store. Passing a flag that lifts Codex's sandbox would change the host's permissions.

## Measured

`scripts/quiet-bench.sh` and `scripts/launch-bench.sh BINARY STANDINS`, release builds of 0.1.65 and this change side by side, three pairs, the same outcomes:

| | 0.1.65 | this |
|---|---|---|
| commands to set up a write | 1 | 0 |
| Factorium calls, one issue filed | 47 | 47 |
| Rex calls | 31 | 31 |
| messages to the origin | 3 | 3 |
| messages in two idle days | 0 | 0 |
| reviewers for one review | 1 | 1 |
| wall s, filing | 2, 2, 2 | 2, 2, 2 |

## Limits and rollback

No real model ran. A flag given only to the origin's own process is not seen, and an origin of another engine is reviewed under Codex's configuration: where that is narrower, the reviewer files through its answer. Restore the earlier policy in a later release that keeps the migration, receipts and history.

## Reproducer

`moon test --target native cmd/main/open_access_wbtest.mbt`
