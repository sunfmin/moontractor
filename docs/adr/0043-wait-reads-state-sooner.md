# A waiting caller reads only the job's state, sooner at first

`--wait` and `job wait` read the job's state and its events every 20 ms, and throw the events away. A short job, a `runner once` pass of under a second, is done on average 10 ms before its caller sees it: 11.4 ms a pass, 0.42 s over 37 passes, as reported in #103 and reproduced here.

## Decision

A waiter that keeps no events (`job wait`, `--wait`) reads only the state. For its first 2 s it reads it every 10 ms, then every 20 ms as before. Per second it makes as many reads as before in the first 2 s, and half as many after that. `job follow` reads both, every 20 ms, in the same order. Timeouts count the time slept. Detachment, queue ownership and the runner are unchanged. There is no new process and no wake.

## Measured

`scripts/wait-bench.sh BINARY tests/standins`: 20 `runner once --wait` passes with Rex refusing `rex do`, 17 answering it, 7 with the block busy, then `monitor --wait` of 20 and 50 steps of 100 ms and one queued behind another. Nine alternating runs under `factorium worker exclusive` compare 91bc587 (before), this change (after), and state only every 20 ms (slow). Medians:

| group | done-to-exit s before / slow / after | wall s before / after | CPU s before / after |
|---|---|---|---|
| refused, 20 | 0.267 / 0.260 / 0.166 | 1.303 / 1.242 | 0.314 / 0.309 |
| supported, 17 | 0.209 / 0.225 / 0.136 | 1.068 / 1.036 | 0.261 / 0.268 |
| busy, 7 | 0.084 / 0.095 / 0.052 | 0.522 / 0.480 | 0.110 / 0.112 |
| long, 2 s and 5 s | within one 20 ms read, all three | 2.048, 5.059 / 2.043, 5.066 | 0.025, 0.041 / 0.032, 0.044 |

Refused and supported together: median 0.492 s before and 0.302 s after, lower in 7 of 9 pairs. Rex calls and stand-in processes are the same on every side (65, 49, 7). Builds that print each read count, state and events: refused 66+66 before and 106+0 after; supported 53+53 and 82+0; long 50 steps 251+251 and 351+0. Dropping the events alone (slow) saves the reads but not the wait.

## Rollback

Set `QUICK` in `service/service.mbt` to 0 to keep the 20 ms reads without events. A revert restores both reads.
