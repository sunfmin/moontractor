# Resolve problems verified together in one report

On installed 0.1.17 a report named one `problem` and one `resolved` flag (ADR 0020). One verification run of `moontractor-self` verified three open problems; its report resolved only the row it named, and two more origin deliveries recorded the rest, 48 s between first and last. With stand-ins the three deliveries took 0.380 s, one took 0.142 s.

## Decision

A report of an exploring turn may hold `resolved_problems`, a list of `{"problem","fact"}`: each a problem an earlier turn named, resolved with evidence of its own. It is the one list a report may hold; each entry keeps only those two strings. Each row becomes resolved with its entry's fact, its failures cleared. The single `problem` with `resolved:true` stays as it was.

A list that could resolve something falsely refuses the whole report, which the origin corrects once (ADR 0012): not a nonempty list, an entry without a name or a nonblank fact, a name twice, one fact for two problems, a name no earlier turn gave, `failed` beside it, the report's own `problem` listed but not resolved, or a turn that does not explore. Code never infers a resolution from prose, a closed ticket or a shared release. Other problems, waits, awaits, reviews, the tracker grant and the criteria are untouched; a resolution is progress, as before.

## Measured

`cmd/main/resolutions_wbtest.mbt`'s mandate with stand-ins: three open problems and a waiting linked check, all three verified together. Three runs each:

| | one problem a report | `resolved_problems` |
|---|---|---|
| origin deliveries | 3 | 1 |
| elapsed | 515 to 732 ms | 166 to 192 ms |
| next pass | idle, no message, review or tracker write | the same |

No live conversation was measured.

## Reproducer

`moon test --target native cmd/main/resolutions_wbtest.mbt` fails at 06a0df2: the list resolves nothing, and incomplete or conflicting lists are not refused.

## Rollback

A revert: the list is then ignored, as at 06a0df2. The store is unchanged.
