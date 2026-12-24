///|
/// `value` written as JSON, then read back.
fn[T : ToJson + @json.FromJson] round_trip(value : T) -> T raise {
  @json.from_json(@json.parse(ToJson::to_json(value).stringify()))
}

///|
test "a request is its command under `command`" {
  let doctor = @core.Request::Doctor
  assert_eq(ToJson::to_json(doctor).stringify(), "{\"command\":\"doctor\"}")
  assert_eq(round_trip(doctor), doctor)
}

///|
test "an answer is its fields alone, and reads back" {
  let found = @core.Answer::Doctor(findings=[{ finding: "f", fix: "x", }])
  assert_eq(
    ToJson::to_json(found).stringify(),
    "{\"findings\":[{\"finding\":\"f\",\"fix\":\"x\"}]}",
  )
  assert_eq(round_trip(found), found)
  let refused = @core.Answer::usage("no command `x`")
  assert_eq(
    ToJson::to_json(refused).stringify(),
    "{\"error\":\"no command `x`\",\"faults\":[{\"code\":\"usage\",\"message\":\"no command `x`\",\"fix\":\"run `moontractor --help`, then the command with what it takes\"}]}",
  )
  assert_eq(round_trip(refused), refused)
}

///|
test "a refusal exits with its code, an answer 0" {
  assert_eq(@core.Answer::usage("x").exit_code().get(), 2)
  assert_eq(@core.Answer::Doctor(findings=[]).exit_code().get(), 0)
}

///|
/// A variant with an optional field, its JSON written as `Request` and
/// `Answer` write theirs: by `@help.nullable` and
/// `@core.optional_from`.
#derive(Eq, Debug)
enum Shape {
  Add(text~ : String, id~ : Int32?)
}

///|
impl ToJson for Shape with fn to_json(self) {
  match self {
    Add(text~, id~) =>
      { "text": ToJson::to_json(text), "id": @help.nullable(id) }
  }
}

///|
impl @json.FromJson for Shape with fn from_json(json, path) {
  guard json is Object(object) && object.get("text") is Some(String(text)) else {
    raise path.error("an add is `{\"text\", \"id\"}`")
  }
  Add(text~, id=@core.optional_from(object.get("id"), path))
}

///|
test "an optional field is its value or null, never MoonBit's array" {
  let set = Shape::Add(text="t", id=Some(4))
  assert_eq(ToJson::to_json(set).stringify(), "{\"text\":\"t\",\"id\":4}")
  assert_eq(round_trip(set), set)
  let unset = Shape::Add(text="t", id=None)
  assert_eq(ToJson::to_json(unset).stringify(), "{\"text\":\"t\",\"id\":null}")
  assert_eq(round_trip(unset), unset)
}

///|
test "the store's requests and answers read back" {
  for
    request in [
      @core.Request::Changes(since=Some("3"), follow=true),
      Changes(since=None, follow=false),
      Db(Export),
    ] {
    assert_eq(round_trip(request), request)
  }
  assert_eq(
    ToJson::to_json(@core.Request::Db(Export)).stringify(),
    "{\"command\":\"db\",\"verb\":\"export\"}",
  )
  let changes = @core.Answer::Changes(
    changes=["{\"cursor\":\"1\"}"],
    cursor="1",
  )
  assert_eq(
    ToJson::to_json(changes).stringify(),
    "{\"changes\":[{\"cursor\":\"1\"}],\"cursor\":\"1\"}",
  )
  assert_eq(round_trip(changes), changes)
  let exported = @core.Answer::Exported(store="{\"version\":0,\"tables\":{}}")
  assert_eq(round_trip(exported), exported)
  assert_eq(exported.exit_code().get(), 0)
}

///|
test "a stream's request and answer read back, and a stream's refusals exit 13 and 14" {
  assert_eq(round_trip(@core.Request::Briefs), Briefs)
  let streamed = @core.Answer::Streamed(lines=2, bytes=4)
  assert_eq(ToJson::to_json(streamed).stringify(), "{\"lines\":2,\"bytes\":4}")
  assert_eq(round_trip(streamed), streamed)
  assert_eq(@core.Refusal::Closed.exit_code().get(), 13)
  assert_eq(@core.Refusal::BadInput.exit_code().get(), 14)
}

///|
test "the jobs' requests and answers read back; a timed-out wait exits 19" {
  for
    request in [
      @core.Request::Monitor(interval_ms=100, steps=3),
      Job(List),
      Job(Show(id="1")),
      Job(Wait(id="1", timeout=Some(5))),
      Job(Wait(id="1", timeout=None)),
      Job(Follow(id="1")),
      Job(Cancel(id="1")),
      Job(Resume(id="1")),
    ] {
    assert_eq(round_trip(request), request)
  }
  assert_true(@core.Request::Monitor(interval_ms=100, steps=1).job())
  assert_true(!@core.Request::Job(List).job())
  let queued = @core.Answer::Queued(job="1")
  assert_eq(
    ToJson::to_json(queued).stringify(),
    "{\"job\":\"1\",\"status\":\"queued\"}",
  )
  let state = "{\"job\":\"1\",\"status\":\"running\",\"command\":{}}"
  for
    answer in [
      queued,
      JobState(state~),
      TimedOut(state~),
      Jobs(jobs=[state]),
      Monitored(steps=3),
    ] {
    assert_eq(round_trip(answer), answer)
  }
  assert_eq(@core.Answer::TimedOut(state~).exit_code().get(), 19)
  assert_eq(@core.Answer::JobState(state~).exit_code().get(), 0)
  assert_eq(@core.Refusal::JobFailed.exit_code().get(), 18)
}

///|
test "an active brief expires at the exact deadline before a writer can act" {
  let create = @core.MandateVerb::Create(
    id="survey",
    key="first",
    dry_run=false,
    words="Check",
    outcome="Compare",
    scope="Read",
    criterion=["time"],
    priority=Some("normal"),
    mode=Some("time-boxed"),
    deadline=Some("100"),
    notify_only=false,
    next="run",
  )
  assert_eq(round_trip(@core.Request::Mandate(create)), Mandate(create))
  guard @core.decide(create, None, 99L) is Ok(Some(b)) else { fail("create") }
  assert_eq(b.status, "ready")
  assert_eq(b.at(100L).status, "expired")
  let pause = @core.MandateVerb::Pause(
    id="survey",
    key="later",
    revision=1,
    dry_run=false,
  )
  assert_true(@core.decide(pause, Some(b), 100L) is Err(Refused(..)))
}

///|
test "a quantity better when higher is worse once clearly lower, until it recovers" {
  let steady = Array::make(20, 100.0)
  let fell = [..steady, ..Array::make(10, 50.0)]
  assert_true(
    @core.worsened(fell, lower=false)
    is Some({ now: 50, best: 100, now_of: (20, 29), best_of: (0, 19), }),
  )
  assert_true(@core.worsened(fell, lower=true) is None)
  assert_true(@core.worsened(fell[1:].to_owned(), lower=false) is None)
  // Under the bound that opens it, and still not recovered.
  assert_true(
    @core.worsened([..fell, ..Array::make(10, 70.0)], lower=false) is Some(_),
  )
  assert_true(
    @core.worsened([..fell, ..Array::make(10, 80.0)], lower=false) is None,
  )
}
