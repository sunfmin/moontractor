# Run one mandate, or one grant, without local quotas

The owner wants an ongoing mandate to run without local quotas, to learn its limits from experience. Installed 0.1.4 always counted calls, timed each call and kept 80 percent for interactive sessions (ADR 0003), and capped a grant at 20 writes (ADR 0007). A spent count left a waiter idle for days. Large numbers only postpone that.

## Decision

`runner enable ID --unlimited` removes, for that mandate alone, the count of calls, the timer on a call and the interactive reserve. Its pick asks stablehand with `--stop-percent 100`. A window at its limit, a missing or stale reading, no eligible account or no stablehand still defer it. Every other rule of ADR 0003 holds. Pause, steer, stop, disable or a lost lease still end a call in flight.

`runner grant ID --checkout C --revision N --unlimited` removes the count of writes under that one grant. The rest of ADR 0007 holds, one write a turn among it. Enable never grants writes.

Each is stored as NULL, never as a large number, so nothing counts down and nothing needs renewing. A store refuses a count of calls without a timer, or a timer without one. Each policy keeps its own capacity deferral in a shared store. A deferral at the reserve never holds an unlimited mandate, nor the reverse. Status and the agent's context say `"unlimited"`; calls stay counted in totals.

`--unlimited` with `--budget`, `--seconds` or `--writes` is refused. A zero or spent count stays spent. A finite enable or grant sets numbers again: that is the undo, besides revoke and disable. Stores from before keep their numbers.

## Considered options

A global default would lift every mandate's limits, wanted for one. Renewed finite quotas need a job that renews them and still stall when it fails.

## Reproducer

`moon test --target native cmd/main/unlimited_wbtest.mbt` drives both engines' stand-ins on one simulated clock. It covers a spent finite mandate beside an unlimited one across two days and restarts, and 90 percent against a spent window. It also covers a call past the finite timer ended by disable, a 21st write, a finite regrant and an upgraded store.

## Since

ADR 0009 makes no local quotas the default for every enable and grant without numbers; `--unlimited` remains its synonym.
