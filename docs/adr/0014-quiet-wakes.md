# Wake only for what can end a wait, and send the origin a short update

The owner wants routine waiting quiet. Installed 0.1.7 delivered five turns to one Rex origin, 68035 bytes. Issue lists repeated 127 rows, 122 closed. Two turns were fallback checks; one linked update was a review-growth comment. Installed 0.1.8, its origin not shown, made 246 deferred attempts in 25 s on one pending wake.

## Decision

Code decides; no model classifies. A linked topic keeps a second fingerprint of its material part, which alone wakes: stage, reason, waits, stuck, an ask, and comments by a person, the watch or a worker's decision. `ready`, `working`, `landing` and `parked` are one stage. Factorium's logs, progress notes and echoes of our writes are not material. A store from before uses its whole read once.

A report may name `await`: `installed:PROGRAM>=VERSION` (or `>`), `linked` or `owner`. The runner runs that program with `--version` alone each minute and wakes once it is met. A mandate that has ended, before its program starts or while it runs, is not asked and keeps nothing it answered. `linked` with no followed source is refused once (ADR 0012). Status shows `awaits`. `wake_seconds` stays an appointment. A wait the owner reports calls no one.

A deferred delivery holds its linked wake for the same minute, kept.

An origin gets a short update, no JSON, and the grant when it changed; ADR 0016 replaced its form of labelled fields. `runner turn ID --turn N` reads the rest on demand; `--issues` adds the last 30 issues. No token is sent: `rex whoami` confirms an answer's block. A write reads the tracker afresh (ADR 0007).

## Measured

`scripts/quiet-bench.sh BINARY STANDINS`, five alternating pairs against fd9caa2 at load 17 to 26, outcome equal (completed, the repair filed):

| | before | after |
|---|---|---|
| messages (during noise) | 8 (5) | 3 (0) |
| message bytes | 39959 | 1792 |
| first, largest resumed | 7729, 4742 | 707, 553 |
| factorium calls, bytes | 68, 80529 | 43, 15107 |
| Rex calls | 94 | 62 |
| engine starts | 0 | 0 |
| wall seconds | 8 to 13 | 3 to 6 |

The origin reports no token usage, so none was measured.

## Reproducer

`moon test --target native cmd/main/quiet_wbtest.mbt`: four of five fail at fd9caa2.

## Limits and rollback

A `--version` with no dotted version is never met. An older binary refuses the newer store: roll back by a revert that keeps the migration. A 0.1.8 token is still accepted. On upgrade a followed source sets its material baseline on first read.
