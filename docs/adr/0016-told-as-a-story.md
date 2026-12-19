# Tell each update as the next part of the story

The owner follows the work in the bound conversation after time off. Each update was one form: mandate, why now, change, next, footer. A linked change was cut to its first line. Chinese labels held the scheduler's English.

## Decision

Code composes each update from what the runner and the store already hold; no model, call or session writes or classifies text. It leads with what the conversation has not heard: a correction and what to put right; a review's doubt, its alternative and the test that tells them apart; the owner's words; each followed topic that moved past churn since the last update, and each new comment by its author, in order; an awaited build the runner saw installed.

Of a topic's comments it tells the newest three that fit its line. The rest are counted, and a newest one cut in that line is said to be cut (marked so, never by an ellipsis of its own), with the command that reads them whole. If the last one shown was unplaced and is gone, all kept are told and earlier ones may be new.

Then what it enables: the step, or a pointer to the step already planned. With no news it names the timer that came, the failure to recover from or the result that moved nothing.

The purpose is said where the conversation meets the mandate, takes it over, or comes back to it: four hours since, another mandate's update in between, or an update it never answered. A steer restates it as the new direction. A conversation that has had updates hears only what the new mandate is.

Every sentence is in the owner's language; others' words, the runner's refusal included, are quoted and attributed, never restated as facts. A comment naming an awaited version is someone's word; the message says the runner has not seen it.

Machine detail stays in `runner turn`. The update ends, apart, with that command: the program by name when it is on the PATH, the store from `~`, and no `--db` for the default store. The details ask the agent for its result, what it changes and what is next, or the real choice, without restating the update.

## Measured

`scripts/quiet-bench.sh BINARY STANDINS`, three alternating pairs against c58aa75, outcome equal (completed, the repair filed):

| | before | after |
|---|---|---|
| messages (during noise) | 3 (0) | 3 (0) |
| message bytes | 1919 | 1610 |
| first, largest resumed | 786, 577 | 602, 539 |
| text repeated across messages, bytes | 351 | 0 |
| factorium calls, Rex calls, engine starts | 43, 62, 0 | 43, 62, 0 |
| wall seconds | 2 to 3 | 2 |

## Reproducer

`moon test --target native cmd/main/story_wbtest.mbt`: a Chinese and an English replay of twelve updates. Both fail at c58aa75, the news on a comment's second line dropped. `STORY_TRANSCRIPT=FILE` keeps both transcripts.

## Limits and rollback

The tracker line now names a comment's author: a day's digest prepared before the upgrade is not prepared again, and its changes go to the next. Refusal reasons stay English, quoted. Roll back by a revert; the store, history and scheduling are unchanged.
