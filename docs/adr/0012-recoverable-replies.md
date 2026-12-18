# A refused report is corrected once in its conversation

On installed 0.1.5 a report that gave `after` alone was rejected. Its due time went absent, no source was linked, and nothing could bring it back but a manual report. A waiting report with `finish: true` and every check recorded did not finish, and nobody told the agent why.

## Decision

The instructions say that `before` and `after` go together, and that `finish` needs status ready and every check. A refused report keeps nothing and names its reason. The runner invents no missing timing, accepts no invalid verification and sends no write from a refused report.

The origin conversation is asked once, on its next turn, to send the report again corrected; that turn is due immediately. It gets the reason and what it sent. A refused finish beside a kept report is told the same way, immediately only when every check is recorded; otherwise on the next wake, which the missing evidence needs anyway. A refused correction, or a refused review, whose reviewer is gone, waits visibly: status names the reason, and new linked evidence or an owner update resumes it with no repair of the store. Uncertain work stays held (ADR 0003).

## Reproducer

`moon test --target native cmd/main/correct_wbtest.mbt`: one correction in the same conversation, a second refusal waiting until the owner reports, and a refused finish completed on the next turn. All three fail at 1cb1f2c.
