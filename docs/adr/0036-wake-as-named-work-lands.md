# Wake as a goal's member or an issue the next step names lands

Changes ADR 0025, which kept a goal member's landing quiet. On mandate tide-xcode-taste, following goal 11 under 0.1.33, the last report's next step was "Follow #578. When it lands, open the next QA trial". That issue and 12 QA trials of the goal landed in the next 22 hours, each read and kept as done, and none woke the mandate. Nothing said so: a wake withheld looks like nothing happened.

## Decision

1. A goal member's landing is the work done. It wakes once, as it lands, its cut adding nothing, where the next step waits for it; else ADR 0086 has it told with others. Members under way, and work only a wait reaches, stay quiet.
2. An issue the mandate's next step names, `checkout#N` or `#N`, is followed beside the source while it is named. `#N` is of the source's own checkout, else of the checkout the mandate may write to; with neither it names nothing. The next step itself is the only record: no copy is kept.
3. A named issue's first read is a baseline, so one closed long before is no news. One whose change is in the stream since the last pass is read as it closed, and wakes.
4. A name the tracker does not know is left out and holds nothing up.

An `installed:` await still keeps every landing quiet. Landings while a turn is out coalesce into one wake.

## Considered options

Waking for named issues alone keeps a goal quieter, but a mandate that waits for "the next QA trial" cannot name an issue not filed yet.

## Reproducer

`moon test --target native cmd/main/named_wbtest.mbt`: its tests of a named issue and of a member's landing fail at 922dbb7.

## Limits and rollback

A range (`#588 to #622`) names each issue in it, one of over 50 its ends (ADR 0086). On upgrade a member landed and waiting for its cut wakes its mandate once. A revert: the store's shape is unchanged.
