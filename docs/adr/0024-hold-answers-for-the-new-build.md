# Hold an answer an older runner build would apply as it does

ADR 0019 names an older build still driving the runner, but `runner answer` from the new CLI left the answer for that runner to apply. Installed 0.1.19 watched an exploring mandate; c946ea3 answered its delivered turn with an `installed:` await and a lead. 0.1.19 applied it as it did, a 900 s exploration and no lead, after ADR 0023's migration had run. Once the owner restarted on c946ea3, it typed that exploration into a working block, and the lead was never named.

## Decision

While a running job's build is not the answering binary's, `runner answer` keeps the report as `held`: received once, applied by no runner. It says so, naming that build and the owner's `runner stop`, then `runner start`; status's `upgrade` names each held turn. A job of this build, as it records itself and no other build still runs, applies each held answer once, by its usual checks. Nothing restarts on its own and no turn is typed again. With every runner on this build, or none running, an answer is applied as before.

## Measured

`runner start` of installed 0.1.19 delivered turn 1 (in 0.13 to 0.15 s), then the build named answered. After it, `runner once` passes for 4 simulated hours: block working until 1200 s, the tool installed at 7200 s, stand-ins of `tests/standins`.

| report answered | c946ea3 | this change |
|---|---|---|
| 0.1.19 running, with lead | applied by 0.1.19; 900 s: exploration typed into the working block; lead 0 | held; 900 s deferred; 1200 s: lead once |
| 0.1.19 running, no lead | applied by 0.1.19; 900 s: exploration typed into the working block | held; nothing typed |
| 0.1.19 stopped first, lead | 900 s deferred; 1200 s: lead once | the same |
| by 0.1.19, before the upgrade | applied, lead dropped; nothing typed | the same |

Every case: the installation told once at 7200 s, the report applied once, a second answer refused (exit 20). Held to applied took the first pass, 60 to 72 ms. Engines started: 0.

## Reproducer

`moon test --target native cmd/main/handover_wbtest.mbt` fails at c946ea3: the answer is taken as `answered`.
