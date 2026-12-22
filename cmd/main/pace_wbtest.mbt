///|
/// A minute, in clock milliseconds.
const MINUTE : Int64 = 60000L

///|
/// A proactive mandate `id` whose first turn, answered at 1000000 ms, left
/// the runner to choose: for `high`, the research question its open
/// problem grounds (high benefit); else the first of four criteria with no
/// evidence (ordinary). Answers when it is due.
async fn Trial::chooser(self : Trial, id : String, high~ : Bool) -> Int64 {
  if high {
    self.researcher(id, research="local")
  } else {
    self.explorer(id, follow=false, policy="proactive", criteria=four_criteria)
    self.reply(merged(nothing, { "await": "owner" }))
    self.once("unchanged") |> ignore
    self.due_at(id)
  }
}

///|
/// The question mandate `id`'s selection chose, and when status says it is
/// eligible.
async fn Trial::selected(self : Trial, id : String) -> (String, Int64) {
  guard self.exploration(id)
    is {
      "selected": {
        "source": "runner",
        "question": String(q),
        "eligible_ms": String(ms),
        ..
      },
      ..
    } else {
    fail(self.exploration(id).stringify())
  }
  (q, @string.parse_int64(ms))
}

///|
/// Mandate `id`'s chosen question `question`, due at `due`: a pass a
/// millisecond before delivers nothing; the one at `due` delivers it,
/// once; the passes after, each a process of its own, deliver nothing
/// more.
async fn Trial::told_at(
  self : Trial,
  id : String,
  question : String,
  due : Int64,
) -> Unit {
  let before = self.messages()
  self.clock(due - 1L)
  self.once("idle") |> ignore
  assert_eq(self.messages(), before)
  self.clock(due)
  self.reply(nothing)
  self.once("unchanged") |> ignore
  assert_eq(self.messages(), before + 1)
  assert_eq(self.naming(question), 1)
  for _ in 0..<3 {
    self.once("idle") |> ignore
  }
  assert_eq(self.messages(), before + 1)
  assert_true(self.due_at(id) > due, msg=self.plan(id).stringify())
}

///|
async test "a question the runner chooses waits by its benefit, a high research question 15 minutes after the last turn and an ordinary one 30, not a millisecond less, told once at eligibility as status says" {
  for
    case in [
      (true, 15L * MINUTE, "high benefit"),
      (false, 30L * MINUTE, "ordinary benefit"),
    ] {
    let (high, delay, benefit) = case
    trial(t => {
      let due = t.chooser("pace", high~)
      assert_eq(due, 1000000L + delay)
      let (question, eligible) = t.selected("pace")
      assert_eq(eligible, due)
      assert_true(
        t.exploration("pace")
        is { "selected": { "reason": String(why), .. }, .. } &&
        why.contains(benefit),
        msg=t.exploration("pace").stringify(),
      )
      if high {
        assert_true(
          t.exploration("pace") is { "selected": { "research": _, .. }, .. },
        )
      }
      t.told_at("pace", question[:40].to_owned(), due)
    })
  }
}

///|
/// Mandate `id`'s pending choice as a build from before this pacing left it:
/// due, and eligible by status, 2 hours after the last turn; then `extra`,
/// a store write, and the store back at the step before this pacing.
async fn Trial::chosen_two_hours(
  self : Trial,
  id : String,
  extra~ : String = "",
) -> Unit {
  let old = 1000000L + 2L * HOUR
  self.sql(
    "UPDATE enrollment SET due=\{old},chosen=json_set(chosen,'$.eligible_ms','\{old}') WHERE id='\{id}'",
  )
  if extra != "" {
    self.sql(extra)
  }
  let step = @core.migrations
    .search_by(m => m.contains("json_extract(chosen,'$.eligible_ms')"))
    .unwrap_or(@core.migrations.length())
  self.sql("ALTER TABLE enrollment DROP COLUMN wake_kind")
  self.sql("ALTER TABLE enrollment DROP COLUMN wake_ref")
  self.sql("ALTER TABLE actions DROP COLUMN distinct_from")
  self.sql("ALTER TABLE actions DROP COLUMN to_answer")
  self.sql("DROP TABLE fast_checks")
  self.sql("ALTER TABLE history DROP COLUMN turn")
  for undo in before_rules {
    self.sql(undo)
  }
  self.sql("DROP TABLE landings")
  self.sql("ALTER TABLE signals DROP COLUMN tally")
  self.sql("PRAGMA user_version = \{step}")
}

///|
async test "at upgrade a choice still pending 2 hours on is due by its benefit after the same last turn, told once at once if that is past, once at eligibility if not, across restarts" {
  for
    case in [
      (true, 1000000L + 10L * MINUTE, 15L * MINUTE),
      (true, 1000000L + HOUR, 15L * MINUTE),
      (false, 1000000L + 10L * MINUTE, 30L * MINUTE),
      (false, 1000000L + HOUR, 30L * MINUTE),
    ] {
    let (high, now, delay) = case
    trial(t => {
      t.chooser("old", high~) |> ignore
      let (question, _) = t.selected("old")
      t.chosen_two_hours("old")
      // Opened by this build (status first): due by its benefit; every
      // pass after, each a restart, keeps it.
      let due = 1000000L + delay
      if now < due {
        t.clock(now)
        t.once("idle") |> ignore
        assert_eq(t.due_at("old"), due)
        assert_eq(t.selected("old"), (question, due))
        t.told_at("old", question[:40].to_owned(), due)
      } else {
        t.clock(now)
        t.reply(nothing)
        t.once("unchanged") |> ignore
        assert_eq(t.naming(question[:40].to_owned()), 1)
        for _ in 0..<3 {
          t.once("idle") |> ignore
        }
        assert_eq(t.naming(question[:40].to_owned()), 1)
        assert_eq(t.messages(), 2)
      }
    })
  }
}

///|
async test "at upgrade a choice deferred for its busy block, held to a not-before or replaced by an appointment keeps its time" {
  for
    extra in [
      // Deferred 5 minutes for a busy block, at 2 hours.
      "UPDATE enrollment SET due=due+300000 WHERE id='old'",
      // The agent's not-before.
       "UPDATE enrollment SET hold=1 WHERE id='old'",
      // The agent's fallback check, an appointment.
       "UPDATE enrollment SET why='the agent''s fallback check; new evidence comes first' WHERE id='old'",
    ] {
    trial(t => {
      t.chooser("old", high=true) |> ignore
      t.chosen_two_hours("old", extra~)
      let kept = t.due_at("old")
      assert_true(kept >= 1000000L + 2L * HOUR)
      t.clock(1000000L + 20L * MINUTE)
      t.once("idle") |> ignore
      assert_eq(t.due_at("old"), kept)
      assert_eq(t.messages(), 1)
    })
  }
}
