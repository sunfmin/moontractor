///|
/// `n` rows of a ledger, the first 20 taking 1000 s off the queue and those
/// after 2000 s.
fn ledger(n : Int32) -> String {
  let rows = []
  for i in 1..<=n {
    let total = if i <= 20 { 1100 } else { 2100 }
    rows.push(
      "{\"version\":\"0.1.\{i}\",\"start\":\{i},\"total_s\":\{total},\"queue_s\":100}\n",
    )
  }
  rows.join("")
}

///|
/// Commit `text` as the ledger of the repository at `repo`.
async fn commit_ledger(repo : String, text : String) -> Unit {
  @fs.write_text(repo + "/trials.jsonl", text)
  for
    args in [
      ["init", "-q"],
      ["add", "trials.jsonl"],
      [
        "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-qm", "rows",
      ],
    ] {
    let ran = @process.run("git", ["-C", repo, ..args], stdout=Discard)
    assert_eq(ran.exit_code, 0)
  }
}

///|
async test "a criterion read from a file at a ref wakes its mandate once when it got worse, said first with both figures" {
  @scratch.with_dir("ledger", async fn(repo) {
    trial(t => {
      commit_ledger(repo, ledger(29))
      t.enroll("speed", options=["--mode", "ongoing"])
      t.reply({ "fact": "looked", "next": "Wait", "status": "waiting" })
      t.once("waiting") |> ignore
      let source = [
        "--repo", repo, "--git-ref", "HEAD", "--file", "trials.jsonl", "--value-field",
        "total_s - queue_s", "--subject-field", "version", "--time-field", "start",
      ]
      let measure = [
        "measure", "speed", "--revision", "2", "--check", "1", "--better", "lower",
        "--unit", "s",
      ]
      invoke(t.exe, t.db, [..measure, "--repo", repo], exit=2) |> ignore
      // The five of the newest ten that got slower are no turn yet.
      commit_ledger(repo, ledger(25))
      let shown = invoke(t.exe, t.db, [..measure, ..source])
      assert_true(
        shown
        is {
          "mandate": {
            "revision": 2,
            "measured": [
              {
                "check": 1,
                "latest": 2000,
                "latest_of": "0.1.25",
                "observations": 25,
                ..
              },
            ],
            ..
          },
          ..
        },
        msg=shown.stringify(),
      )
      t.once("idle") |> ignore
      let before = t.queued("thread-main").length()
      // A subject in the file can contain the bracketed paste terminator.
      // Its newlines must survive the trip to the pane, its escape must not.
      let evidence = (n : Int32) => {
        ledger(n).replace_all(
          old="0.1.36",
          new="0.1.36\\n\\u001b[201~\\nchecked",
        )
      }
      commit_ledger(repo, evidence(36))
      t.once("unchanged") |> ignore
      t.once("idle") |> ignore
      commit_ledger(repo, evidence(37))
      t.once("idle") |> ignore
      let told = t.queued("thread-main")
      assert_eq(told.length(), before + 1)
      assert_true(
        told[before].has_prefix(
          "Criterion 1 of speed got worse: the median of its newest 10 is 2000 s (0.1.27 to 0.1.36\n[201~\nchecked), against 1000 s at its best (0.1.1 to 0.1.20). Tell the person this first, with its figures, then find why.",
        ),
        msg=told[before],
      )
      // A source that gives nothing says so.
      let gone = invoke(
        t.exe,
        t.db,
        [
          ..measure[:2].to_owned(),
          "--revision",
          "3",
          ..measure[4:].to_owned(),
          ..source[:3].to_owned(),
          "nowhere",
          ..source[4:].to_owned(),
        ],
      )
      assert_true(
        gone
        is { "mandate": { "measured": [{ "unread": String(_), .. }], .. }, .. },
        msg=gone.stringify(),
      )
      // Off, it is read no more, and what was observed stays.
      invoke(
        t.exe,
        t.db,
        [
          ..measure[:2].to_owned(),
          "--revision",
          "3",
          "--check",
          "1",
          "--better",
          "lower",
          ..source,
        ],
      )
      |> ignore
      let off = invoke(t.exe, t.db, [
        "measure", "speed", "--revision", "3", "--check", "1", "--off",
      ])
      assert_true(
        off is { "mandate": Object(m), .. } && !m.contains("measured"),
        msg=off.stringify(),
      )
      assert_eq(
        t.store.read(tx => {
          tx.query("SELECT COUNT(*) FROM observations WHERE value>0", [])[0].int(
            0,
          )
        }),
        37,
      )
    })
  })
}

///|
async test "at upgrade what a brief said is dated from the reports that said it" {
  trial(t => {
    invoke(t.exe, t.db, create()) |> ignore
    invoke(t.exe, t.db, measured()) |> ignore
    let said = invoke(t.exe, t.db, ["show", "index"])
    let step = @core.migrations
      .search_by(m => m.contains("CREATE TABLE observations"))
      .unwrap()
    for undo in before_standing {
      t.sql(undo)
    }
    t.sql(
      "UPDATE history SET brief=json_remove(brief,'$.evidence[0].at','$.evidence[0].revision','$.findings.failed_since','$.findings.hypothesis_since') WHERE brief IS NOT NULL",
    )
    t.sql("PRAGMA user_version = \{step}")
    assert_eq(invoke(t.exe, t.db, ["show", "index"]), said)
    assert_true(
      said
      is {
        "mandate": {
          "evidence": [{ "at": 1000, "revision": 2, .. }],
          "findings": {
            "failed_since": { "at": 1000, "revision": 2, "check": 1, .. },
            ..
          },
          ..
        },
        ..
      },
      msg=said.stringify(),
    )
  })
}

///|
async test "a turn for the worse outlives an origin that refuses every delivery, tried again an hour later and not at once" {
  trial(t => {
    t.enroll("speed", options=["--mode", "ongoing"])
    t.reply({ "fact": "looked", "next": "Wait", "status": "waiting" })
    t.once("waiting") |> ignore
    t.sql(
      "INSERT INTO turnings(id,criterion,kind,said,due) VALUES('speed','Verify','unmet','{\"why\":\"slow\",\"met_on\":\"0.1.1\"}',1)",
    )
    @fs.write_text(t.db + ".deliver-fail", "")
    let mut at = 1000000L
    let mut refused = 0
    while t.runner(["once", "--wait"]) is { "runner": "undelivered", .. } {
      refused += 1
      assert_true(refused < 20)
      at += HOUR / 2L
      t.clock(at)
    }
    // The last refusal was half an hour ago: held, not tried again.
    @fs.remove(t.db + ".deliver-fail")
    let before = t.queued("thread-main").length()
    t.once("idle") |> ignore
    t.clock(at + HOUR)
    t.runner(["once", "--wait"]) |> ignore
    let told = t.queued("thread-main")
    assert_eq(told.length(), before + 1)
    assert_true(told[before].has_prefix("Criterion 1 of speed was met (0.1.1)"))
  })
}
