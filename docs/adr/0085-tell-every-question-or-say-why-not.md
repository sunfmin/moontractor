# Tell every question a report gives, or say why not

Amends ADRs 0020, 0027, 0032 and 0057. In the owner's store one busy mandate's reports gave 37 questions: 12 stood open, 1 was told, 1 was given twice, and 23 were gone with no word. Of 258 turns 3 were explorations. The owner: "修根本，根治".

Every turn, whatever woke it, wound back the clock that lets a question out. Three fruitless explorations set the wait to 6 hours until another ran, and none could while evidence came sooner. A full queue deleted the lowest.

## Decision

1. A question's time counts from the last question told and from when it was given: 15 minutes for a high one, 30 for an ordinary one. No turn for other work moves it.
2. Slowed, it is 6 hours. The slowdown ends 24 hours after the last fruitless exploration, or once a question is settled by its number.
3. A turn that tells routine news, linked evidence with no new words of a person's, takes along the best question whose time has come. One that waited 6 hours more goes with any turn but an urgent mandate's, a correction or a review's experiment.
4. Alone, a question waits as before for the mandate to rest, but at most 6 hours past its time. So a mandate gets at most one message more than before in 6 hours, 4 a day; one whose news comes sooner than it rests gets none.
5. `runner answer` queues the questions as it takes the report, and says of each: queued under its number, merged into which, or refused and why. They stay whatever becomes of the report.
6. Past 12 open the lowest ranked goes, kept as refused. The answer names it, or, when the newcomer is lowest, those that would have to go first. The runner's own experiments take no place.
7. Each question told or listed carries its number; `runner questions ID` lists the open, unanswered and refused. `answered` settles an open one too.
8. A question has moved on when an issue it names landed since it was given or last held, or 50 changes did. It ranks last. Routine news asks once whether to hold or drop it; told with no such news before, it says what landed.
9. The upgrade puts back, as refused, each question a kept report gave that the backlog has no row of, to be listed and given again.

## Considered options

A longer queue only loses questions later. Taking a question with every turn dilutes a person's words and unrelated work. Queueing as the runner applies the report leaves nobody to hear what became of it. The runner sees no releases of a followed project, so landings stand for them.

## Measured

A day of routine news every 17 minutes, 12 questions open, slowed, none ever settled, c81e9c2→this change: 85→85 messages, 0→3 questions told. `scripts/backlog-bench.sh` healthy and slow, proactive, and `scripts/stall-bench.sh`: the same messages, passes and Rex calls.

## Limits

Research questions and leads about structure still go alone, by rule 4. An urgent mandate that never waits is told none. A question the runner chose has no number until told; its turn's report answers it.

## Rollback

A revert keeps every row: an older build reads one refused as told.
