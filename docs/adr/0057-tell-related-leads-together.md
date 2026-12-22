# Tell related leads together, with the work that already goes there

Amends ADRs 0020 and 0027. Leads were asked one by one, each a message of its own. Of 25 leads agents left in the owner's store, 24 named no problem, as the form they were given did not ask for one. The owner decided: "Reuse first and group at idle otherwise because the owner wants fewer interruptions without losing work."

## Decision

1. Leads of one mandate that name the same problem go in one message. Research, measured anomalies, questions the runner chose and leads naming no problem go alone, as before. Never across mandates.
2. A turn that goes out anyway carries them when its next step names the problem in the same words, two or more, or is the ready step of the report that worked on it. It waits for nothing. An urgent mandate's turn, a correction and a review's experiment carry none.
3. Else, at idle, the due lead takes the others with it, at its own pace. The message says what they share, what each rests on, and what becomes of the rest. A busy block gets nothing (ADR 0020).
4. What goes is read as the turn is prepared, and kept in its details. A refused or deferred delivery leaves all queued; one that may have been typed, a killed runner's too, is never sent again.
5. Another question about a queued problem is kept beside it, no longer merged away. Once one was told, only new evidence adds another.
6. A report settles questions by number in `answered`, each on a fact of its own. The rest stay unanswered: kept with their evidence, listed in status and later turns' details, asked again once, on new evidence. No problem resolved, ticket or release answers one.
7. The form for a lead asks for its problem.

## Considered options

Sending each lead separately is what the owner saw. Judging relation by shared words ties unrelated work or needs a model (ADR 0010). Taking a turn's report as the answer to all it carried loses what it did not look at.

## Measured

`scripts/combine-bench.sh BINARY tests/standins CASE [NAMED]`: three leads, 12 simulated hours, de54ccd→this change; first, unnamed as agents left them against named:

| case | messages | explorations | questions typed | Rex |
|---|---|---|---|---|
| step, unnamed→named | 6→3 | 3→0 | 3→3 | 111→93 |
| idle, unnamed→named | 5→3 | 3→1 | 3→3 | 105→93 |
| step | 4→3 | 1→0 | 1→3 | 99→93 |
| idle | 3→3 | 1→1 | 1→3 | 93→93 |
| part answered | 5→5 | 3→3 | 2→3 | 105→105 |
| busy; unrelated | 2; 6, the same | 0; 3 | 0; 3 | 355; 111 |

Each message is one model turn; the runner started none. The tool awaited was told once in each. Median of three pairs: step 5.9→5.7 s wall, 1.58→1.56 s CPU; idle 5.8→5.8, 1.56→1.55.

## Limits

Leads queued before, naming no problem, still go one by one. Whether live agents name problems is not measured.

## Rollback

A revert keeps every row: an older build reads one shown or answered as told. Nothing migrates.
