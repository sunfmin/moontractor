# The notes factorium writes at filing are no one's word

Extends ADR 0025. `factorium issue add --distinct-from "N: why"` and `--apart` keep the filer's reasons on the new issue as comments by `owner`. An origin that files an issue in its turn then saw its own note as a person's new comment: on mandate tide-xcode-taste, turns 15941, 15951 and 15961 were woken by nothing else, each quoting its own "distinct from" note on the issue it had just filed as what the other side wrote.

## Decision

An issue's leading comments by `owner` in factorium's filing words, `distinct from <checkout>#N: …` or `apart from what it waits for, …`, are part of the filing: on every read they are no evidence and no action, never wake and are never told. The same words after anyone else wrote are a person's comment as before. Code judges them from the comments alone, with no read of the turn history and no model.

The other recognition, an owner's comment between a turn's delivery and its answer, is not taken: of the three notes, the first two came 30 s and 28 s after their turn's answer was recorded (turns 15940 and 15950), and the third 49 s before it (turn 15960), by the comments' `at` in `factorium issue show` against the turns' `started` and `ended` in the store; and a window would hide a person's real word made while a turn is out.

## Reproducer

`moon test --target native cmd/main/action_wbtest.mbt`: its last test fails at 845c145, a filing note delivering a second turn.

## Limits and rollback

A note's words are factorium's (in its sources duplicates.rs and apart.rs, not yet in its help); a change to them makes the note a person's comment again, which wakes once. A store whose evidence counted the notes sees fewer comments, a loss, which wakes nothing. A revert.
