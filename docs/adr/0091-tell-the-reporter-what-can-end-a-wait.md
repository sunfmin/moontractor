# Tell the reporter what can end a wait

On 0.1.80 a proactive mandate had a next step and no followed source. Its conversation reported a wait and heard nothing for over two hours. The request was that “whoever reports a wait or a block on an enrolled mandate learns, in the answer to that very command, whether anything will wake it”. A later `runner status` read came too late.

## Decision

Both `mandate report` and `runner answer` show the scheduler's plan for a wait or block on an enrolled mandate. If only the owner can wake it, the answer names `--status ready`. A deliberate wait stays valid. Naming the owner still allows a scheduled turn or a change in a followed crew to wake the mandate. A wait for an installation needs no followed source.

A manual report reads the plan in the transaction that records the wait. An answer to a delivered turn is queued for the runner (ADR 0024). Preview its application in a savepoint, read the resulting plan and roll the preview back. The pending answer and any questions already taken (ADR 0085) stay. The runner still decides on its pass with fresh evidence and its own clock.

## Considered options

Reading the plan before application would describe the outstanding turn. Guessing from the report would miss a kept await or a question the runner selects as the turn ends. Waiting for the runner would leave a caller driving individual passes without an answer.

Keep appointments and new awaits with the turn that requests them. By ADR 0014 a manual wait calls no one, and by ADR 0041 it starts no exploration. Giving it a timer would change that agreement. A fresh ready report already resumes work.

## Reproducer

`moon test --target native cmd/main/wait_wbtest.mbt`
