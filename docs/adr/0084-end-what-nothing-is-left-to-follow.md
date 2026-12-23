# Park a mandate whose agent exited, and end a runner with nothing to follow

The owner wants following to stop once the original conversation is truly gone, and the watching process to end by itself after the last piece of work. On 0.1.66 only a closed block ended an origin (ADR 0013), and no runner ended by itself.

## Decision

1. An agent has exited only when nothing but its shell is left in its block: the bound host answers, a shell is in front, and `ps` finds no other process on that terminal. This must hold at each look for 60 s; looks over 30 s apart start again.
2. A title gone, another chat, idle or busy, a failed sign-in, a client suspended or in the background, a lost connection, a host's sleep, a remote server or an unread process list is never an exit. The binding stays.
3. An exit parks the mandate, as `runner unbind` does, and never stops it: its history stays, and `runner bind` goes on. An answer or review not yet settled goes first. A closed block still stops its mandate.
4. A runner that has found nothing left to do for 10 s ends by itself, its job `done`. Work is a bound, enrolled mandate not ended, waiting or paused too; a turn or review unsettled; a notice unreceived; a morning digest asked for, until 27 h after its mandate ended. Nothing due now is not nothing to do.
5. It ends in the one write that finds no work. Work kept before that holds it; after that, enable, bind, follow or an alert finds the mark it left and starts one runner. `runner stop` leaves no mark.

Nothing is typed, started or signalled for it. A runner started by hand ends the same way.

## Considered options

Stopping on exit cannot be undone, and people restart a client. Remembering each client's pid needs a migration, and misses origins bound before it. Ending only runners that enable started would leave those started by hand after an upgrade.

## Measured

`scripts/exit-rex-proof.sh`, once each, Rex 1.0.1, real shells and `ps`, a simulated client: 0.1.67, whose origins and runners end as before, and this change.

| | before | after |
|---|---|---|
| exit to parked | not in 75 s | 64.6 s |
| idle client, suspended client | bound | bound |
| last stop to the runner's process gone | not in 25 s | 11.5 s |
| its job then | running | done |
| Rex calls in the 75 s, three origins | 217 | 188 |
| Rex calls in 5 s after | 6 | 0 |
| messages typed | 3 | 3 |

The 60 s, for a client's own restart, and the 10 s are choices, not measurements. A Codex block whose title names no thread costs one Rex call more a look.

## Limits

A shell that keeps a helper on its terminal, a program other than a shell in front, a block whose first program was the agent, and a remote server never confirm an exit: close the block, or unbind. A block closed after that exit leaves the mandate parked. An uncertain write or turn holds no runner.

## Rollback

A revert keeps the store: no migration. A parked mandate stays parked until bound.

## Reproducer

`moon test --target native cmd/main/rest_wbtest.mbt` and `scripts/exit-rex-proof.sh BINARY`.
