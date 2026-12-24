# Wake at once by what the next step waits for, and tell the rest together

Amends ADRs 0025 and 0036, by which a wake was decided by the kind of a change. On mandate tide-xcode-taste 212 of 258 turns were woken by its goal, most to say that one issue landed, while the trial its next step named stopped at a usage limit and nothing said so.

## Decision

1. Woken at once: an issue the next step waits for lands, stops or cannot go on; a person's word or an ask on any followed issue; news of the source itself or of a repair.
2. Any other material change of a followed issue is gathered: kept with its number, title and state, and told as one list with the next message that is no question of the runner's own, else an hour after the first of it. It is dropped only once a message that lists it was typed.
3. What the next step waits for is the issues the report's `await` names, else those `next` names. `await` takes `CHECKOUT#N`, `next:CHECKOUT:START OF ITS TITLE` for one of a followed goal not filed yet, a comma apart, or `each` for every landing at once. A report that names something already gathered is told it at once.
4. Such an issue parked with no wait of its own open is asked who goes on with it: `issue show --brief`, whose `doing` says whether its worker waits, and why. A worker that waits wakes the mandate once, with that why; one that works, its heavy command queued, does not.
5. A comment whose `conversation`, as `factorium issue show` gives it, is one the mandate is or was bound to is no person's word: it wakes nothing, opens no request and is not counted. One by any other conversation, by none, or with no such field, is read as a person's. Never by wording or time, which would hide a real one. ADR 0034's rule by form stays: a note another conversation files names that one.

## Considered options

Every landing at once, as before; the goal's trials alone at once, which misses the issue the next step names; a bound of 2 or 3 hours, which in a model of the same days left 25 and 19 messages of an hour's 27.

## Measured

`scripts/gather-replay.py`: that mandate's own reports and its goal's events of 2026-12-23 and 24, played once each through 0.1.70 and this change against the stand-ins, a pass at each event and each 15 minutes.

| | messages | landings told | median | longest |
|---|---|---|---|---|
| 0.1.70 | 64 | 63 | 0.1 min | 0.5 min |
| this change, the reports as written | 61 | 66 | 0.1 min | 69 min |
| this change, each report awaiting its first named issue and the next QA trial | 33 | 70 | 31 min | 75 min |

The reports as written name nearly every open issue in `next`, so little is gathered: the saving comes with an `await` that names what is waited for, which the report's instructions now ask. No landing of a goal's member went untold. Past the hour, the message waited for a turn under way.
