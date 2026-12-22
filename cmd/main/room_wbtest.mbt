///|
/// Mandate `ship`, following a goal of the app issue and six finished ones
/// of `fixes`, its first turn answered: the lines of its linked evidence,
/// the last issue's last, `tail` ending it.
async fn Trial::finished_beside(self : Trial, tail : String) -> Array[String] {
  let members = [("app#1", "under_way")]
  for n in 1..<=6 {
    self.seed(n, "Work number \{n}", status="closed")
    let f = "\{self.db}.fixes.\{n}"
    @fs.write_text(f + ".reason", "landed as bdee9d6")
    let text = if n == 6 { tail } else { String::make(530, 'x') }
    @fs.write_text(f + ".comments", said("owner", text).stringify())
    members.push(("fixes#\{n}", "finished"))
  }
  self.app(0, "working")
  self.goal_of(0, members)
  self.conversation("block:a", "thread-a")
  self.create_in(self.in_rex("block:a", "thread-a"), "ship") |> ignore
  self.briefing(["follow", "ship", "--source", "goal:7", "--revision", "1"])
  |> ignore
  self.briefing(["tick"]) |> ignore
  self.reply({
    "fact": "the app issue is still open",
    "next": "verify once it lands",
    "status": "waiting",
    "await": "linked",
  })
  self.once("waiting") |> ignore
  let lines = self.last_evidence().split("\n").map(l => l.to_owned()).collect()
  assert_eq(lines.length(), 8)
  assert_true(lines[7].has_suffix(tail), msg=lines[7])
  lines
}

///|
/// The linked evidence the last turn kept.
async fn Trial::last_evidence(self : Trial) -> String {
  self
  .rows(
    "SELECT json_extract(context,'$.linked[0]') FROM attempts ORDER BY turn DESC LIMIT 1",
  )
  .trim_end()
  .to_owned()
}

///|
/// The owner comments on the app issue, `texts` now all it holds: the one
/// message that delivers.
async fn Trial::app_says(
  self : Trial,
  n : Int32,
  texts : Array[String],
) -> String {
  let told = self.messages()
  self.app(n, "working", comments=texts.map(t => said("owner", t)))
  self.once("unchanged") |> ignore
  self.once("idle") |> ignore
  assert_eq(self.messages(), told + 1)
  self.queued("thread-a")[told]
}

///|
async test "an unchanged issue the room for linked evidence leaves out is no news, nor when room returns, from an older build's cut too" {
  let tail = "已验收，没有问题"
  // Where the room ends in the last line: in its issue's name, state,
  // landing and comment, at its end, and one character past it.
  let whole = "ship fixes#6 finished in tracker landed as bdee9d6 — #1 owner: "
    .iter()
    .count() +
    tail.iter().count()
  for older in [false, true] {
    @async.with_task_group(group => {
      for at in [11, 24, 45, whole - 3, whole, whole + 1] {
        group.spawn_bg(() => {
          trial(t => {
            let lines = t.finished_beside(tail)
            let before = lines[:7]
              .iter()
              .fold(init=0, (n, l) => n + l.iter().count() + 1)
            // The app issue's line grows by " — #1 owner: " and the text.
            let long = "grown " + String::make(3600 - at - before - 13 - 6, 'y')
            let grown = t.app_says(1, [long])
            assert_true(grown.contains("grown yyy"), msg=grown)
            assert_false(grown.contains("fixes#"), msg=grown)
            // Whole lines alone, and the rest named.
            lines[1] = "ship app#1 working — #1 owner: " + long
            let kept = t.last_evidence()
            let left_out = kept.contains("left out here")
            assert_eq(left_out, at <= whole)
            assert_true(kept.iter().count() < 3600)
            for l in kept.split("\n") {
              assert_true(
                lines.contains(l.to_owned()) || l.has_prefix("…[left out"),
                msg=l.to_owned(),
              )
            }
            if older {
              // What a build before it kept: the text cut at 3600 characters.
              let cut = String::from_iter(lines.join("\n").iter().take(3600))
              t.sql(
                "UPDATE attempts SET context=json_set(context,'$.linked[0]','\{cut}') WHERE turn=(SELECT max(turn) FROM attempts)",
              )
              t.sql("UPDATE following SET evidence='\{cut}'")
            }
            // Three short comments take the long one's place: room again.
            let back = t.app_says(2, [long, "a", "b", "shrunk"])
            assert_true(back.contains("shrunk"), msg=back)
            assert_false(back.contains("fixes#"), msg=back)
            assert_true(t.last_evidence().has_suffix(lines[7]))
          })
        })
      }
    })
  }
}

///|
async test "what changed on an issue left out is told once, at once when it permits action and else as room returns" {
  trial(t => {
    let tail = String::make(400, 'w')
    let last = t.finished_beside(tail)[7]
    let long = String::make(540, 'y')
    t.app_says(1, [long]) |> ignore
    assert_false(t.last_evidence().contains(last))
    // Another landing of finished work wakes no one, and is not shown yet.
    let quiet = t.messages()
    t.repair_moves(6, "closed", "q1", reason="landed as c0ffee1")
    t.once("idle") |> ignore
    assert_eq(t.messages(), quiet)
    let back = t.app_says(2, [long, "a", "b", "c"])
    assert_true(back.contains("fixes#6"), msg=back)
    assert_false(back.contains("fixes#5"), msg=back)
    assert_false(t.app_says(3, [long, "a", "b", "c", "d"]).contains("fixes#6"))
    // A person's word on it, the evidence full again, goes first; read
    // again before its turn, it keeps its place.
    t.app_says(4, [long, "a", "b", "c", "d", String::make(540, 'z')]) |> ignore
    @fs.write_text(
      t.db + ".fixes.6.comments",
      said("owner", tail).stringify() +
      "\n" +
      said("owner", "please reopen").stringify(),
    )
    t.repair_moves(6, "closed", "q2")
    t.briefing(["tick"]) |> ignore
    t.repair_moves(5, "closed", "q3", reason="landed as c0ffee2")
    t.briefing(["tick"]) |> ignore
    let told = t.messages()
    t.once("unchanged") |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), told + 1)
    let word = t.queued("thread-a")[told]
    assert_true(word.contains("please reopen"), msg=word)
  })
}
