# Ask of every change read before it is typed

Extends ADRs 0044, 0055 and 0065. A reconsideration kept the text and evidence it was chosen with. On 0.1.56 a change landed, its question was put off 5 minutes for a busy block, and a second change read 2 minutes later was left out: it was asked about by itself, or, with the first not confirmed, both were asked about again. A question waiting out its pace did the same.

## Decision

1. A reconsideration is asked of every eligible change read by the time it is typed, not only those read when it was chosen.
2. Its message, question, reason and evidence change together, in the transaction that writes the message. What is read after that is a later question's.
3. Its time and rank stay as chosen.
4. It still shows the newest three; an older one it leaves out stays unseen, is counted and named as of then (ADR 0065), and is asked about by ADR 0055.
5. One of an optimization that is no longer the last is typed as chosen.
6. One whose source was last read in part, or not at all, is not typed: nothing is due until the reads each minute, no more of them than before, find it whole. Then 1 to 4 hold. What the mandate is otherwise woken for goes on.
7. A selection made while the source is read in part, that finds nothing else, is made again at the next whole read.

Until it is typed, `runner status` shows it as chosen; while it waits for a whole read, `unread` names the source and `due_reason` says so.

Point 6 replaces typing it as chosen, which asked again of a change already asked about: a landing the failed read hid came as a second question.

## Considered options

Refreshing as each landing is read writes a question nobody may be told, and misses one read between the claim and the message. Choosing again at each pass judges every waiting question on idle passes, and could move its time. Waiting for more changes delays the first.

## Measured

`scripts/reconsider-bench.sh BINARY tests/standins CASE`, 9 simulated days; released 0.1.56→this change, one run each, all at once. `deferred`: a second commit is read while the block is busy; `changed`: one commit.

| case | reconsiderations | messages | Rex | tracker | wall, s | CPU, s |
|---|---|---|---|---|---|---|
| deferred | 2→1 | 5→4 | 391→385 | 734→732 | 97.7→97.7 | 11.2→11.1 |
| changed | 1→1 | 4→4 | 379→379 | 728→728 | 97.1→96.8 | 11.0→11.1 |

No run started a model.

Point 6: `scripts/unread-bench.sh BINARY tests/standins CASE ANSWER`, release builds, 8115e42→this change, one run each, four at once. One change lands, `goal show` fails before or after the question is chosen, and 10 min on both changes are read.

| fails, answer | questions, at s | turns | Rex | tracker | wall, s |
|---|---|---|---|---|---|
| after, confirmed | first at 300, second at 22800→both at 600 | 2→1 | 66→60 | 188→186 | 33.4→32.4 |
| after, silent | first at 300, both at 22800→both at 600 | 2→1 | 66→60 | 188→186 | 33.5→32.7 |
| before, confirmed | both at 600, as before | 1→1 | 55→55 | 186→186 | 32.3→31.7 |
| before, silent | both at 600, as before | 1→1 | 55→55 | 186→186 | 31.8→32.1 |

A source that never reads whole again keeps the question waiting, shown in status, until its mandate follows another.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt cmd/main/reconsider_wbtest.mbt` fails at 3a64850.

## Rollback

A revert types what was chosen; nothing migrates.
