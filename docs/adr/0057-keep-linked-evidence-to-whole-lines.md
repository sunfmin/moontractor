# Keep linked evidence to whole lines, and compare each topic with the line last shown

Extends ADRs 0004 and 0025. A turn's linked evidence was its topics' lines joined and cut at 3600 characters, wherever that fell. On 0.1.51 a goal's evidence ended "finished in tracker lan", and the next update told that fragment as the finished issue's new state, beside another topic's real news.

## Decision

1. Evidence holds whole lines and stays under 3600 characters. A topic whose line does not fit is left out, and a last line names those left out and the command that reads one.
2. What changed goes first. While a wake waits for its turn, the topics of the evidence that woke it go next, so none is left out for one that woke nothing.
3. An update compares each topic with its line in the newest earlier turn that showed it. A turn that showed every topic ends the search: a topic it lacks is new. So one left out is no news when room returns, and one that changed meanwhile is told once then.
4. Text of 3600 characters is an older build's cut. Its last line counts only if its comments had begun, which the whole state comes before. Nothing migrates.

What wakes, and a comment cut within its own line, are as before.

## Considered options

Keeping the evidence whole has no bound: a goal may have hundreds of members. A baseline column of what was last shown repeats what the turns' records hold, and an older store has none. Matching a fragment as a prefix of the new line hides a change in what was cut.

## Measured

`scripts/room-bench.sh BINARY tests/standins AT`: an owner's comment on an open issue moves the line of a finished, unchanged one across the room, short ones move it back, then that issue gets a comment. Release builds, one run each, up to twelve at once, load about 90. Messages naming the unchanged issue, by where 3600 characters end in its line:

| cut in | 0.1.51 | this change | 0.1.51, then this change |
|---|---|---|---|
| name | 1 | 0 | 0 |
| state | 2 | 0 | 1 |
| landing | 2 | 0 | 1 |
| comment | 0 | 0 | 0 |
| its end (3600) | 0 | 0 | 0 |
| one under (3599) | 0 | 0 | 0 |

The 1 of the last column is the message 0.1.51 typed before it was replaced. Every run typed 4 messages, told the comment once, made 33 Rex and 117 tracker calls, started no model and took 3 to 8 s, by how many ran at once.

## Reproducer

`moon test --target native cmd/main/room_wbtest.mbt` fails without this change.

## Limits and rollback

The search reads five turns at a time, and reads far back only for a topic no recent turn showed. An older build's evidence that fit in exactly 3600 characters counts as cut, so a state it told last may be told again once. A revert reads the same stores.
