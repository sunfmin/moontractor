///|
fn attest(
  revision : Int32,
  key : String,
  check : String,
  reference : String,
) -> Array[String] {
  [
    ..action("report", revision, key),
    "--fact",
    "\{reference} verifies criterion \{check}",
    "--check",
    check,
    "--validation",
    "measurement",
    "--reference",
    reference,
    "--next",
    "Review",
  ]
}

///|
fn withdrawal(
  revision : Int32,
  key : String,
  check~ : String = "1",
  failed~ : Array[String] = [
    "--failed", "B was faster only on the small sample",
  ],
) -> Array[String] {
  [
    ..action("report", revision, key),
    "--fact",
    "larger sample reverses the ranking: A is faster warm",
    "--withdraw",
    check,
    ..failed,
    "--reference",
    "large.csv",
    "--next",
    "Recheck criterion 1 on the large sample",
  ]
}

///|
async test "a manual report withdraws its own refuted check until a recheck" {
  with_store(db => {
    let exe = binary()
    invoke(exe, db, create()) |> ignore
    invoke(exe, db, attest(1, "b", "1", "small.csv")) |> ignore
    invoke(exe, db, attest(2, "accuracy", "2", "recall.csv")) |> ignore
    // Withdrawing names why; a withdrawal is never also an attestation of the
    // same check.
    invoke(exe, db, withdrawal(3, "bare", failed=[]), exit=2) |> ignore
    invoke(exe, db, withdrawal(3, "range", check="3"), exit=2) |> ignore
    invoke(
      exe,
      db,
      [..withdrawal(3, "both"), "--check", "1", "--validation", "test"],
      exit=2,
    )
    |> ignore
    let withdrawn = invoke(exe, db, withdrawal(3, "refuted"))
    assert_true(
      withdrawn
      is {
        "changed": true,
        "mandate": {
          "revision": 4,
          "direction": "Which index is faster?",
          "criteria": ["Measure both", "Check accuracy"],
          "missing": ["Measure both"],
          "evidence": [{ "check": 2, "reference": "recall.csv", .. }],
          "findings": { "failed": "B was faster only on the small sample", .. },
          ..
        },
        ..
      },
      msg=withdrawn.stringify(),
    )
    // Keyed retry answers the same brief; the key cannot carry another request.
    assert_true(
      invoke(exe, db, withdrawal(3, "refuted")) is { "changed": false, .. },
    )
    invoke(
      exe,
      db,
      [..withdrawal(3, "refuted"), "--hypothesis", "cache"],
      exit=20,
    )
    |> ignore
    // A withdrawal written against an older revision is only logged.
    assert_true(
      invoke(exe, db, withdrawal(2, "late"))
      is { "stale": true, "mandate": { "revision": 4, .. }, .. },
    )
    invoke(exe, db, action("finish", 4, "early"), exit=21) |> ignore
    // The original attestation stays in history, recorded as a report was
    // before `--withdraw` existed, so its key retries as it did.
    let history = invoke(exe, db, ["history", "index", "--since", "1"])
    guard history is { "history": [{ "request": Object(first), .. }, ..], .. } &&
      !first.contains("withdraw") else {
      fail(history.stringify())
    }
    assert_true(
      history
      is {
        "history": [
          { "request": { "check": 1, "reference": "small.csv", .. }, .. },
          { "request": { "check": 2, .. }, .. },
          { "request": { "withdraw": 1, "check": Null, .. }, .. },
          { "stale": true, .. },
        ],
        ..
      },
    )
    invoke(exe, db, attest(4, "a", "1", "large.csv")) |> ignore
    assert_true(
      invoke(exe, db, action("finish", 5, "done"))
      is { "mandate": { "status": "completed", .. }, .. },
    )
  })
}
