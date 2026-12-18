# One resumable main session per mandate

Each call used to start a fresh, discarded conversation (`codex exec --ephemeral`, `claude -p --no-session-persistence`). It saw six requests and three results, and reread the rest. The owner wants each mandate's work to continue in one conversation, reached again on each wake.

## Decision

Moon Tractor keeps one main session per mandate, at most one live (the `live` index). The session starts on its first real turn and is resumed by its explicit id, never `--last` and never a person's. Claude Code takes the id the runner names (`--session-id`, then `--resume`). Codex names its thread (`thread.started`), resumed by `codex exec --sandbox read-only resume ID`. A reply must carry the id asked for. Each turn runs in the directory the session began in, under the same sandbox or disabled tools.

A new session gets the instructions and the store's checkpoint. A resumed one gets a delta: trigger, the current brief, new evidence, the grant it holds now and anything pending. An independent review runs outside it, ephemeral, with one question and the evidence, no tracker and no history. Its answer goes to the main session once.

The store stays the authority, and the session is replaceable. A steer, stop, disable or reset closes it. So do a lost reply, a session its engine no longer has, another engine or account, and a context past half its window. Codex reports no window: 24 turns stand in. The next turn starts a new session from the checkpoint. A missing session ran no turn and is not charged. Leases, holds on uncertain work, revocation and quotas are ADR 0003's and ADR 0009's, unchanged.

## Verified on this host

On codex-cli 0.179.0 and Claude Code 2.1.352, a resumed turn recalled the first. Its id matched, and Codex's read-only sandbox refused a write. A missing session exits 1, prints nothing on stdout and names itself on stderr. That is the only failure read as missing.

## Considered options

A long-lived interpreter keeps a process busy between wakes. A fresh context every turn rereads the same artifacts. Resuming the latest session could reach a person's.

## Reproducer

`moon test --target native cmd/main/session_wbtest.mbt` drives both engines' stand-ins. It covers a delta to the same session, nine turns in one session, a review returning once, steer, reset, missing session, lost reply, rollover and evidence during a turn.
