// tide-cli skeleton 36, c0f2b93be2ec499e: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
async test "each event is one line {\"event\": …}, then the answer's" {
  let (read, write) = @io.memory_pipe()
  let events = @stream.Events::to(write)
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      events.emit({ "lines": 1 })
      events.line({ "lines": 1, "bytes": 2 })
    })
    let line = () => read.read_until(b"\n").map(line => @utf8.decode(line))
    assert_eq(line(), Some("{\"event\":{\"lines\":1}}"))
    assert_eq(line(), Some("{\"lines\":1,\"bytes\":2}"))
  })
}

///|
async test "an event its reader is gone for refuses Closed" {
  let (read, write) = @io.memory_pipe()
  read.close()
  let events = @stream.Events::to(write)
  let refused = try {
    events.emit({ "lines": 1 })
    false
  } catch {
    Closed => true
  }
  assert_true(refused)
}

///|
async test "a command not run as a stream reads nothing and emits nowhere" {
  assert_eq(@stream.nothing().read(), None)
  @stream.Events::discard().emit({ "lines": 1 })
}
