# No local quotas unless the owner gives numbers

The owner now wants every mandate and every grant to run without local quotas, not one at a time (ADR 0008). Installed 0.1.5 still restored 8 calls, 120 seconds a call, the 80 percent reserve and 3 writes when a command named no numbers. Its first capacity reading could also stall a usable runner. A fresh Claude Code reading with one stale window deferred every turn while a Codex window at 19 percent stood ready.

## Decision

`runner enable ID` with no numbers holds no count of calls, no timer on a call and no 80 percent reserve. `runner grant ID --checkout C --revision N` with no `--writes` holds no count of writes. Enabling or granting again with no numbers does the same. `--unlimited` stays an explicit synonym of either.

`--budget` and `--seconds` together opt a mandate back into a count, a timer and the reserve. One without the other is refused, so a missing number never brings in a limit nobody chose. `--writes` opts a grant into a count. Numbers beside `--unlimited`, a count below 1, or a timer outside 1 to 900 seconds are refused and change nothing. Each stored choice stands until the owner changes it, a spent zero among them. Neither enables a mandate nor grants writes. Every other rule of ADR 0003, 0007 and 0008 holds.

When stablehand's pick is unusable, the runner asks for the other engine once. Unusable means a missing, old or stale reading, or a window at the policy's stop. The second pick names that engine alone, under the same stop percent, and its account's own reading is judged the same way. No usable reading defers, under the first candidate's reason. A usable first pick asks nothing more. Diagnose and a turn share this decision. A failed call never switches accounts.

## Considered options

Keeping the numbers and repeating `--unlimited` at every enable left the default the owner no longer wants. Filling a missing `--seconds` or `--budget` with the old default adds a limit that was not chosen. Forcing a refresh of Claude Code readings costs a paid turn, and trusting a stale window risks a real limit.

## Reproducer

`moon test --target native cmd/main/defaults_wbtest.mbt` covers plain, explicit and refused options and stored choices across restarts. It drives both engines' stand-ins through each stale-first order, no viable engine and an ordinary first pick. It counts probes and the one engine call each pass.
