# The notes factorium writes at filing are no one's word

Extends ADR 0025. `factorium issue add --distinct-from "N: why"` and `--apart` keep the filer's reasons on the new issue as comments by `owner`. An origin that files an issue in its turn then saw its own note as a person's new comment: on mandate tide-xcode-taste, turns 15941, 15951 and 15961 were woken by nothing else, each quoting its own "distinct from" note on the issue it had just filed as what the other side wrote.

## Decision

An issue's leading comments by `owner` in factorium's filing words, `distinct from <checkout>#N: …` or `apart from what it waits for, …`, are part of the filing: on every read they are no evidence and no action, never wake and are never told. The same words after anyone else wrote are a person's comment as before. Code judges them from the comments alone, with no read of the turn history and no model.

A note counts only whole, in the forms `factorium issue add --help` gives: each line `distinct from <checkout>#N: <why>`, or `apart from what it waits for, <parallel|sooner|must>: <sentence>`, no reason empty. Until 0.1.34 its first words were enough, and an owner's "distinct from yesterday, please check build #12" was never told. Of the 796 such notes on the owner's tracker, all are whole.

The other recognition, an owner's comment between a turn's delivery and its answer, is not taken: of the three notes, the first two came 30 s and 28 s after their turn's answer was recorded (turns 15940 and 15950), and the third 49 s before it (turn 15960), by the comments' `at` in `factorium issue show` against the turns' `started` and `ended` in the store; and a window would hide a person's real word made while a turn is out.

## Reproducer

`moon test --target native cmd/main/action_wbtest.mbt`: its last test fails at 845c145, a filing note delivering a second turn.

## Limits and rollback

An owner's first comment that is word for word a whole note (a `distinct from` line naming a real issue, then ": please check it") cannot be told from one and stays quiet; one after any other comment, or not in the form, is heard. A `--distinct-from` reason with a line break of its own is not whole and wakes once, as would a change of factorium's forms.

A store whose evidence counted the notes sees fewer comments, a loss, which wakes nothing. One whose evidence left a request out wakes once with it; the comments after it, told before, are not told again though their places moved (`unheard`). A revert.
