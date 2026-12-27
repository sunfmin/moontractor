# Follow a crew and offer its director a plan

The owner asks us to “make ringmaster the origin” of work evidence and “make a write a plan a director takes”. A watcher has no director's Rex pane. This replaces the live tracker and notice delivery in ADR 0004 and ADR 0081 and the transport in ADR 0018.

## Decision

Follow a named crew with `--source 'crew:TITLE'`. Read `ringmaster changes --json` before the first `ringmaster log --crew TITLE --json`. Keep the cursor with the observation. On later ticks ask for changes since that cursor, reread affected crews, and recover an expired cursor with a fresh read. A failed read stays pending. The first whole read sets a baseline.

An ask, a worker that needs help or a new report wakes an enrolled mandate. A worker report is evidence to check. It proves neither a merge nor an installation. The mandate's own origin remains its verified conversation. Rex writes a bracketed paste and one Enter to its bound block. Only an answer there confirms receipt.

Keep proposed work locally. A director reads it with `--plan` and chooses whether to pipe it to `ringmaster plan` in their pane. Export starts nothing and acknowledges nothing. Include explicit alerts and requested digests as local handoffs. Ringmaster has no delivery receipts for them. Use GitHub issues for work kept for later.

Keep old jobs, evidence and receipts readable. Never replay a past submission, treat an issue number as a worker id or pass a previous source's cursor to Ringmaster.
