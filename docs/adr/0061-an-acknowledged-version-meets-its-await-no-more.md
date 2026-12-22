# An acknowledged version meets its await no more

Extends ADR 0014. A report woken by an installation often carries the same `await` forward, to hear of the next release. The runner armed it afresh, the version already told met it at the next check, and the conversation was called each minute with nothing new installed. Dropping the watch would miss the upgrade the agent asked for.

## Decision

1. A turn that says a version is installed keeps the await and that version with its details, `installed`. What its report acknowledges is what it was told, not what is installed when it answers.
2. An applied report that names the same await again keeps the watch, with the version acknowledged: only a later version wakes it. An upgrade while the turn was out is later, so it is told next.
3. A check that finds an older version, or none it can read, forgets nothing: the acknowledged version seen again wakes no one.
4. Only the same await, by its text, of the same mandate carries it. Another condition, another mandate's, or the same named after a report dropped it, is met at once by what is installed.
5. A notice never typed acknowledges nothing and is tried again. A refused report acknowledges nothing; its correction, told the version again, does.
6. A turn that told an installation is never followed by the same one as if it came meanwhile: a notice retried after a refused delivery was told twice, whatever its report awaited.

Code decides, with no model. Status says in `awaits` which version was told.

## Considered options

Asking the agent to raise its threshold to the version told works, and costs a call a minute whenever it forgets. Waking on any change of version would call it for a downgrade. Reading the acknowledged version from why the turn was due misses a retried delivery, whose reason is the refusal.

## Measured

`scripts/acknowledged-bench.sh BEFORE AFTER tests/standins`, installed 0.1.53 against this change: seven checks, of 1.1.0 three times, 1.2.0 twice, 1.3.0 twice, each notice answered with the same await. Three runs, `>1.0.0` and `>=1.1.0` alike:

| | before | after |
|---|---|---|
| told at checks | 1 to 7 | 1, 4, 6 |
| deliveries, reports applied | 7, 7 | 3, 3 |
| version checks | 7 | 7 |
| Rex calls | 49 | 25 |
| wall seconds | 1.2 to 1.4 | 0.9 to 1.0 |

The first notice delivered by 0.1.53: 0.1.58 takes 4 deliveries, 31 Rex calls, 2.5 to 4.2 s; recovering it, 3, 25, 2.2 to 3.9 s.

No live conversation was measured.

## Reproducer

`moon test --target native cmd/main/acknowledged_wbtest.mbt`: the first four fail without this change.

## Limits and rollback

A wait armed by an earlier build has no version acknowledged: met already, it is told once more after the upgrade. A notice it delivered is acknowledged where its turn was due for the very await and version its enrollment still holds; any other is told again. While the watch is kept, a landing stays quiet, as beside any installation awaited (ADR 0025). A revert keeps the migration (ADR 0014).
