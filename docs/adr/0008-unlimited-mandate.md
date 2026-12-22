# Run one mandate without local quotas

The owner wants an ongoing mandate to run without local quotas, to learn its limits from experience. Installed 0.1.4 always counted calls, timed each call and kept 80 percent for interactive sessions (ADR 0003), and capped a grant at 20 writes (ADR 0007). A spent count left a waiter idle for days. Large numbers only postpone that.

## Decision

`runner enable ID --unlimited` removes, for that mandate alone, the count of calls and the timer on a call. Every other rule of ADR 0003 holds. Pause, steer, stop, disable or a lost lease still end a call in flight.

A grant's count of writes, which it also lifted, is gone with the grant (ADR 0081).

Both are stored as NULL, never as a large number, so nothing counts down and nothing needs renewing. A store refuses a count of calls without a timer, or a timer without one. Status and the agent's context say `"unlimited"`; calls stay counted in totals.

`--unlimited` with `--budget` or `--seconds` is refused. A zero or spent count stays spent. A finite enable sets numbers again: that is the undo, besides disable. Stores from before keep their numbers.

## Considered options

A global default would lift every mandate's limits, wanted for one. Renewed finite quotas need a job that renews them and still stall when it fails.

## Reproducer

`moon test --target native cmd/main/unlimited_wbtest.mbt` drives both engines' stand-ins on one simulated clock. It covers a spent finite mandate beside an unlimited one across two days and restarts, 22 writes in one report and an upgraded store.

## Since

ADR 0009 makes no local quotas the default for every enable without numbers; `--unlimited` remains its synonym. ADR 0015 retires the interactive reserve and stablehand's picks: the runner starts no engine.
