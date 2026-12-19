# Wake a waiting mandate only when what changed permits action

The owner reads the origin and wants routine work handled by code. Of 36 consecutive delivered turns on one ongoing mandate, 18 were linked evidence. On a real repair a worker's decision during landing woke the origin, the closure woke it again, and only the installation after them allowed the retest. Installed 0.1.20 still counted workers' decisions, the watch's notes, landed reasons and release stages as material (ADR 0014).

## Decision

Observation and the decision to wake are apart. Every read still updates the evidence and its baselines; only a gain in what a topic shows that permits action wakes, decided by code from typed tracker facts, no model:

1. An ask, a stuck, a closure without its work (a goal dropped, or done with members unfinished, named), a wait added, a person's new or changed comment. These wake at once, during an installation wait too.
2. The work done: the issue landed, the goal done with every member finished. It wakes only where it is what the check waits for: not while an `installed:` await is pending or its wake not yet delivered, and not for a goal's member.
3. Nothing else: a worker's comments, its decisions among them, the watch's notes, a wait met, stages of work under way or of a release. A version a comment names is no installation. A loss (a wait met, an ask answered) is no gain.

This holds for a source, a repair beside it (ADR 0021) and a goal's members, and for every await, `linked` among them. A plain issue or repair awaited with no installation still wakes once when it lands. Owner updates, notify-only and appointments are as before.

What woke nothing is kept, in order, in the evidence each turn records (`runner turn`), never told after. An update counts the routine notes it leaves out, beside the route to their full text; a wake by the installation tells where each topic stands, not the comments meanwhile. While a wake waits for its turn, the state that woke it stays told though the topic moved on.

## Measured

`scripts/action-bench.sh BINARY tests/standins`, five alternating pairs, installed 0.1.20 against this change built for release, load 19 to 26. The routine life of a release awaited, an owner's requirement mixed with a routine note, then the installation:

| | 0.1.20 | this change |
|---|---|---|
| messages (during routine) | 6 (3) | 3 (0) |
| message bytes | 1799 | 1396 |
| factorium calls, bytes | 34, 5860 | 28, 4782 |
| Rex calls | 74 | 50 |
| `tool --version` calls | 11 | 8 |
| wall seconds | 1.83 to 3.10 | 1.52 to 1.86 |

Both told the requirement and the installation once and completed in one round; neither started an engine.

## Reproducer

`moon test --target native cmd/main/action_wbtest.mbt`: its first six tests fail at 4d2cfdf.

## Limits and rollback

A store from before keeps no action baseline: its first material change is measured from nothing, so a person's comment already there wakes once. Comments are told apart by author (`worker…`, `watch`). An older binary refuses the newer store: roll back by a revert that keeps the migration (ADR 0014).
