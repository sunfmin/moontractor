///|
test "wake builders, parsers and predicates agree on every stored form" {
  let lead = lead_why("check cache")
  let chosen = chosen_why("is status slow?")
  let measured = measured_why("latency", "rex whoami", 2)
  let bare = exploration_why + ": turned on by the owner"
  let linked = "\{linked_evidence_prefix} from app#1"
  let installed = came_why("installed:tool>=1.2", "tool 1.2")
  let owner = "\{owner_update_prefix} at revision 2"
  assert_true(is_exploration(lead) && speculative(lead))
  assert_true(is_exploration(chosen) && speculative(chosen))
  assert_true(is_exploration(measured) && speculative(measured))
  assert_true(is_exploration(bare) && !speculative(bare))
  assert_eq(lead_of(lead), Some("check cache"))
  assert_eq(chosen_of(chosen), Some("is status slow?"))
  assert_eq(measured_of(measured), Some(("latency", "rex whoami")))
  assert_eq(came_of(installed), Some("installed:tool>=1.2"))
  assert_true(renewed(linked) && evidence_wake(linked))
  assert_true(renewed(installed) && evidence_wake(installed))
  assert_true(renewed(owner) && !evidence_wake(owner))
  assert_true(is_waiting_wake(""))
  assert_true(is_waiting_wake("\{waiting_await_prefix}owner"))
  assert_true(is_waiting_wake(waiting_outside))
  assert_false(is_waiting_wake(linked))
  assert_true(keeps_review_reason(repair_review + "bug"))
  assert_true(keeps_review_reason(no_reviewer + ": missing"))
  assert_false(keeps_review_reason(ready_work_why))
  assert_eq(
    Measured("latency", "rex whoami", 3).columns(),
    ("measured", "latency\n3\nrex whoami"),
  )
  assert_eq(Lead(42L).columns(), ("lead", "42"))
  assert_eq(Chosen.columns(), ("chosen", ""))
  assert_eq(
    InstalledCame("installed:mt>=1").columns(),
    ("installed_came", "installed:mt>=1"),
  )
}
