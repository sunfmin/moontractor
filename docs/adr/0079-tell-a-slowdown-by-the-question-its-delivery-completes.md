# Tell a slowdown by the question its delivery completes

Extends ADRs 0026, 0027 and 0077. A slow-operation question can be typed on four slow calls in a row. The check its delivery makes is a call of the same operation: slow, it was the fifth, a slowdown opened, and the next pass asked the origin about the same four calls again.

## Decision

1. A slowdown whose fifth slow call is the first after a slow-operation question was typed, one or more of the other four among the calls it was asked of, is told by that question: no alert follows.
2. It opens as any other. Its five calls, baseline, episode and earlier told observation are kept, and it ends after 3 calls under the threshold. Told, it is under ADR 0077: a later slowdown is told anew.
3. A question refused, or only maybe typed, tells no slowdown: its alert goes out. Nor does one about another operation or answer size, or about earlier calls alone.
4. The pending choice counts, in `said.asked_of`, the calls of its condition since it was chosen. Nothing migrates, and no threshold or cadence changes.

## Considered options

Leaving the delivery's check unsampled loses the fifth reading. Muting every slowdown for a time after a question hides later ones.

A slowdown whose fifth call comes later than the delivery's is still told: it holds a call the question neither saw nor made.

## Measured

`PAD=1 scripts/recover-bench.sh BINARY tests/standins CALLS`, release builds of 0.1.64 and this change, ten runs at once. After a told slowdown and a recovery, four slow passes, the question typed in the fourth:

| then | alerts after the question | Rex calls | s |
|---|---|---|---|
| delivery slow | 1→0 | 39→37 | 11, 11 |
| delivery slow, one more slow | 1→0 | 39→37 | 11, 11 |
| delivery fast | 0 | 37 | 10, 10 |
| delivery fast, one more slow | 0 | 37 | 11, 11 |
| delivery slow, recovered, 5 slow | 2→1 | 49→47 | 15, 15 |

Every run asked the question once, told the installation once, its wait kept, and started no model. The five samples and the baseline were kept in each slow delivery.

## Rollback

A revert ignores the count, and alerts after such a question again.
