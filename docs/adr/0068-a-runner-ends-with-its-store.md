# A runner ends once its store is gone

A runner is detached, in a session of its own, so nothing ends it with what started it. One whose store was deleted went on for days: SQLite keeps the deleted file open, so its lease beats, its cursor never moves and nothing it reads says so. On 2026-12-22 one host had 40, the oldest four days old, all of test runs.

## Decision

1. As it opens its store, `job run` notes which file stands at the path (device and inode). Every two seconds it looks again. Once no file is there, or another is, it ends: a runner whose store's file is gone or replaced ends by itself.
2. Its work is cancelled where it waits, and a program it runs with it. It writes no more, says so on stderr and answers `bad_store`, exit 3.
3. The look is a stat of the path, never a read of the store: one written, locked or busy is the same file. An answer other than "no such file" (no permission, an I/O error) says nothing, and the runner goes on.

The bound is those two seconds and what cancelling takes. Work that never waits, an endless loop, is not cancelled: the tests end such a runner of their own (`end_runners`).

## Considered options

Asking SQLite (`SQLITE_FCNTL_HAS_MOVED`) reads any failed stat as moved, and the driver does not offer it. Ending the runners from the test runs alone misses a run ended by SIGKILL, which runs no cleanup, and any store removed by hand.

## Limits

On Windows SQLite's open file can be neither removed nor replaced, so nothing is looked at.

## Measured

71 tests that passed, 8 s after, their own cleanup off: no runner left. One that failed before it stopped its runner: that runner left, as a mutant's killed test does. With this change, a test run ended by SIGKILL left its runner until `scripts/scratch-left.sh sweep` removed the store; it ended 1.7 s after.

## Rollback

A revert leaves a runner on a deleted store until it is killed.
