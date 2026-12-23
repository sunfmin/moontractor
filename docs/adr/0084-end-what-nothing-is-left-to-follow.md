# Park a mandate whose agent exited, and end a runner with nothing to follow

The owner wants following to stop once the original conversation is truly gone, and the watching process to end by itself after the last piece of work. On 0.1.66 only a closed block ended an origin (ADR 0013): a block back at its shell stayed bound and was tried every minute, and a runner whose last mandate was stopped or disabled looked for work until stopped by hand.

## Decision

1. An agent has exited only when nothing but its shell is left in its block: the bound host answers, a shell is in front, and `ps` finds no other process on that terminal. This must hold at each look for 60 s; looks over 30 s apart start again.
2. A title gone, another chat, idle or busy, a failed sign-in, a client suspended or in the background, a lost connection, a host's sleep, a remote server or an unread process list is never an exit. The binding stays.
3. An exit parks the mandate, as `runner unbind` does, and never stops it: history, wakes and evidence stay, the reason names the command that shows the conversation again, and `runner bind` goes on. An answer or review not yet settled goes first. A closed block still stops its mandate.
4. A runner that has found nothing left to do for 10 s ends by itself, its job `done`. Work is a bound, enrolled mandate not ended, waiting or paused too; a turn or review unsettled; a notice unreceived; a morning digest asked for, until 27 h after its mandate ended. Nothing due now is not nothing to do.
5. It ends in the one write that finds no work. Work kept before that holds it; after that, enable, bind, follow or an alert finds the mark it left and starts one runner. `runner stop` leaves no mark.

Nothing is typed, no agent is started and no process is signalled. The runner started by hand ends the same way.

## Considered options

Stopping on exit cannot be undone, and people restart a client. Rex's program status alone reads empty for a client it does not recognise. Remembering each client's pid needs a migration, and says nothing of origins bound before it. Ending when nothing is due would drop every wait. Marking only runners that enable started would leave those the upgrade steps start by hand.

## Measured

`scripts/exit-rex-proof.sh`, once each on 2026-12-23, a disposable Rex 1.0.1 server with real shells and `ps`, a simulated client: 0.1.67, whose origins and runners end as before, and this change.

| | before | after |
|---|---|---|
| exit to parked | not in 75 s | 64.6 s |
| idle client, suspended client | bound | bound |
| last stop to the runner's process gone | not in 25 s | 11.5 s |
| its job then | running | done |
| Rex calls in the 75 s, three origins | 217 | 188 |
| Rex calls in 5 s after | 6 | 0 |
| messages typed | 3 | 3 |

A Codex block whose title names no thread costs a watching runner one Rex call more every two seconds, and one at its shell a `ps` too. The 60 s cover a client's own restart, a choice and not a measurement; the 10 s, a stop followed by the next enable.

## Limits

A shell that keeps a helper on its terminal, a program other than a shell in front, a block whose first program was the agent, and a remote server never confirm an exit: close the block, or unbind. A block closed after its agent's exit was confirmed leaves the mandate parked, not stopped. A write or turn left uncertain waits for its owner and holds no runner.

## Rollback

A revert keeps the store: no migration. A parked mandate stays parked until bound.

## Reproducer

`moon test --target native cmd/main/rest_wbtest.mbt` and `scripts/exit-rex-proof.sh BINARY`.
