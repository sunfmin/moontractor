# Probe a backed-off server once when the local `rex` is replaced

Extends ADR 0037. A refused `rex do` is skipped for up to 16 passes, also after the `rex` this runner runs was replaced by one that supports `do`: on a Rex that gains `do` after 20 refused passes, one visible Codex block's watch first answers in one call at pass 37, 114 Rex processes over 37 passes.

## Decision

1. A failure ADR 0037 learns keeps beside it the local `rex` the failed probe ran: its resolved path, size, and modification and change times. Unknown (not on PATH, unreadable), it keeps none.
2. A pass that skips a server's probe asks it once anyway when a `rex` was kept and the one on PATH now is known and differs. The new one is kept as the hint is taken, so it hints once, whatever its probe meets.
3. That probe's answer ends the record, as any answer does. Its failure, an outage or another host teaches nothing: the failures in a row and the passes left stay as they were.
4. A record from before keeps no `rex` and keeps its schedule. A server that recovers alone, the local file unchanged, waits for the schedule as before.
5. The local `rex` is looked up at most once a pass, only when a skipped record kept one or a failure is learned: no process, timer or model. Host, visibility and closure are checked fresh each pass, as before.

## Considered options

Probing on each pass while a record exists is ADR 0037's cost again. Keeping a version asked of `rex --version` adds a process.

## Measured

`moon test --target native cmd/main/replaced_wbtest.mbt` counts the Rex calls the stand-in answers. One visible block, `do` refused for 20 passes an hour apart (65 calls), then the `rex` file replaced and `do` supported for 17 more: the first pass after the replacement answers in one call, 82 calls in all; 300e89b's schedule answers at pass 37, 114. A replacement that still refuses costs one probe more, and pass 37 still probes.

Cost: the same fixture, each `runner once --wait` under zsh `time`, the runner and its children, six alternating pairs of 300e89b and this change, `rex` unchanged so that both make the same 113 calls. Over the 16 skipped passes, median wall 546.5 against 543.5 ms, CPU 190.0 against 184.5 ms, ranges overlapping.

## Limits and rollback

A replacement that does not change path, size or either time is not seen, nor one made in the pass whose probe was refused, after that probe: it is kept as the one refused. The schedule decides then. To roll back, drop `Hinted` in `fast_checks_now`; the `rex` column can stay.
