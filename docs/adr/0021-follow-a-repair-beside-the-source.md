# Follow a repair beside the source it was opened under

On installed 0.1.15 an exploration of `moontractor-self` opened a repair issue while the mandate followed an earlier one. A successful open became the source only when there was none. The repair landed, and the next turn was a scheduled exploration still linked only to the earlier one. In a stand-in reproduction the closure of the repair returned once with no prior source, and zero times with a source already followed.

## Decision

An issue a mandate's own write opens while it follows another source is a repair, followed beside that source. Its writes row says so (`actions.followed`); no other copy is kept. Writes from before are not followed: no repair is guessed. The check, its source, its await and the notification policy stay as they were. An open with no source still makes the source.

The next pass reads the repair whole, as a baseline. Filing it and work under way wake nothing. A first read that finds it closed already wakes it. After that a material change wakes a waiting validation mandate once, by the same rules as its source (ADR 0010, 0014). Echoes of our own writes and progress notes are not material. A disabled mandate is not woken. A burst coalesces; a restart or a replayed tick repeats nothing.

Beside a goal, open or done, a repair's landing wakes too, though a member's does not; a repair that is also a member is read once a pass and told as it lands, its cut adding nothing.

A repair read closed stays followed until the turn it woke has read it. It then drops out at the next unchanged read. A steer, a new source or a forget drops it with the source. Closing it validates no criterion.

Status says what can wake the mandate (`awaits`, `wakes_on`, `due_reason`): the source and each repair it opened, by checkout and number. `briefing show` lists `repairs` beside `sources`.

## Considered options

Making the newest open the source would drop the check's own evidence. Several following rows per mandate would change every reader of its one source. Following every issue a mandate ever opened would read closed issues forever.

## Reproducer

`moon test --target native cmd/main/repair_wbtest.mbt`. With the tests' status checks taken out, the closure at 73b7b71 leaves the runner idle, with no return.

## Rollback

A revert keeps the migration: an older binary refuses the newer store (ADR 0014).
