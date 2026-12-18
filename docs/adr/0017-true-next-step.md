# Say the next step as the state now makes it true

ADR 0016's updates repeated no bytes, yet where a transition met old free text they told the agent to keep waiting for a build the runner saw installed, put a second recovery before the agent's own, announced a change for every owner report, asked again for a finished draft and repeated "see whether this is it" after each comment. Tracker codes, `owner`, `tool>=1.2` and English refusals stood in Chinese.

## Decision

ADR 0016 holds; this decides what the step after the news may say.

1. A step the conversation just heard is not handed back after a comment, nor a generic tail in its place.
2. When the awaited build comes, a step that names its version is quoted as written, its version met; one that does not is said as the one to take now. Any other condition in a quoted step stays.
3. A comment naming that version, unseen here, is someone's word; a step that names the version is not put after "once it is here".
4. A failure is followed by the step the agent set, once: no recovery of the runner's before it.
5. An owner report changes the step only when it did: a kept step stands; one already given and answered is not asked for again.
6. Only a result with status ready changed nothing; a wait that learned something is not one.
7. Versions, tracker states, the owner and known refusals are said by their meaning: tool 1.2 or later; queued, still waits, has landed; in Chinese, an observation or await refusal by what it asks, attributed to the runner. An unknown state or refusal is quoted.
8. With await, the report format asks for next as the step once the wait ends.

## Measured

`scripts/quiet-bench.sh BINARY STANDINS`, three alternating pairs against bcef806: the same 3 messages (none during noise), 43 factorium and 62 Rex calls, no engine start, 0 bytes repeated, completed in one round; message bytes 1514 to 1517 before, 1447 to 1453 after; the largest resumed 508 before, 462 after; 8 to 9 wall seconds each.

The replays' update bodies, Chinese and English: the story 2670 and 2899 bytes before, 2480 and 2649 after; the wait 1226 and 1296 before, 835 and 890 after.

## Reproducer

`moon test --target native cmd/main/story_wbtest.mbt`: its four tests, a story and a wait in each language, fail at bcef806 on decisions 1 to 7. `STORY_TRANSCRIPT=FILE` keeps the transcripts.

## Limits and rollback

A step names its wait when it holds the version's digits: one that names it otherwise is quoted, less direct, never false. Stored reports, history, receipts, scheduling and eligibility are unchanged: roll back by a revert.
