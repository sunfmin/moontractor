# Return each wake to the conversation that created the mandate

ADR 0011 continued each mandate in a main session the runner started itself. The owner wants a mandate's progress where the person made it: the agent conversation, in a Rex terminal block, that created the mandate. The person sees each wake there, answers, and keeps working in the same context.

## Decision

A mandate created by an agent conversation running in Rex is bound to it: the server's host, the block's session and id, the engine and its conversation id (Codex's `CODEX_THREAD_ID`, Claude Code's `CLAUDE_CODE_SESSION_ID`). `rex whoami` must name the caller's own `REX_BLOCK`, or nothing is bound. A block or a pid alone names no conversation. The binding is identity only: enrollment and tracker grants stay the owner's, apart. Mandates from before have none, and none is guessed. `runner bind` makes the calling conversation the origin, verified the same way, and `runner unbind` ends it: the mandate then runs headless, as ADR 0011 says.

A due turn of a bound mandate goes to its origin, never to an engine the runner starts. It uses the same wake decision and the same delta, delivered once by the engine's own path to that exact conversation. Before delivery the block must be live on its verified server and show the engine. A shell, another program or an unverifiable server defers it a minute, sending nothing. One conversation takes one turn at a time. The message names `runner answer` with the turn and a random token. A queued message is not a receipt. The turn stays held until its answer, which is kept only from that block and conversation, with that token, while that origin is bound, once. The runner applies it as a reply under its own lease, the mandate's revision and the grant the turn was shown, read again. A turn that is never answered stays visible; `runner resolve` gives it up, and is never resent.

Confirmed closure of the origin's block stops its mandate, if active or paused, as `mandate stop` does: history kept, the link withdrawn, the grant revoked, outstanding turns superseded. Closure is "not found" for the block's full id on the server whose `whoami` names the bound host. A watching runner checks every two seconds without a model; a runner started again checks first. A detached client, a busy or replaced chat, a timeout, a failed lookup or a server down is not closure. A closure of an origin since rebound stops nothing, and an ended origin is never checked again.

## Measured on this host

Codex-cli 0.179.0 in a disposable Rex session, `codex queue --thread T --message M` with the thread's `CODEX_HOME`:

| Case | Answer | Seen in the block |
|---|---|---|
| idle | exit 0 in under 1 s, "Queued message …" | shown and answered within 2 s |
| a draft in the composer | exit 0 | ran; the draft stayed unsent |
| busy, a 20 s turn | exit 0 | ran after that turn, not interrupting it |
| no such thread | exit 1, stdout empty, "no rollout found" | nothing |
| old thread after `/new` in the same TUI | exit 0 | nothing: the daemon ran it headless |

`stablehand run` refused `codex queue`: it adds `--dangerously-bypass-approvals-and-sandbox`, which queue rejects. Delivery calls `codex` directly.

Rex 1.0.1, `rex --autostart=false -S SERVER block inspect BLOCK --json`: 0 for a live block, 3 for a closed block or one in a killed session, and 4 with the server down. A live block looked up under a dead session's scope also gives 3, so closure is judged by the full id, unscoped.

## Known gaps

No supported path delivers into a live Claude Code conversation. `claude --bg --resume` starts a copy when the session is running, and typing into the terminal can clobber a draft. A Claude Code origin is bound and waits, saying so, until unbound.

A Codex TUI does not say which thread it shows. After `/new`, a message queued to the old thread runs where the person cannot see it. Its answer, if any, is still held to that thread's identity, and a turn never answered stays visible for the owner to resolve.

## Considered options

Typing into the block (`factorium-rex terminal deliver`) reached the process but answered `queued` either way, and it cannot see a draft. Polling `rex wait` reports a child's exit, not a closed block. A separate terminal per mandate was the earlier idea, which the owner withdrew.

## Reproducer

`moon test --target native cmd/main/origin_wbtest.mbt` drives `rex` and `codex` stand-ins (tests/standins). It covers binding at create, two wakes and an owner update between them, foreign and repeated answers, two mandates on one origin, a lost receipt resolved, a shell, a server down, another host, a refused delivery, closure of an idle, paused, delivered and granted mandate, a late answer, a reopened block, a rebind outliving its old block, a Claude Code origin, and closure seen by a watching runner and by one started again. The measurements above come from `codex queue` and `rex block inspect` in disposable Rex sessions on this host.
