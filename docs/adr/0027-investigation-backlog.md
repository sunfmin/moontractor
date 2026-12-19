# Choose and pace investigations from a durable backlog

Extends ADR 0020. Installed 0.1.20 left a healthy exploring mandate waiting with no lead: a report named one, and nothing else was asked.

## Decision

An ongoing validation mandate explores proactive, evidence-only or off. New enrollments are proactive; older ones keep theirs. `runner explore ID --policy P` sets it in place, keeping origin, evidence, grant, await and history.

A report may name `leads`, each with why, benefit, cost, problem and evidence; `lead` stays one, rated high. They persist in a backlog, 12 open and 100 told. A repeat by problem, or a rewording sharing three quarters of its terms, merges; one told, or about a resolved problem, returns only on new evidence. At capacity the lowest ranked gives way.

One selection, with no model (ADR 0010), picks: a measured anomaly next pass (ADR 0026); else the best queued (new evidence, then twice benefit less cost plus novelty, then oldest, then row) 15 minutes after the last turn if high, 30 if ordinary; else, proactive, a question the mandate's own numbers ground, paced the same by its benefit (ADR 0032; it was 2 hours). None new: quiet.

Three investigations in a row without a finding slow speculative ones to 6 hours; a finding resets it; a deferral or another turn does not. ADRs 0015, 0018, 0020, 0023 and 0024 hold.

## Measured

`CLIENT=C scripts/backlog-bench.sh BINARY tests/standins SCENARIO POLICY [HISTORY]`, 12 simulated hours, no lead, Codex; cf17c6a (its bare `runner explore`, first turn generic) against this change:

| scenario, policy | messages: measured, chosen, generic | Rex calls | growth, bytes | wall ms |
|---|---|---|---|---|
| healthy, proactive | 2: 0,0,1; 5: 0,4,0 | 440; 464 | 20480; 73728 | 15897; 11848 |
| healthy, evidence | 2: 0,0,1; 1: 0,0,0 | 440; 432 | 20480; 16384 | 17950; 11143 |
| slow, proactive | 3: 1,0,1; 5: 1,3,0 | 448; 464 | 36864; 73728 | 23964; 18405 |
| slow, evidence | 3: 1,0,1; 2: 1,0,0 | 448; 440 | 36864; 28672 | 24517; 15346 |
| off, both | 1; 1 | 432 | 8192; 16384 | about 17800; 10001 to 14746 |

Questions came at 2, 4, 6 and 12 hours. With 30,000 retained attempts: 9894 ms. Claude Code and agy stand-ins: the same counts. No model was started by the runner; no live conversation was measured. The first run found proactive mandates unmeasured; fixed.

## Reproducer

`moon test --target native cmd/main/backlog_wbtest.mbt` fails at cf17c6a.

## Rollback

`runner explore ID --policy evidence` or `--off`; a revert keeps the migration (ADR 0014).
