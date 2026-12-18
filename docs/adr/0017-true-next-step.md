# Say the next step as the state now makes it true

ADR 0016's updates passed a zero-repeated-bytes check yet, where a transition met old free text, told the conversation to keep waiting for a build the runner had just seen installed, put a second recovery before the agent's own, announced a change for every owner report, handed a completed draft back to be drafted again, and repeated "see whether this is it" after each comment on the same wait. Tracker codes (`ready api#2 landed`), the author `owner`, `tool>=1.2` and English refusals stood in Chinese sentences.

## Decision

ADR 0016 holds; this decides what the step after the news may say.

1. A step the conversation just heard (the last update's, or the one the agent last set) is not handed back after a comment, nor a generic tail in its place.
2. When the awaited build comes, a step that names its version was written while waiting: it is quoted as written, its version said to be met, and any other condition in it kept. A step that does not is said as the one to take now.
3. A comment naming that version, not yet seen here, is someone's word; the step is not put after "once it is here" when it already says so.
4. A failure is followed by the step the agent set, once: no recovery of the runner's before it.
5. An owner report changes the step only when it did: a step the agent set and the owner kept stands; one the last update gave and the agent answered is not asked for again.
6. Only a result with status ready changed nothing; a wait that learned something is not one.
7. A version wanted is said as a person says it (tool 1.2 or later); a tracker state by its meaning (queued, still waits for api#2, has landed), quoted as written when a word of it is unknown; the author `owner` as the owner; in Chinese, the refusals the runner has words for by their meaning, attributed to it, others quoted.
8. The report format asks that, with await, next be the step once the wait ends, not the wait.

## Measured

`scripts/quiet-bench.sh BINARY STANDINS`, three alternating pairs against bcef806, outcome equal (completed, one round):

| | before | after |
|---|---|---|
| messages (during noise) | 3 (0) | 3 (0) |
| message bytes | 1514 to 1517 | 1447 to 1453 |
| first, largest resumed | 571, 508 | 561, 462 |
| text repeated across messages, bytes | 0 | 0 |
| factorium calls, Rex calls, engine starts | 43, 62, 0 | 43, 62, 0 |
| wall seconds | 8 to 9 | 9 |

The replays' updates, body bytes (zh, en): the story 2670, 2899 before and 2480, 2649 after; the wait 1226, 1296 before and 835, 890 after.

## Reproducer

`moon test --target native cmd/main/story_wbtest.mbt`: four tests, a story and a wait in Chinese and in English, fail at bcef806 on each case above, decisions 1 to 7. `STORY_TRANSCRIPT=FILE` keeps the four transcripts.

## Limits and rollback

A step is taken to name its wait when it holds the awaited version's digits: a step that names it otherwise is quoted too, never wrong, only less direct. Only the refusals of an experiment's observation and of an await are translated. Stored reports, history, receipts, scheduling and eligibility are unchanged: roll back by a revert.
