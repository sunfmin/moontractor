# Recall what a topic showed when no action was kept

Waking on action (ADR 0025) compares what a topic shows with what it showed at its last read. Where no action was kept, 0.1.21 compared it with nothing: a goal's new member woke its mandate for the wait it was filed with, and a store from 0.1.20 woke at its first material change for a wait or a note it had already told. Each cost a turn while only the installation could advance the check.

## Decision

Where the store kept no action of a topic, the runner recalls one from what it did keep, by code, never by judging what anyone wrote, and the topic wakes only for what the recall does not hold:

1. Read before, by a build that kept no action: its last line of evidence names the waits it showed and the places of the comments it had heard. An ask, stuck or trouble stands if the line began alike.
2. Not read before, though its mandate was (a goal's new member, or work a wait reaches): a wait on work the mandate followed or on a member of its goal is the order the work was filed in; a person's comment its evidence already holds, by the same author in the same words, is heard.

Anything else is new and wakes once: a wait outside, an unheard comment, an ask, stuck, a closure without its work. Nothing recalled, as where nothing was kept, the first read is the baseline. Every read keeps its evidence as before.

## Measured

`scripts/first-sight-bench.sh BINARY tests/standins [BEFORE]`, BEFORE the 0.1.20 build making each store. Turns at the step (replay, installation 0 and 1 in all):

| case | 0.1.21 | this change |
|---|---|---|
| new member: wait on a member, its cut, a known note, both | 1 each | 0 |
| new member: plain | 0 | 0 |
| new member: wait outside, unheard word, ask, stuck, closed | 1 each | 1 each |
| upgraded: a decision beside a told wait; a wait met beside a told note | 1 each | 0 |
| upgraded: a new wait; a new word | 1 each | 1 each |

## Reproducer

`moon test --target native cmd/main/first_sight_wbtest.mbt`: all three tests fail at 151e783.

## Limits

A person's comment first seen on a new topic, such as a split note written only there, wakes once: no tracker fact says it came with the filing. A line of evidence cut by the 3600 characters kept leaves nothing to recall, and a reason naming the issue a later wait names hides that wait from an upgraded store's first read.
