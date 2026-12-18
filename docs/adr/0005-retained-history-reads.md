# Read retained history by index

Status, pickup, scheduling and the mandate list run often, some inside the writer lock. History and attempts are kept whole. Reads must not slow down in proportion to that history.

## Decision

Step 4 of the migrations adds two indexes to attempts. The partial index `unfinished` lets schedule and status reach the few unfinished attempts by seek. The covering index `tallied` lets exact totals read index entries instead of rows. The list moves from mandate to mandate by seeks on the `latest` index rather than grouping every brief.

Nothing is cached and nothing is truncated. On the fixtures below, each answer before and after was byte-identical.

## Considered options

A `tally` table kept by triggers would read totals in constant time. It would be a second home for the totals, add about forty lines of trigger arithmetic and appear in `db export`. An independent review advised against it. Totals stay a linear scan of the index, about a quarter of a microsecond per attempt.

## Measurement

The fixture holds 30 enrolled mandates. The short store has 32 history rows and 30 attempts. The long store has 30,032 history rows and 30,000 attempts. Both hold one unresolved hold older than 20 rows, two stale reports and retry and defer counters. Results are release binaries in fresh processes, 21 alternating runs a side after 3 warmups, on a host at 1.5 load per core, as median milliseconds before and after.

| read | short | long |
|---|---|---|
| runner status | 5.5 → 5.7 (p 0.51) | 71.3 → 21.7 (p 6e-7) |
| runner enable (write and status) | 8.7 → 8.4 (p 0.8) | 51.5 → 14.8 (p 3e-8) |
| mandate list | 6.1 → 5.9 (p 0.84) | 7.3 → 5.9 (p 0.013) |
| mandate show | 5.4 → 6.0 (p 0.14) | 5.4 → 5.0 (p 0.26) |

Measured in sqlite3, totals take 13.7 ms with the old plan and 6.9 ms with the covering index. One thousand attempt writes take 26.5 ms before and 30.9 ms after (p 0.14). The first open migrates in about 6 ms on the short store and 35 to 49 ms on the long one. The long store grows from 19,996,672 to 21,319,680 bytes.

Rebuild the fixtures with `scripts/history-fixture.sh BINARY DIR`. Copy `long.db` to `long-after.db` for the new binary, then compare with `uv run scripts/history-bench.py BEFORE:DIR/long.db AFTER:DIR/long-after.db -- runner status | pstack-cli bench compare --runs - --test rank-sum`. Add `--writes` for a command that writes. `service/history_wbtest.mbt` holds the SQLite plan of each read.
