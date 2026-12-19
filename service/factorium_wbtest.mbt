///|
test "an ask, a stuck or a trouble that stays what it was gains nothing" {
  let asking = action_of(ask="approve the cut", done=false)
  assert_false(gained(asking, asking, progress=true))
  assert_true(gained(Json::null(), asking, progress=true))
  assert_false(gained(asking, action_of(done=false), progress=true))
}

///|
test "a topic recalled from a store that kept no action stands alike when its line began alike" {
  let p : Picture = {
    cursor: "",
    briefs: [],
    sources: Map([]),
    repairs: Map([]),
    closed: @set.Set([]),
    digest: [],
    observed: Map([]),
    material: { "m": { "acme#7": "fp" } },
    action: Map([]),
    evidence: { "m": "m acme#7 open waiting on owner v1.2 — #1 alice: hi" },
    recalled: Map([]),
    fetch: @set.Set([]),
    partial: [],
    cache: Map([]),
    checked: 0L,
    at: 0L,
    seen: Map([]),
    items: [],
    unavailable: [],
    receipts: [],
    date: "",
    morning: false,
    position: None,
  }
  let same = told => {
    p.recall("m", "acme#7", told, [], [], _ => false).map(r => r.0)
  }
  assert_eq(same("acme#7 open waiting on owner"), Some(true))
  assert_eq(same("acme#7 open waiting on owner v1.2"), Some(true))
  assert_eq(same("acme#7 closed"), Some(false))
}
