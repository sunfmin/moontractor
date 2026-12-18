# Require outcome evidence to finish a round

A ticket can close without delivering its outcome. The agent checks the result directly and attests to a test, measurement or observation with a finding and a reference. Offline operation leaves the contents of that reference for the agent to inspect.

Finishing requires evidence for every criterion in the current direction. Success closes finite work and starts a fresh round for ongoing work. A time box requires a deadline. At the cutoff, unfinished work expires, including paused work. The next read evaluates the deadline against the local clock so no scheduler is needed.

## Considered options

Inferring completion from issue counts loses work outside a tracker. Automatically reading evidence would require access the owner may have withheld.

## Measurement

Run `moon test --target native cmd/main/mandate_wbtest.mbt -f 'every criterion*'` to check validation and round counts. For a timing comparison run `/usr/bin/time -p` with each command on the same input. Record both real times in seconds, the workload, resource units, quality checks and any unknowns in the report. Keep measurements in history.
