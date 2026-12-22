# Wake a mandate only on evidence, an owner update or its own appointment

On installed 0.1.5 a real ongoing mandate made 13 model calls in under 29 minutes. Most reread the same artifacts while it waited for evidence that was not there. An untimed ongoing wait was turned into exploration and backoff: replies of waiting and unchanged with no timer still took 5 calls in 6 minutes. A real linked comment was read at once, but a timer held it for six hours.

## Decision

Deterministic code decides whether a call is due. A mandate waiting or blocked without a timer of its own calls no one, finite or ongoing. Time passing, backoff, a date change or an unchanged tracker are not reasons to call. New linked evidence or an owner update wakes it, once: a burst coalesces into one wake, and a change that arrives while a turn is in flight wakes the next turn. A restart repeats nothing. Since ADR 0014 only a material change is new linked evidence, an explicit await is checked without a model, and a wait the owner reports is a wait.

`wake_seconds` is a fallback check: new evidence comes before it. With `not_before: true` it is a not-before: evidence waits for it, remembered. Stores from before keep each timed wait as a not-before. A review whose experiment changed nothing is not run again until something new arrives. An explicit timer still calls, as ordinary work. Ready work and an ongoing mandate's next round still back off on unchanged results. The deadline and the other rules of ADR 0003 hold.

Status names why each call is due, or what wakes a waiting mandate (`due_reason`, `wakes_on`), a missing source among them. A steer drops the followed source; the owner follows the right one at the new revision. Knowing a checkout alone makes no link (ADR 0081).

## Considered options

Keeping backoff for ongoing waits bounds calls but still spends them on nothing new. Treating every timer as a not-before keeps evidence from the agent for hours.

## Reproducer

`moon test --target native cmd/main/wake_wbtest.mbt`: no call after the first untimed wait over six minutes and two days, one call at a timer, a linked comment before a fallback check, and one held by a not-before. Both reproductions fail at 1cb1f2c. `scripts/wake-bench.sh BINARY STANDINS` runs one fixed workload on two binaries, counting calls, process starts, prompt bytes and wake latency.
