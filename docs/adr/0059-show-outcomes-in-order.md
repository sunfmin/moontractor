# Show outcomes in the order they matter

Extends ADRs 0026 and 0033. Status shows plans, attempts, signals and writes. None says whether following a mandate was worth it: a closed issue may never reach the owner, and one turn may settle three leads. The owner decided: "Evaluate verified outcomes and costs in order, surfaced on demand," as "a reliability loss should remain visible even when other measures improve."

## Decision

1. `runner compare ID` also answers `outcomes`: reliability, human time, what was verified, comparable performance, exploration. No score sums them. Issues and comments are activity, last.
2. Each part is a count of a stated whole, with the turns it rests on and none of their text. With nothing to count among, the count is unknown, never 0.
3. A direction, a problem a turn, a lead or research named, counts once, wherever its evidence leaves it: installed and verified, verified but not seen installed, pending, declined, repeated or unknown. Installed needs a turn that an awaited installation the runner saw woke.
4. Evidence that verified something in an earlier turn verifies nothing again: the same reference, or its fact reworded.
5. A faster result is claimed only of five pairs given as timing work, of equal quality on one reference. The verdict `compare` gave before is unchanged.
6. It reads one mandate's rows, when asked. Nothing is stored, sent, scheduled or migrated.

## Considered options

Ranking activity rewards tickets. One weighted score lets speed hide a lost handoff. In `runner status` every read would pay for it. Counters kept as turns end could disagree with the attempts. Asking agents to grade themselves needs a model.

## Measured

`scripts/outcomes-bench.sh BEFORE AFTER`: medians of 21 alternating release runs, 1e35ad9→this change; m03 has 1 or 1,000 finished attempts.

| read, history | wall, ms | CPU, ms | peak, MB |
|---|---|---|---|
| status, short | 4.7→4.8 | 3.7→3.7 | 6.1→6.2 |
| status, long | 13.2→13.5 | 11.4→11.5 | 8.3→8.5 |
| compare, short | 3.5→3.7 | 2.6→2.7 | 4.6→5.1 |
| compare, long | 11.9→23.3 | 9.3→20.4 | 10.0→10.5 |

Status answers the same number of bytes. No read changed the store or called another program. `scripts/combine-bench.sh BINARY tests/standins step`: 3 messages, 93 Rex calls, no model started, the awaited tool told once, either build.

## Limits

CPU, memory and tokens stay unknown: reports give them only in prose. A reference that names a tool, not a run, understates what was verified. An improvement checked a turn after its installation's own turn is not seen installed. What the owner asks in the conversation is not seen.

## Reproducer

`moon test --target native service/outcomes_wbtest.mbt cmd/main/outcomes_wbtest.mbt`.

## Rollback

A revert removes the readout; evidence, schedules and grants are untouched.
