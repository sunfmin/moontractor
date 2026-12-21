# Back off a refused fast check, per server, for a bounded number of passes

The one-call watch of a Codex origin (`rex do`) was tried on every watch, and a failure fell back to whoami, inspect and title. Against a Rex that refuses `do`, one live block cost 4 calls a pass where 0.1.36 spent 3: 40 against 30 over ten `runner once --wait` passes an hour apart.

## Decision

1. A `rex do` refused, timed out or answering no JSON is a failure of that server only when the same pass's whoami names the bound host. A server down or another host at the endpoint teaches nothing, and the next pass probes again.
2. After the n-th failure in a row, the server's origins skip the probe for 2^(n-1) passes, at most 16. A failure in a pass also spares that server's later origins in the same pass. Each skipped pass checks as before: whoami, inspect, title.
3. Any answer `do` gives (the title, another host, a block not there) ends the record. The next probe after support returns, or after an upgrade, brings back the one call.
4. Only the failures in a row and the passes left are kept, in `fast_checks` by server and host, across restarts. A host, title, visibility or liveness verdict is never kept from a pass: closure and delivery are judged as before.

No timer, model or version process is added: a skip is spent by the pass itself.

## Considered options

Retrying every pass costs a failed process each one. An unsupported verdict kept forever hides an upgrade. A time-based backoff short enough for a resident runner's two-second passes would let hourly `once` passes probe every time.

## Measured

`moon test --target native -p cmd/main -f '*rex do*'` counts every Rex call the stand-in answers. With one refused block, ten passes an hour apart make 33 calls, against 40 before: probes at passes 1, 3 and 6, and 3 calls on every other pass. At the 16-pass cap, the one call comes back on the 17th pass after `do` answers again. Two blocks on one refused server cost one probe in a pass, not two. A healthy block stays at one call.

## Limits and rollback

A Rex that gains `do` waits at most 16 passes: about 32 s for a resident runner, 16 runs for `once`. To roll back, drop the skip in `watch_origins`. The table can stay.
