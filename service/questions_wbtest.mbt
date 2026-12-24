///|
/// A pace whose last question was told at `asked` and last turn ended at
/// `last`, in minutes, slowed until `slow`.
fn paced_at(asked : Int64, last : Int64, slow~ : Int64 = 0L) -> Pace {
  let ms = (m : Int64) => m * 60000L
  {
    now: ms(last),
    asked: Some(ms(asked)),
    first: 0L,
    last: ms(last),
    slow_until: ms(slow),
  }
}

///|
test "a question's time counts from the last question, no turn for other work moves it, and alone it waits for rest at most 6 hours more; a slowdown ends with time" {
  let c = { ..lead_on("", "is the socket reopened", ""), value: 1, seen: 1L, }
  let minutes = (p : Pace) => (p.due(c) / 60000L, p.alone(c) / 60000L)
  // At rest since the question: 30 minutes, both.
  assert_eq(minutes(paced_at(100L, 100L)), (130L, 130L))
  // Turns since: its time stays, its own message waits for rest.
  assert_eq(minutes(paced_at(100L, 125L)), (130L, 155L))
  // Never at rest: 6 hours past its time, and no later.
  assert_eq(minutes(paced_at(100L, 485L)), (130L, 490L))
  // Slowed: 6 hours after the last question, or once the slowdown ends.
  assert_eq(minutes(paced_at(100L, 100L, slow=1540L)), (460L, 460L))
  assert_eq(minutes(paced_at(1400L, 1400L, slow=1540L)), (1540L, 1540L))
  assert_false(paced_at(100L, 1540L, slow=1540L).slowed())
}
