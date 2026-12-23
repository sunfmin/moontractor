///|
/// The details of turn `n` of `index` as `runner turn` gives them, but for
/// its outcome, which moves on.
async fn Trial::kept_details(self : Trial, n : Int32) -> String {
  guard self.turn("index", n) is Object(fields) else { fail("no details") }
  fields.remove("outcome")
  Json::object(fields).stringify()
}

///|
/// Deliver the due turn `n` of `index` and answer it: its details before the
/// answer.
async fn Trial::told_rules(self : Trial, n : Int32) -> String {
  self.clock(1000000L + n.to_int64() * HOUR)
  self.once("delivered") |> ignore
  let details = self.kept_details(n)
  self.reply({ "fact": "f\{n}", "next": "n\{n}", "status": "ready" })
  self.answer_turn("index", n)
  self.pass() |> ignore
  details
}

///|
async test "each distinct rules text is stored once, and every turn's details stay as delivered: an earlier build's whole copy, another policy and its undo, and a build whose rules differ" {
  trial(t => {
    t.enroll("index", options=["--mode", "ongoing"])
    t.sql("UPDATE enrollment SET explore=0")
    let told = [t.told_rules(1)]
    // As a build before the step kept it: whole, in the turn's own row.
    t.sql(
      "UPDATE attempts SET context=json_set(context,'$.rules',(SELECT text FROM turn_rules))",
    )
    for undo in before_landings_stay {
      t.sql(undo)
    }
    let step = @core.migrations.search_by(m => m.contains("landings_at"))
    t.sql("PRAGMA user_version = \{step.unwrap()}")
    assert_eq(t.kept_details(1), told[0])
    told.push(t.told_rules(2))
    told.push(t.told_rules(3))
    assert_eq(t.rows("SELECT count(*) FROM turn_rules"), "1\n")
    // Another policy, other rules.
    t.sql("UPDATE enrollment SET explore=2")
    told.push(t.told_rules(4))
    t.sql("UPDATE enrollment SET explore=0")
    assert_eq(t.rows("SELECT count(*) FROM turn_rules"), "2\n")
    for i, details in told {
      assert_eq(t.kept_details(i + 1), details)
    }
    // The rules an earlier build gave are never read as this build's.
    t.sql("UPDATE turn_rules SET text='Earlier \"rules\".' WHERE serial=1")
    let now = t.told_rules(5)
    assert_eq(t.kept_details(5), now)
    assert_eq(t.kept_details(1), told[0])
    assert_eq(t.kept_details(4), told[3])
    for n in [2, 3] {
      assert_true(
        t.kept_details(n).contains("\"rules\":\"Earlier \\\"rules\\\".\""),
      )
    }
    assert_false(now.contains("Earlier"))
    assert_eq(
      t.rows(
        "SELECT turn,json_type(context,'$.rules') FROM attempts ORDER BY turn",
      ),
      "1|text\n2|integer\n3|integer\n4|integer\n5|integer\n",
    )
    assert_eq(t.queued("thread-main").length(), 5)
  })
}
