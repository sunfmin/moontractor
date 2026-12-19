# Type every wake into its origin through one Rex delivery

The owner wants Codex, Claude Code and agy conversations to take their wakes the same way. ADR 0013 queued to Codex only, and Claude Code and agy origins stayed parked. The owner accepts the risk to a draft.

## Decision

Every turn to a bound origin is typed into its block by `factorium-rex terminal deliver --handle BLOCK --text=MESSAGE`, with FACTORIUM_REX_SERVER set to the bound server. The message is one argument, newlines and all, then one Enter. Moon Tractor sends no interrupt, reads or clears nothing in the input box, and starts no agent. `codex queue` is gone.

`submitted` and `queued` say only that the text was typed. The turn stays `delivered` until `runner answer` comes from that block and conversation, once (ADR 0013). A refusal with nothing typed keeps the update and retries after 1 minute, then 2, then waits for a signal. A refusal for a block Rex no longer holds counts as closure. A delivery with no answer is uncertain and is never sent again.

Before typing, the block must show that very conversation, read from the client's own signal, with no model call:

- Codex: `CODEX_THREAD_ID`, and the thread in its title's `thread-id` item.
- Claude Code: `CLAUDE_CODE_SESSION_ID`, and sessions/PID.json of a foreground-group process naming it.
- agy: `ANTIGRAVITY_CONVERSATION_ID`, and such a process holding presence/ID.lock or conversations/ID.db open, and no other conversation's.

Anything else defers, sending nothing: a shell, another program or conversation, or an unverifiable server. The last two are read by `lsof`, so only for a local Rex server.

## Measured on this host

Rex 1.0.1, factorium-rex 0.1.28. The proof (`scripts/deliver-rex-proof.sh`) runs on a disposable server, with one `rex new` block per engine:

| | codex | claude-code | agy |
|---|---|---|---|
| idle, typed in | 1.55 s | 1.63 s | 1.69 s |
| busy, typed in | 1.37 s | 1.61 s | 1.64 s |
| switched / outage / closed | deferred 0.16 / 0.08 / stopped 0.12 s | 0.31 / 0.08 / 0.15 s | 0.32 / 0.08 / 0.12 s |
| sends, Enters | 5, 5 | 5, 5 | 5, 5 |
| answers applied | 4 | 4 | 4 |

Each message arrived whole and once, after a draft. Repeated and cross-engine answers were refused (exit 20). A lost reply stayed uncertain and was not sent again. Shell in front: deferred in 0.32 s, 0 sends. Engines started: 0. At base 0704571 the proof fails: `undelivered`.

Verified: Claude Code 2.1.352's sessions/PID.json `sessionId` equals its `CLAUDE_CODE_SESSION_ID`. agy 1.6.0's binary sets `ANTIGRAVITY_CONVERSATION_ID=` for its commands and keeps conversations/ID.db.

## Limits

These were simulated, with no account or model: the agents, Codex's title (ADR 0013) and a disposable server's whoami. A live agy holds presence/ID.lock open; its db only in turns. A switch between the check and the typing goes unseen. A draft may be lost or sent with the message.

## Reproducer

`scripts/deliver-rex-proof.sh _build/native/release/build/cmd/main/main.exe` and `moon test --target native cmd/main/origin_wbtest.mbt`.
