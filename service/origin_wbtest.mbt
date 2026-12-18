///|
test "a Codex title names a thread whole or cut as Codex cuts it, never by a shorter prefix" {
  let thread = "01a288fd-d61d-74b0-b7d5-790570000001"
  // As codex-cli 0.179.0 set it, `thread-id` first, then `current-dir`.
  assert_true(
    names_thread(
      "01a288fd-d61d-74b0-b7d5-79057... | /private/tmp/claude-502/-User...", thread,
    ),
  )
  assert_true(names_thread("x | " + thread, thread))
  // Another thread, a cut too short to tell, the thread's title: none.
  assert_false(names_thread("01a288fe-2195-7462-94bb-e70ef...", thread))
  assert_false(names_thread("01a288fd-d61d-74b0-b7d5-7905...", thread))
  assert_false(names_thread("Reply with hi | codexwork", thread))
  assert_false(names_thread("", thread))
}
