# Propose a lead from what the runner measures of its own work

The owner wants wasted work found while a check waits, never on time alone. In one ongoing mandate all 8 explorations of 36 turns found distinct problems later verified installed. Installed 0.1.20 explores only a lead a report names (ADR 0020).

## Decision

Code measures each exploring mandate's own work at the runner's boundaries, as it goes, with no model (ADR 0010): each `rex`, `factorium` and version probe call made for it, by operation and answer size class, and each turn evidence woke. One row a condition:

| condition | opens | ends |
|---|---|---|
| slowdown | 5 calls in a row, each at least twice and 500 ms past the median of its first 5 | 3 under that |
| repeated work | 3 stages in a row each making one exact call twice with the same answer | 3 stages without |
| stall | 3 turns in a row woken by evidence that move nothing | 1 that moves it |

A failed call, time, a deferral or a status read is no sample; another mandate's calls count for none.

A turn moves its work by new evidence, another next step or a finish, or by settling an open request its report names in `handled` (ADR 0060), whatever its next step, or by verifying an installation it was told of (ADR 0067). Requests settled without the list are no movement, nor is a next step changed by its closing 。 alone. A report that says `failed` or `unchanged` moves nothing.

Each episode is one measured lead, an exploration (ADR 0020) told once, only while the mandate waits untimed with nothing due or out, at its cadence. Evidence, installations, timers, holds and other leads come first; it is offered again when free. Recovered before it is told, it is withdrawn; a later episode is told again. It files, reviews and validates nothing. It says, in one sentence of the owner's language, what was measured and what to look into.

Measuring found a lead deferred on a busy Codex block reading `program_status` twice a pass; now once.

## Measured

`scripts/signal-bench.sh BINARY tests/standins SCENARIO [HISTORY]`: 4 simulated hours, a pass each 5 minutes, turns answered unchanged; 0.1.20 against this change, release builds, load 3 to 5:

| scenario | messages (leads) | Rex, factorium, tool calls | store growth, bytes | wall ms |
|---|---|---|---|---|
| healthy | 1 (0), 1 (0) | 144, 96, 48 both | 0, 0 | 3199, 3075 |
| slow twice | 1 (0), 3 (2) | 144, 96, 48; 160, 100, 50 | 0, 28672 | 11903, 14487 |
| stalled | 5 (0), 6 (1) | 176, 112, 0; 184, 114, 0 | 57344, 69632 | 3470, 3554 |
| both | 5 (0), 7 (2) | 176, 112, 0; 192, 116, 0 | 57344, 77824 | 12834, 14238 |

Extra calls are the leads' own. Healthy beside 30,000 retained attempts, three pairs: 3043 to 3068 ms, then 2992 to 3026 ms. No live conversation was measured.

## Reproducer

`moon test --target native cmd/main/signal_wbtest.mbt` fails at 3cc1246; `service/signals_wbtest.mbt` holds the thresholds.

## Rollback

`runner explore ID --off`; a revert keeps the migration (ADR 0014).
