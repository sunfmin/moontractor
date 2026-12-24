# Tell a goal by its latest observation, and say once when it got worse

A pass was a latch: `evidence` had no date, value or subject, and a failure stayed until replaced. On 0.1.66 a mandate for ever faster trials told a pass of 0.1.135 (945 s) and a failure of 0.1.129 as so at 0.1.235, while its trials went from a median of 1090 s to 2432 s. Nobody was told.

## Decision

1. Each check, failed check, withdrawal and value is an observation of its criterion, kept with its time, subject and value beside those before it. None replaces another. An upgrade dates the past from the reports that said it.
2. A pass holds until its criterion is observed again. One observed since is missing, and finishes nothing.
3. Evidence, failure and hypothesis are told with their age: the observations, releases and updates since. From 10 observations or 20 updates on, or undated, each moves to `to_settle`, to be held, dropped or verified again. A check verified clears the failure that named it.
4. `mandate measure` says which way a criterion is better and the file its values are in, at a ref of a local repository. The watcher reads it each minute with git and no model. With no file, reports give the values.
5. A quantity got worse when the median of its newest 10 values is 1.75 times worse than the best median of 20 in a row before them. It has recovered under 1.375 times that best, half the way back.
6. That, or a criterion last judged met and now failed, wakes the mandate and is the first thing its message says, with both figures. Once, until it recovers.

The message gains nothing otherwise: ages are in the turn's details.

## Considered options

Comparing with the last pass's value takes one lucky run as the measure. Ages in days call a quiet mandate's facts old. Reading a source named in the criterion's words needs a model. A source set by the upgrade would put one owner's paths in every build.

## Measured

136 real trials, one at a time, time less queue. The rule tells once, at row 126 (0.1.215): 1967 s against 1090 s. The nearest spell before it, rows 39 to 47, reaches 1.6 times. With the newest 5 or 7, a best of 5 or 10, or 1.5 times, it tells 2 to 4 times, on noise too; with 2 times, once, at row 128.

On a copy of the owner's store, that mandate's evidence is empty, and both passes, the failure and the hypothesis are in `to_settle`.

## Limits

A quantity needs 30 values before it is judged, and one at or under 0 at its best is not. A slow drift that never leaves 1.75 times is not told. The last 1000 rows of a file are read. A ref is read as last fetched: nothing fetches. The bounds of 10 and 20 are choices, not measurements.

## Rollback

A revert needs the store's copy from before: its step adds tables an older build refuses.

## Reproducer

`moon test --target native service/standing_wbtest.mbt`
