# One resumable main session per mandate

Superseded by ADR 0015: Moon Tractor starts no engine session.

Each call used to start a fresh, discarded conversation. The owner wanted each mandate's work to continue in one conversation, reached again on each wake.

## What it decided

The runner kept one engine session per mandate, started headless on its first turn and resumed by its explicit id, never `--last`. A steer, stop, reset, lost reply, missing session, other account or a full context ended it, and the next turn started a new one from the store's checkpoint. An independent review ran ephemeral beside it.

## What replaced it

Turns go to the conversation that took the mandate (ADR 0013), and a review runs in a labelled Rex terminal (ADR 0015). The upgrade ends every session this decision started, keeping its turns and history: `runner status` lists them under `sessions`.
