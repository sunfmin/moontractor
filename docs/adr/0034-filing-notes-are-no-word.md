# The notes factorium writes at filing are no one's word

Extends ADR 0025. `factorium issue add --distinct-from "N: why"` and `--apart` keep the filer's reasons on the new issue as comments by `owner`. An origin that files an issue in its turn then saw its own note as a person's new comment: on mandate tide-xcode-taste, turns 15941, 15951 and 15961 were woken by nothing else, each quoting "distinct from tide-xcode#13" as what the other side wrote.

## Decision

An issue's leading comments by `owner` in factorium's filing words, `distinct from <checkout>#N: …` or `apart from what it waits for, …`, are part of the filing: on every read they are no evidence and no action, never wake and are never told. The same words after anyone else wrote are a person's comment as before. Code judges them from the comments alone, with no read of the turn history and no model.

The other recognition, an owner's comment between a turn's delivery and its answer, is not taken: of the three notes, those on tide-xcode#521 and #543 came 30 s and 28 s after their turn's answer was recorded (turns 15940 and 15950), and #572's 49 s before; and a window would hide a person's real word made while a turn is out.

## Reproducer

`moon test --target native cmd/main/action_wbtest.mbt`: its last test fails at 845c145, a filing note delivering a second turn.

## Limits and rollback

A note's words are factorium's (`duplicates.rs`, `apart.rs`); a change to them makes the note a person's comment again, which wakes once. A store whose evidence counted the notes sees fewer comments, a loss, which wakes nothing. A revert.
