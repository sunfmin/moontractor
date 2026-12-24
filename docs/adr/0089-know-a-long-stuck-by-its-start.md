# Know an issue stuck by how long it takes by its start, and tell it once

Amends ADR 0025, by which a stuck was known by factorium's whole sentence. For an issue under way longer than any landing before, that sentence holds the minutes so far, so each read was news: one mandate was woken at 418 and again at 433 minutes, with nothing else changed, for a landing held until the owner logs in.

## Decision

1. A stuck whose `cause` in `factorium goal show` is `long` is known by when its worker started and, while it lands, when that landing did (`doing` of `issue show --brief`, asked for such an issue alone). The minutes, the longest and the count of landings are no part of it. The sentence is shown as it reads now.
2. Another cause, a later landing, another worker, or being freed and stuck again is news. Its other stages (working, queued, waiting for the watch) come and go within the same work, so their starts are none.
3. Every other cause is known by its sentence, as before. None holds a number that grows: they name an issue or a checkout and quote a reason kept as it was written. So is a stuck with no `cause`, or of a kind not known here.
4. One that stays stuck is told once, however long. No second word comes as its time doubles.
5. A long stuck kept by its sentence, by a build from before, is taken over where the mandate's evidence still holds that sentence, proved by its fingerprint. The upgrade tells it no second time.

## Considered options

Stripping the digits from the sentence: it would hide a new version or issue number, and break as the words change. The start `doing` gives at every stage: it moves each time a worker waits and goes on. A second word at each doubling: it asks the mandate nothing new, its state stands in the evidence of every later turn, and a mandate that wants to look again names a time.

## Reproducer

`moon test --target native cmd/main/stuck_wbtest.mbt`: both tests fail at 43ee631.

## Limits

A landing that goes red while its issue is stuck is told as the work goes back to its worker, and again as it lands anew. A long stuck whose line was left out of the evidence for room is told once more on upgrade.
