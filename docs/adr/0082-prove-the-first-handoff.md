# Prove the first handoff of every follow, and tell the person once

The owner wants each request to follow something to begin by exercising the whole path, and to hear what actually ran. On 0.1.65 a mandate could be created, followed and enabled with no Rex, tracker or watcher: each command succeeded, `doctor` found nothing, and nothing would ever come.

## Decision

1. `runner enable` owes a newly enrolled mandate a first handoff: its first useful turn delivered to its origin, answered from there and applied once. That turn is the work's own; none is made to test, confirm or poll.
2. Enable starts a watcher when none runs, and waits at most 15 s for the delivery. `runner answer` waits as long for the report to be applied.
3. The watcher then reads the followed source and asks an awaited program its version, from its own process, whose PATH and access every later wake uses. Only what the mandate follows or awaits is checked.
4. Confirmed is said only with all of it proved. Anything less names the step, why and the fix, in the command that asked, with exit 0: the enrollment itself was kept.
5. The person's confirmation is given once, to a command in the origin's conversation, else with the next turn's message. The proof stays in the store.
6. Enabling again goes on from the step that lacked. A pause, a stop and a wait set before hold.
7. What cannot be tried without publishing, a tracker write, is named as not tried.
8. An upgrade owes nothing to mandates already enrolled, so it sends nothing.

A simulation that holds the store's clock drives its own passes: enable starts no watcher there.

## Considered options

A diagnostic command is one more thing to know of, and proves no delivery. A test message costs a model turn and proves less than the first real one. Making enable fail on a missing step would tell a script that the enrollment was undone.

## Measured

`scripts/startup-bench.sh BINARY tests/standins CASE`, 0.1.65 and this change, release builds, the wall clock:

| three runs each, before → after | no `runner start` | first project | beside a watcher |
|---|---|---|---|
| messages | 0 → 1 | 1 → 1 | 1 → 1 |
| turns beyond the first | 0 → 0 | 0 → 0 | 0 → 0 |
| told it works, once | no | no → yes | no → yes |
| create to report applied, s | never | 2.3 → 2.3 | 4.1 → 4.2 |
| enable, s | 0.01 → 0.13 | 0.02 → 0.13 | 0.01 → 2.03 |
| tracker calls | 2 → 4 | 3 → 5 | 2 → 4 |
| Rex calls | 2 → 11 | 9 → 9 | 11 → 11 |

Of the two tracker calls more, one is the proof's read of the source; the other finds the origin's checkout (ADR 0081). With no Rex and no tracker, enable said nothing before and now names the origin, in 0.02 s.

## Limits and rollback

No real model ran. A program awaited before its first installation answers no version, so the follow stays unconfirmed until it does. A session that ends between taking the confirmation and saying it loses it; status keeps the proof. An older build refuses the newer store: revert, keeping the migration, to go back to enrolling alone.

## Reproducer

`moon test --target native cmd/main/startup_wbtest.mbt`
