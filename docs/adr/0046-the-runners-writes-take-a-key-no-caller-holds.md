# The runner's writes take a key no caller holds

Moontractor#108. A turn's answer was kept under the history key `runner-N`, its finish under `runner-N-finish`: keys any `mandate report --key` may name. On installed 0.1.40 an owner's report under `runner-2`, or a stale one, got turn 2's valid answer rejected as `key already used`, kept by correction turn 3; under `runner-3` then `runner-2`, never kept; under `runner-2-finish`, no round.

The friction question (ADR 0045) read an owner's report under `runner-N` as turn N's.

## Decision

1. A write moontractor makes itself, a turn's answer and finish and an origin's closing stop, takes its usual key when no row of the mandate holds it, else the first of `KEY.2`, `KEY.3`… none holds. A caller's key, retry and conflict are unchanged: the same request answers unchanged, another is refused `key already used`.
2. `history.turn` names the turn that wrote a row; it is NULL for the owner's and every other write. Provenance is read from it, never from a key.
3. On upgrade, a row under `runner-N` or `runner-N-finish` is turn N's when that turn of the mandate was not rejected; an owner's write under such a key, which rejected the turn's own, stays the owner's. Nothing else of a row changes.

## Considered options

Refusing `--key runner-…` leaves the rows already under such keys in the way. Rebuilding `history` without `UNIQUE(id, key)` rewrites every row.

## Measured

`scripts/keys-bench.sh BINARY tests/standins CASE [MAKER]`: 6 simulated hours, a pass every 5 minutes, each its own process. Installed 0.1.40 → this change, fresh; a store 0.1.40 made, upgraded, answered as the fresh one.

| case | first answer | check 2 by | rounds | corrections | rejected | refusal questions | turns delivered | Rex calls |
|---|---|---|---|---|---|---|---|---|
| ordinary (`fix-1`) | verified→verified | turn 2 | 1→1 | 0→0 | 0→0 | 0→0 | 4→4 | 97→97 |
| one (`runner-2`) | rejected→verified | turn 3→turn 2 | 1→1 | 1→0 | 1→0 | 1→0 | 6→4 | 109→97 |
| two (`runner-3`, then `runner-2`) | rejected→verified | none→turn 2 | 0→1 | 1→0 | 2→0 | 0→0 | 2→4 | 85→97 |
| stale (stale report under `runner-2`) | rejected→verified | turn 3→turn 2 | 1→1 | 1→0 | 1→0 | 1→0 | 6→4 | 109→97 |
| other (another mandate's `runner-2`) | verified→verified | turn 2 | 1→1 | 0→0 | 0→0 | 0→0 | 4→4 | 97→97 |
| finish (stale report under `runner-2-finish`) | progress→verified | turn 2 | 0→1 | 1→0 | 0→0 | 0→0 | 2→4 | 85→97 |

In every run the owner's rows stayed as written, each retry answered unchanged, another request under its key was refused. Fewer turns and calls before are a stuck mandate.

## Reproducer

`moon test --target native service/pass_wbtest.mbt service/friction_wbtest.mbt` fails at 3c4a77e.

## Rollback

A revert. `history.turn` stays, unread; rows under `KEY.2` stay as kept.
