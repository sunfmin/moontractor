# Keep what people write open until a report settles it

Amends ADRs 0004 and 0058. Linked evidence names the topics it has no room for, changed or not. With seven issues followed, five new requests and seven gave the same message and the same evidence; once the first five were answered, nothing kept said that two more waited, and finding out needed the tracker.

## Decision

1. What a person writes on a followed issue of an enrolled mandate, after that issue's first read, is kept whole in the store as an open request until a report settles it. This is the one copy of a comment the store keeps, and it goes with the request.
2. `runner requests ID` reads them from the store alone. Status and a turn's details name their issues, with that command.
3. A message names the issues with an open request it gives no words of or its evidence cut, in at most two messages each: the one that leaves them out or cuts them and the next after an answer left them open. An exploration names none. No turn is due for one.
4. A report settles the requests new in its own turn's linked evidence that it gives whole; one cut there, or open from before, stays open. With `handled`, a list of issues, it settles exactly those on them, and none seen after its turn was prepared.
5. A turn given up or refused settles none; the correction settles what the refused turn showed.
6. Stop, finish and `briefing forget` drop them. A steer, a new source and the issue's closure do not.

## Considered options

Marking the names in the evidence's last line says which are new and still needs the tracker for the words. Settling an issue a report's text names would settle one it says is still open. Dropping requests as their issue closes loses one nobody was shown.

## Measured

`scripts/requests-bench.sh BINARY tests/standins CASE`: seven issues followed, an installation awaited, 550-character requests on five or seven of them. After the first answer, five leave none open and seven leave two, whole with no tracker; the installation's message names those two and its report clears them. The build before kept neither. Both builds typed 3 messages, one of them the installation's, made 29 Rex and 102 tracker calls, started no model and took 3.5 s.

One request, answered without `handled`: 0.1.53 kept nothing of one a character over its evidence line, nor of one of 1223 characters. This change keeps both whole offline until handled, and settles one that just fits or whose author wrote the cut mark. Same messages and calls, 2.2 to 2.6 s, six runs at once.

## Limits

A comment cut in its turn's evidence stays open, even when its work was done, until a report names its issue in `handled`. An upgrade opens none for what was written before it. Requests of a mandate that follows nothing after a steer stay until one of its reports handles them.

## Reproducer

`moon test --target native cmd/main/requests_wbtest.mbt` fails without this change.

## Rollback

A revert keeps the migration, which only adds the `requests` table: a build without it refuses the newer store.
