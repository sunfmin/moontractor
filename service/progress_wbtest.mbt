///|
test "a fact's measurements are its numbers with a unit, decimals, fractions, counts and digests, and no version, issue, time, date, commit or bare round" {
  let digest = "9f86d081884c7d659a2feaa0c55ad015"
  let cases = [
    (
      "tool 1.1.0 is installed: 5183104 bytes, cksum 2833190481",
      ["5183104 bytes", "2833190481"],
    ),
    (
      "已装上v1.1.0，状态 0.4 秒，35毫秒，40%",
      ["0.4 秒", "35 毫秒", "40 %"],
    ),
    ("35ms, 0.05 s, 12 KB; 5/5 pass", ["35 ms", "0.05 s", "12 KB", "5/5"]),
    ("md5:\{digest} or \{digest}", [digest, digest]),
    ("up from 1.0.0 to 1.1.0, round 3 of moontractor#1430", []),
    ("looked at 14:05 on 2026-12-22, commit 3a64850d", []),
    ("installed, nothing measured", []),
  ]
  for c in cases {
    assert_eq(measures(fact_words(c.0), [1, 1, 0]), c.1, msg=c.0)
  }
  // A build of two numbers is its version, another decimal is not.
  assert_eq(measures(fact_words("tool 1.2 answers in 1.4"), [1, 2]), ["1.4"])
}

///|
test "a stall is counted by the evidence that woke it: linked, or the program installed whatever its version" {
  let told = Some("installed:tool>=1.2.0")
  let linked = linked_evidence_prefix + " from app#1"
  assert_eq(stall_source(linked, None), Some("linked"))
  assert_eq(stall_source(linked, told), Some("linked"))
  let came = came_why("installed:tool>=1.2.0", "tool 1.2.0")
  assert_eq(stall_source(came, told), Some("installed:tool"))
  assert_eq(came_with(came), Some(("installed:tool>=1.2.0", "tool 1.2.0")))
  assert_eq(
    stall_source(correction_why, Some("installed:tool>1.1.0")),
    Some("installed:tool"),
  )
  assert_eq(stall_source(owner_update_prefix + " at revision 3", told), None)
  assert_eq(stall_source(lead_why("the size"), told), None)
  assert_eq(stall_source(fallback_check_why, None), None)
}

///|
async test "a turn that moves the work ends the stalls counted by every source, and one no evidence woke counts none" {
  with_explorer(store => {
    let got = store.write(dry_run=false, tx => {
        for source in ["linked", "installed:tool", "linked", "installed:tool"] {
          turn_sampled(tx, "m", Some(source), false)
        }
        turn_sampled(tx, "m", None, false)
        turn_sampled(tx, "m", None, true)
        turn_sampled(tx, "m", Some("linked"), false)
        tx
        .query("SELECT key,samples FROM signals WHERE id='m' ORDER BY key", [])
        .map(r => (r.text(0), r.text(1)))
      }).0
    assert_eq(got, [("installed:tool", "[1,1,0]"), ("linked", "[1,1,0,1]")])
  })
}
