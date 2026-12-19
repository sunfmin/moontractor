# An observation seen before stays old after a newer one

Extends ADRs 0027 and 0029. Installed 0.1.22 compared a lead's evidence only with the newest row of its question, and research only with the current conclusion: after A then B, A was new again, and a batch [A,B] queued A and overwrote it with B.

## Decision

Evidence is new only when no retained row of the question rested on it: one told, the one queued, or evidence the queued one took in before newer replaced it (the newest 8, kept when told). A replay never replaces a queued question's evidence. Research compares with every kept conclusion of the thread, superseded ones included. Bounds (12 open, 100 told, 60 conclusions), ranking, origin, waits and single delivery are unchanged; no poll or model call is added.

## Measured

`scripts/replay-bench.sh BINARY tests/standins POLICY`: a fresh process each pass, the lead given B, A, B, [A,B], [B,A], [A,B], [A,C,B], [C,A,B] on owner-woken turns 12 hours apart. Installed 0.1.22 against this change, two runs each:

| policy | messages | lead investigations, told on | Rex calls | backlog rows | wall ms |
|---|---|---|---|---|---|
| evidence | 18; 13 | 7, B,A,B,A,B,B,B; 2, B,C | 206; 166 | 7; 2 | 3517, 3522; 2750, 2733 |
| proactive | 20; 15 | 7, B,A,B,A,B,B,B; 2, B,C | 222; 182 | 9; 4 | 3526, 3340; 3086, 3041 |

0.1.22 never told C: a replayed B overwrote it. Both told the awaited install once.

## Reproducer

`moon test --target native cmd/main/backlog_wbtest.mbt` and `cmd/main/research_wbtest.mbt` fail at 61ad30b.

## Rollback

A revert; the `earlier` column stays (ADR 0014).
