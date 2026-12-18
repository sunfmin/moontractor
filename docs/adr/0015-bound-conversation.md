# Work in the bound conversation; review alone in a Rex terminal

Moon Tractor started agents of its own: main sessions (ADR 0011), headless turns for unbound mandates, ephemeral reviews, accounts picked by stablehand. Each turn was told to stay read-only. The owner wants one conversation, the one that made the mandate, and a separate agent only to review, in sight.

## Decision

Moon Tractor starts no agent for ordinary work. A mandate with no verified origin is kept, read and bound, but runs and queues nothing. Its plan names why and `runner bind ID`, run in the conversation that should take its turns. Unbind parks it. Codex, Claude Code and agy origins all take turns (ADR 0018).

A bound turn asks no read-only step: the agent works under its project's rules and the person's scope. A conversation told otherwise before hears once that it no longer holds.

Only a review phase with a bound, reachable origin starts a reviewer: one `rex run` in the origin's session, labelled `moontractor review ID turn N`, without focus. `codex exec --ephemeral --sandbox read-only` reviews the evidence alone, in the origin's directory, and its Codex home for a Codex origin. The runner applies its answer once, and the origin hears it on its next turn. A reviewer's block is never an origin. Status names each with `rex block focus`.

A launch Rex refuses starts nothing and is tried in a minute. One with no receipt is found by its label, never started twice. A reviewer closed unanswered, or past its lifetime (`--seconds`, else 30 minutes), ends; its review waits for a new signal. A pause, steer, stop, rebind or closed origin discards its answer and closes its terminal.

The upgrade ends engine sessions, keeping their history, and drops capacity readings.

## Measured on this host

`scripts/launch-bench.sh`, one workload with stand-ins:

| | 0fa7783 | this |
|---|---|---|
| engines started | 3 | 0 |
| Rex reviewers | 0 | 1 |
| unbound, then unbind | headless turns | idle |
| messages to the origin | 3 | 3 |

`scripts/review-rex-proof.sh` on a disposable Rex 1.0.1 server: launched in 0.37 s, found by its label while it ran, applied 3.8 s later, told once, no terminal left. A refused launch answered in 0.27 s and started none.

## Limits and rollback

No real reviewer ran: no model call. A `rex server run` server tells whoami no block's location; the proof fills it in. An older binary refuses the newer store: roll back by a revert that keeps the migration. To withdraw reviews, defer them, keeping bindings, history and grants; never restore hidden engines.

## Reproducer

`moon test --target native cmd/main/bound_wbtest.mbt`: its first four tests failed at 0fa7783. Every trial fails on a start of stablehand, claude or `codex exec` outside a reviewer's terminal.
