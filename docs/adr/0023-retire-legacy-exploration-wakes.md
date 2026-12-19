# Retire the exploration wakes earlier builds kept on time alone

ADR 0020 now starts no exploration on time alone, but a store keeps the wake an earlier build wrote. Installed 0.1.19, an exploring mandate's answer waiting for `installed:mtfixture>1.0.0` with no timer kept an exploration due 900 s later. Upgraded before it came, the store typed it at the first pass, at 900 or at 960 s, into a working block and an idle one alike. A fresh store typed none in four simulated hours.

## Decision

On upgrade a migration step retires every wake that reason names, due or not, as this build would have written it: a waiting mandate waits for its signal, its await armed; a ready one keeps its time as a backoff. Code decides, by the reason the earlier build wrote, with no model. Enrollment, history, problems, a turn already delivered and its answer, the owner's explorations, leads, timers and installation wakes are kept. How a new lead is scheduled and how an installation is applied are unchanged.

## Measured

A store made by installed 0.1.19, then a pass each 5 minutes for 4 simulated hours, under 93cc0bc and under this change. With stand-ins, each run under a second:

| | 93cc0bc | this change |
|---|---|---|
| first pass at 900 or 960 s, working or idle block: explorations typed, model calls | 1, 2 | 0, 1 |
| installation at 7200 s: turns after it | 1, at 7200 s | 1, at 7200 s |
| installation at the 900 s deadline | told once at 900 s | the same |
| exploration 0.1.19 delivered, answered after the upgrade | applied once, not again | the same |
| the agent's 1800 s timer | due at 1800 s | the same |

No live conversation was measured.

## Reproducer

`moon test --target native cmd/main/legacy_wbtest.mbt` fails at 93cc0bc: the upgraded store types the exploration.

## Rollback

A revert keeps the migration (ADR 0014): a retired wake is not restored.
