# Keep what a slowdown was measured on

Amends ADR 0026. A slowdown said its answers were "of the same size". The runner compares calls by size class, a power of two of bytes, and keeps no size: answers of 128 and then 255 bytes said the same. After ten healthy calls only the medians were left, so an incident could not be checked once it had passed.

## Decision

1. The lead says what was compared, in both languages: the median of the slow calls against the median of the first 5, and the size class in bytes, within which sizes may differ. Another class has a baseline of its own.
2. As an episode opens, its observation keeps when, and a slowdown's five slow durations. It outlives the recovery and the window of samples.
3. The newest told observation is kept beside a later one, one at most, so an episode that recovers untold never replaces what the conversation was told.
4. The size class is read from the condition's key, its one home. A record of an earlier version gives its class, and lacks the time and durations it did not keep: none is made up.

No answer, argument or exact size is kept, and no call or lead is added.

## Considered options

Keeping each answer's exact size could tell a changed workload, but changes every sample's form, and the lead can be honest without it. A table of past episodes would need a bound and a migration for what one observation holds.

## Reproducer

`moon test --target native service/signals_wbtest.mbt`; through the binary, `cmd/main/signal_wbtest.mbt`.

## Rollback

A revert reads the longer observations as before; no migration.
