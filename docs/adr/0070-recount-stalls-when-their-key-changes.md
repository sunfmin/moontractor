# Count an earlier build's stalls anew, once, by what woke them

Amends ADR 0067, which counts a stall by what woke its turn. Up to 0.1.58 a stall was counted under `linked`, or under the whole `installed:` await a comment left waiting. 0.1.59 kept those counts as they were. Two installations before the upgrade and one comment after it were told as a stall, and three installations across it were not.

## Decision

1. The migration names every enrolled mandate once. The next pass counts the stalls of each anew before it applies or tells anything, then forgets the name. A store opened by 0.1.59 is counted anew too.
2. The mandate's own applied turns are the source. They are read newest first, by index, to the last that moved the work, at most 100. Each stall goes under what woke its turn, as ADR 0067 judges both. No turn is changed.
3. A turn whose row does not show what woke it counts for no source.
4. An episode no source's count shows ends. Its lead, if untold, is withdrawn, and the wait it stood before is kept.
5. An episode a source shows is opened under that source, and its lead told once. It is kept as told when the conversation was told of a stall after that source had stalled three times.

## Considered options

Moving `linked` samples to the program in SQL cannot tell a comment from an installation. Dropping the counts loses a true stall. Reading the turns at every sample needs no migration, but costs every turn for a fault of one upgrade. Holding a mixed stall already told against each source in it would hide a program's own third.

## Measured

`scripts/stall-bench.sh tests/standins BINARY WAKES [BINARY WAKES]...` with the released 0.1.58 and 0.1.59 and a release build of this change, 5 to 6 runs side by side. `i` is an installation and `c` a comment that moved nothing; `v` is an installation verified. After `~` the report awaits the issue, and at `.` the lead was opened and not told. Each run ends with one more version installed. Seconds were taken at uneven loads.

| wakes on 0.1.58, then after | leads, 0.1.59→this | messages | Rex calls | seconds |
|---|---|---|---|---|
| `ii`, `c` | 1 false→0 | 6→5 | 41→34 | 2.6→3.2 |
| `ii`, `i` | 0→1 | 5→6 | 34→41 | 2.2→3.5 |
| `cc`, `c` | 0→1 | 5→6 | 34→41 | 2.3→3.6 |
| `iii`, `i` | 1→1, before | 7→7 | 49→49 | 2.8→4.7 |
| `ii~c.`, none | 1 false→0 | 6→5 | 41→34 | 10→3.3 |
| `c~c~c~c~.`, none | 1→1 | 7→7 | 49→49 | 12→12 |

This build alone gave the first two rows' leads, messages and calls. `iv` then `ii` gave no lead. The later version was told once in every run, and no model started.

## Limits

A stall told before the upgrade for mixed sources is told again once one source reaches three of its own: it is another finding. A turn an earlier build refused, then corrected, is counted as this build counts it.

## Reproducer

`moon test --target native cmd/main/recount_wbtest.mbt`.

## Rollback

An older build refuses the newer store. A revert keeps the step; the counts stay right for a build that counts as ADR 0067.
