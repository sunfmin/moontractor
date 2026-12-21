# Seven digits name one whole commit

Moontractor#115. Extends ADR 0048. Its legacy rule counted landings, not commits: a reconsideration 0.1.43 told on seven digits for one issue's commit, the same commit landed again under a second issue, was asked again on 0.1.44, either side of the upgrade, with no new code. And a report's digits covered each landing they began: an answer naming the first issue and the digits it was shown, which a distinct commit of a second issue shares, covered the second too, so copying the shown label dropped its check.

## Decision

1. Digits of a commit, seven or more, in either case, stand for one whole commit when, among the landings of the mandate they are read against, those whose commit they begin, or that begin them, are one whole commit (in either case), under however many issues.
2. Evidence a build from before kept, seven digits a commit, stays told while each stands for one whole commit among the kept landings; a second commit sharing them makes them ambiguous, and the change is asked again.
3. A report covers by commit only digits that stand for one whole commit among the landings seen by then, and covers each landing of it; digits two distinct commits share cover neither. An issue the report names still covers its own landing. A landing from before is judged by the same rule from every report since it landed (ADR 0048).
4. Coverage a build from before kept for a landing whose seven digits begin another whole commit kept is judged by rule 3 once more, at upgrade (moontractor#116); the rest is kept.

## Considered options

Covering the landings of each commit the digits begin drops a check unseen. Asking about the newest landing of ambiguous digits guesses which commit the report meant.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt` fails at e9797f2.

## Rollback

A revert: told evidence and kept coverage stay as written, repaired coverage too; ambiguous digits cover again, and a commit landed under two issues is asked again once.
