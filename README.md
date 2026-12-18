# Moon Tractor

Moon Tractor keeps an owner's request, the agent's interpretation and the evidence for each acceptance criterion in local SQLite. A new session can pick up the current brief or read earlier reports. The agent does the work and checks the evidence. Manual handoff works offline. For unattended read-only reviews see `moontractor runner --help`. Enroll each mandate explicitly and start a local watcher. Fresh agents require stablehand and access to their engine.

## Use

Build from this checkout with `moon build --target native cmd/main` and run the executable it prints. Start with `moontractor --help` for the manual and `moontractor mandate --help` for a research example.

[The agent skill](skills/moontractor/SKILL.md) points agents to the same manual.

## Develop

Run `./gate.sh` to check a change. See `tide-cli help all` for the build conventions.
