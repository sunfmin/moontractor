# Return each wake to the conversation that created the mandate

The owner wants a mandate's progress where it was made: the agent conversation in a Rex block. The person sees each wake there, answers, and keeps working in that context.

## Decision

A mandate created in Rex is bound to its conversation: host, block, engine and conversation id, verified by `rex whoami`. A binding is identity only: enrollment and grants stay apart. No origin is guessed for an older mandate. `runner bind` and `unbind` change it.

A due turn of a bound mandate is delivered to its origin, never to an engine the runner starts. A queued message is not a receipt: the turn stays held until `runner answer` brings its report from that block and conversation, with its token, once. The runner applies it under its own lease, revision and shown grant.

Closure is "not found" for the block's full id on the verified host. Then its mandate stops as `mandate stop` does. A closure of an origin since rebound stops nothing.

A turn is queued only while the block shows that conversation. Its foreground program must be the engine, and that process's title must name the thread: Codex's `thread-id` title item. Else nothing is sent. Create, bind and a watch read the title too: status warns, `shown` apart from `delivers`.

## Measured on this host

Codex-cli 0.179.0, `codex queue --thread T` in a disposable Rex TUI:

| Case | Exit | In the block |
|---|---|---|
| idle | 0, under 1 s | answered in 2 s |
| draft in the composer | 0 | ran; draft kept |
| busy, 20 s turn | 0 | ran after it |
| no such thread | 1 | nothing |
| old thread after `/new` | 0 | ran unseen |

`stablehand run` adds a flag queue refuses, so `codex` runs alone. Rex 1.0.1 `block inspect`: 0 live, 3 closed or session killed, 4 server down. A live block under a dead session's scope gives 3 too. End to end, a wake was delivered in 0.3 s, answered in 10 s, verified, with no runner engine. Close to stop took 1.6 s, and restart to stop 0.07 s.

Rex `block call title` answers the title and its setter's pid. Codex's `thread-id` item shows 29 of 36 characters, then "...", renamed at `/new` and `/resume`. Codex names it nowhere else. End to end: shown, delivered in 0.99 s and answered in sight; after `/new`, deferred in 0.91 s, its rollout unchanged 20 s on; resumed, one turn in 0.80 s.

## Known gaps

Nothing delivers into a live Claude Code TUI: `--bg --resume` copies a running session, and typing can clobber a draft. Rex reads no session id of it. Its mandates wait until unbound. A Codex TUI without `thread-id` in its title defers every wake. A switch between the title's read and the queue runs unseen.

## Considered options

Typing into the block (`factorium-rex terminal deliver`) answered `queued` either way, blind to drafts. `rex wait` reports a child's exit, not closure. A separate terminal per mandate was withdrawn.

## Reproducer

`moon test --target native cmd/main/origin_wbtest.mbt service/origin_wbtest.mbt`. The measurements: `codex queue` and `rex block` in disposable sessions.
