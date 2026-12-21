# A bare number covers one checkout's landing

Clarifies ADRs 0044 and 0048. A report that named an issue by its number alone covered each landing with that number. On 0.1.48, the first issue of each of two checkouts landed and one reconsideration listed both; the answer "Verified #1" covered both, so the next landing's question listed neither, though nobody had verified one of them. The number beside the whole commit of one hid the other too.

## Decision

1. A number unqualified, a word of its own (`#1` is no part of `#10` or of another issue named in full), covers a landing only when, among the mandate's landings seen by the time of the report, one checkout has landed that number, however often. Landings already covered count: verifying one in full does not make a later `#1` mean the other.
2. A number two checkouts landed covers neither. An issue named in full covers its own landing, and a commit covers by ADR 0051, beside such a number or not. A number that covered a landing before the second checkout landed it keeps it covered.
3. At upgrade, coverage a build from before kept is judged again, once, by these rules, where another checkout's landing with the same number was seen by then; its reports are read, none changed. The rest is kept, with its time. What it leaves open is asked as ever (ADR 0044): not again on the same open commits, and with the next landing.
4. Landings to judge again are judged when the mandate's next landing is kept, or at its next reconsideration if that comes first, so the newest 20 kept never lose the landing that shows a number ambiguous. Only they are judged: one already judged open stays open.

## Considered options

Taking the number for the landing last asked about, or for the granted checkout's, guesses which was verified. Leaving a covered landing out of the count makes the same words cover more the second time they are sent.

## Reproducer

`moon test --target native service/reconsider_wbtest.mbt cmd/main/reconsider_wbtest.mbt` fails at 893cefa.

## Rollback

A revert: repaired coverage stays as written, and a bare number covers every checkout's landing again.
