# Decide a due question in one fresh Rex call

Extends ADRs 0020 and 0037. A pass watches a healthy Codex block in one `rex do`. A question then due asked the block afresh in four more: whoami, inspect, program status and title. A busy block defers the question every five minutes, and paid them each time.

## Decision

1. A due question on a Codex origin is decided by one `rex do` of its own, a constant Lua script given the bound host, session and block as data. It names the host first, and only on the bound one reads the block's program status, then its title.
2. The answer is judged by the rules the four calls are: codex in front, its process the one that set the title, the title naming the thread, then busy or free.
3. The watch's answer is never used for it: what changed since the watch is seen before anything is typed.
4. Any other answer (refused, no JSON, a part missing, another host, a block not there or moved) is no verdict, and the four calls decide as before. Only the verified host's unscoped inspect confirms a closure.
5. While a server has a record of refusing `rex do` (ADR 0037), it is not asked. A failure here writes no such record: the next watch probes for itself.

Other turns, reviews, Claude Code and agy are asked as before.

## Considered options

Reusing the watch's verdict saves the last call too, but types into a conversation switched since. Looking less often delays the question once the block is free.

## Measured

`scripts/sight-parity.sh SERVER SESSION BLOCK`, read-only on Rex 1.0.1 and one live idle Codex block, 21 alternating pairs: the same decision in all 21.

| a decision, median | four calls | one call |
|---|---|---|
| wall, s | 0.1228 | 0.0287 |
| client CPU, s | 0.1082 | 0.0265 |
| answer bytes | 104755 | 515 |
| processes | 4 | 1 |

`scripts/architecture-bench.sh BINARY tests/standins busy`, 0.1.62 and this change built alike, five alternating pairs: 205→118 Rex calls in every run, 3 fewer for each of 29 decisions. The 3 messages, the installation told once and no model started are the same. Its wall and CPU show no difference past the host's noise: medians 7719→8122 ms and 1704→1671 ms, the stand-ins being short shell scripts.

By the change made after the watch, in calls of a pass, the watch's among them:

| case | before | now |
|---|---|---|
| busy, free, another conversation or title setter | 5 | 2 |
| another app, a shell | 4 | 2 |
| closed | 3 | 4 |
| another host, disconnected | 2 | 3 |
| moved, refused, no JSON, a part missing | 5 | 6 |
| already refused, backed off | as before | as before |

## Limits

An answer that gives no verdict costs one call more than before. A switch between the decision and the typing still goes unseen (ADR 0018).

## Reproducer

`moon test --target native cmd/main/sight_wbtest.mbt`.

## Rollback

Drop the `rex do` in `sight`: the four calls remain. Nothing is stored.
