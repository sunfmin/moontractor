# Moon Tractor

Moon Tractor keeps an owner's request, the agent's interpretation and the evidence for each acceptance criterion in local SQLite. A new session can pick up the current brief or read earlier reports. The agent does the work and checks the evidence. Manual handoff works offline.

For mandates followed unattended see `moontractor runner --help`. Enroll each mandate explicitly with `runner enable`, which starts a local watcher, ended by itself once nothing is left to follow, and proves the first handoff before anything is called followed. On new evidence, an owner update or the agent's own timer the watcher wakes the Rex agent conversation that created the mandate, and starts no agent of its own but an independent reviewer, in a labelled Rex terminal. It needs Rex and, for reviews, Codex. The origin may be Codex, Claude Code or agy.

## Use

Build from this checkout with `moon build --target native cmd/main` and run the executable it prints. Start with `moontractor --help` for the manual and `moontractor mandate --help` for a research example.

Follow an existing mandate with `moontractor briefing follow index --revision 1 --source 'crew:Index search'`. The watcher reads Ringmaster's changes and crew log. Verify worker reports against the mandate's criteria.

Read proposals with `moontractor runner status --plan` and local briefing handoffs with `moontractor briefing show --plan`. With no tasks, stdout is empty. Only the director runs the pipe in their Rex pane.

```sh
moontractor runner status --plan | ringmaster plan --crew 'Index repairs' --plan-file -
```

After taking the work, record it with `moontractor runner resolve TURN`. Keep work for later in GitHub issues.

[The agent skill](skills/moontractor/SKILL.md) points agents to the same manual.

## Develop

The director works on one branch in one directory, runs `./gate.sh` once and pushes the default branch on green. Only when the owner asks for a release, run `sendoff plan moontractor`. Review the commits, versions, order and any refusals, then run `sendoff run <plan id>`. See `tide-cli help all` for build conventions.
