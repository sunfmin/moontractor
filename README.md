# Moon Tractor

Moon Tractor keeps an owner's request, the agent's interpretation and the evidence for each acceptance criterion in local SQLite. A new session can pick up the current brief or read earlier reports. The agent does the work and checks the evidence. Manual handoff works offline.

For mandates followed unattended see `moontractor runner --help`. Enroll each mandate explicitly with `runner enable`, which starts a local watcher, ended by itself once nothing is left to follow, and proves the first handoff before anything is called followed. On new evidence, an owner update or the agent's own timer the watcher wakes the Rex agent conversation that created the mandate, and starts no agent of its own but an independent reviewer, in a labelled Rex terminal. It needs Rex and factorium-rex, and Codex for reviews; the origin may be Codex, Claude Code or agy.

## Use

Build from this checkout with `moon build --target native cmd/main` and run the executable it prints. Start with `moontractor --help` for the manual and `moontractor mandate --help` for a research example.

[The agent skill](skills/moontractor/SKILL.md) points agents to the same manual.

## Develop

Run `./gate.sh` to check a change. See `tide-cli help all` for the build conventions.
