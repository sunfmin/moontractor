# Keep every landing, list the newest twenty

Extends ADRs 0044, 0051 and 0053. A mandate kept its newest 20 landings, and both rules of ambiguity read only those. On 0.1.54, issue 1 of one checkout landed and was verified, then 19 others, then issue 1 of another: the answer "Verified #1" covered that one, untested, as the 21st landing had deleted the first. With 20 landings the same answer left it open. Seven digits two commits share did the same.

## Decision

1. Every landing of a mandate stays kept, with its coverage. A number or digits are ambiguous by all of those seen by the time of the report, seen together or never.
2. A reconsideration still lists, and a report still covers, only among the newest 20: an older one is asked no more.
3. A report that names a listed landing reads the landings of its number and of its first seven digits, each by an index: no pass reads the whole record, nor any report.
4. At upgrade, a mandate keeping 20 landings gets back each deleted one the store still proves, as seen before the oldest kept: one a kept reconsideration showed, or one a turn's linked evidence showed landed after an earlier turn's showed it not done. Coverage of a landing sharing a number with another checkout's put back, or seven digits with another commit's, is judged again, once, by ADRs 0051 and 0053. A confirmation of its own stays; no report changes.

## Limits

What nothing proves stays as it was: a landing no question showed among its first three and no two turns told of, or whose question is no longer among the newest 100 kept; a commit kept by less than its 40 digits; an issue first seen landed, which is a baseline (ADR 0044). Coverage it made false stays.

## Considered options

A larger window moves the edge. Keeping only the numbers and digits pushed out is a second record of the same landings, and cannot tell a commit named by eight digits. A row a landing is small beside its reports, all kept.

## Measured

`scripts/evicted-bench.sh OLD NEW tests/standins OTHERS SAYS`: whether the answer covers the later landing. Released 0.1.54, this change, and a store 0.1.54 left, upgraded:

| answer, landings | 0.1.54 | this | upgraded |
|---|---|---|---|
| Verified #1, 20 | no | no | no |
| Verified #1, 21 or 22 | yes | no | no |
| Verified abcdef1, 21 | yes | no | no |
| its full name, 22 | | yes | yes |

Open, it is in the next question. Calls are equal: 22 Rex, 276 to 300 tracker, no model, one message for the installation, none for three restarts. With 20000 more reports, and as many old landings here, three runs each: 8.4 s and 8.4 s, 31 Rex and 384 tracker calls either.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt cmd/main/reconsider_wbtest.mbt` fails at 3d96c84.

## Rollback

A revert that keeps the step: the next landing prunes to 20 again.
