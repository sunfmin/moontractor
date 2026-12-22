# Ask of slow calls by the size of their answer

Extends ADRs 0027, 0075, 0077 and 0079. Calls are sampled by operation and size class of the answer, but a slow-operation question told rested on its median's power of two alone. Slow calls at another size, later and in the same band, were taken for the ones already asked about, and never reached the origin.

## Decision

1. A slow-operation question rests on its median's power of two and its calls' size class. Each pair is asked of once; the same pair again, or another length within the class, asks nothing more.
2. The question names the size class in both languages, in the words a slowdown uses: the bytes it spans, within which sizes may differ. The class is read from the condition's key. No answer or exact size is kept.
3. A question told before this names no size. At upgrade it stands for each size its operation has 5 samples of by then, the fewest a question needs, so none is asked again; any other size is asked of.
4. One chosen and not yet typed at the upgrade is of the condition it kept, or, from a build that kept none, of each of those sizes.

What a told slowdown covers (ADR 0077), what a question's delivery completes (ADR 0079), and every threshold and pace stay.

## Considered options

Asking anew of every size at upgrade replays what the origin has answered. Letting an old question silence its band for every size, those never sampled among them, needs no step in the store, but keeps the loss until the question is pruned.

The size in the question's key instead makes each size a subject of its own, where it is new evidence of one operation.

## Measured

`STEP=36000 SIZES="234 383" scripts/recover-bench.sh BINARY tests/standins CALLS`, release builds of 0.1.65 and this change, 40 passes 10 simulated hours apart, each its own process, two bursts of six calls 0.65 s slower, never five in a row; the pass each question was typed at:

| slow at | questions | Rex calls | s |
|---|---|---|---|
| 234 B, then 383 B | 13→13, 32 | 51→53 | 13→13 |
| 383 B, then 234 B | 13→13, 32 | 51→53 | 13→12 |
| 234 B alone | 13 | 51 | 9→8 |
| 383 B alone | 32 | 51 | 9→8 |
| 234 B, then 180 B | 13 | 51 | 13→12 |
| none | none | 49 | 4 |

Every run told the installation once, its wait kept until then, made 40 tool probes, told no slowdown and started no model. With `NEXT`, 0.1.65's store taken over between the bursts asked at 32 in both orders, and after both asked nothing more.

## Rollback

An older build refuses the newer store. A revert keeps the step, and asks once more of an operation whose question was told with a size.
