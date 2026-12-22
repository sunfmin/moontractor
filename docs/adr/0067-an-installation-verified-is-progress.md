# An installation verified is progress, its next step the same

Amends ADR 0026. A mandate that verifies every release repeats one next step by design. Three builds in a row, each measured anew, were counted as three turns that moved nothing, and the conversation was sent a stall lead. They were counted under `linked`, though nothing linked had woken it.

## Decision

1. A turn told of an installation moves its work, its next step the same, when its report verifies that build, in either of two ways:
   - a check with a reference that neither the brief nor the newest 20 reports gave;
   - a fact that names the installed version with a measurement none of those reports gave, beside an `await` of a later version of the same program, not met yet.
2. A measurement is a number with a unit, a decimal, a fraction, a number of 4 digits or more, or a digest. A version, an issue, a clock time, a date, a commit and a small bare number are none.
3. Other words, a raised `await` alone and a result told again move nothing. Nor does a report that says `failed` or `unchanged`, or repeats the last fact.
4. A stall is counted by what woke its turn: `linked`, or `installed:PROGRAM` whatever the version awaited. A correction counts for the installation it was told again.
5. A turn that moves the work ends every count of its mandate, whatever woke it.

Code decides, with no model. Such a report's outcome is `waiting`, no longer `unchanged`.

## Considered options

Taking any new fact for progress ends no stall: an agent that found nothing words it anew each time. Taking a raised `await` for it does the same. Asking for another next step makes the agent reword a step that holds. A count for each version never reaches three.

## Measured

The reproducer's cases, isolated, against the Rex stand-in, from the first of three installations to idle: verified, 23 Rex calls, 5 version probes, 3 messages, 1.7 s; stalled, its one lead among them, 29, 6, 4 and 2.0 to 2.1 s. No live conversation was measured.

## Limits

A build measured with the very numbers of an earlier one is told as progress only by a check with its own reference. A number of 4 digits that measures nothing, such as an epoch time, passes for a measurement.

## Reproducer

`moon test --target native cmd/main/installs_wbtest.mbt` fails without this change.

## Rollback

A revert needs no migration: counts kept as `installed:PROGRAM` are ended by none of the earlier build's turns, and tell nothing more.
