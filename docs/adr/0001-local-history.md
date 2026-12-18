# Keep a local history of keyed mandate writes

An agent may lose its terminal during follow-up. The next session needs the latest brief without a conversation, repository or dispatcher. The shared change stream has finite retention. A separate SQLite log preserves requests and their resulting briefs beyond that window.

The writer checks the key and revision under the same SQLite lock as the append. Retrying the same request never appends a second row. Another payload with that key conflicts. A stale report adds history only. A fresh direction replaces the plan and invalidates its validation.

Steering preserves every omitted constraint. Applying creation defaults to a correction could grant validation authority or erase a time limit. The agent must explicitly lift a notification restriction or clear a deadline. The key identifies the submitted request before inheritance, so a retry after further steering cannot reapply the earlier direction.

## Considered options

A mutable row would lose the reasons behind earlier decisions. Replaying the full log on pickup would make the cost grow with history. Indexing the most recent brief trades disk space for a single lookup.

## Measurement

Run `time moon test --target native cmd/main/mandate_wbtest.mbt` for total elapsed time including process starts. The retry and writer tests check history size and cursor movement. To measure retained rows for a local example run `moontractor db export | jq '.tables.history | length'`.
