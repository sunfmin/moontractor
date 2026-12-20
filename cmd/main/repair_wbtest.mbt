///|
/// Repair `n` of the stand-in's checkout `fixes` moves to `status`, closed for `reason`, and the
/// tracker's change stream says so at cursor `cursor`.
async fn Trial::repair_moves(
  self : Trial,
  n : Int32,
  status : String,
  cursor : String,
  reason? : String,
) -> Unit {
  @fs.write_text("\{self.db}.fixes.\{n}.status", status)
  if reason is Some(why) {
    @fs.write_text("\{self.db}.fixes.\{n}.reason", why)
  }
  @fs.write_text(
    self.db + ".events",
    "{\"changes\":[{\"kind\":\"issue\",\"checkout\":\"fixes\",\"number\":\{n}}],\"cursor\":\"\{cursor}\"}",
  )
}

///|
/// An exploration that opens a repair on the tracker and keeps waiting.
fn repair_opened() -> Json {
  merged(opening(title="Status reads the whole history"), {
    "wake_seconds": Json::null(),
    "fact": "status reads the whole history: 3.1 s",
    "problem": "slow status",
    "next": "verify the repair once it lands",
    "lead": "whether other reads walk the whole history too",
  })
}

///|
/// Ongoing mandate `id`, granted the checkout `fixes`, whose check waits on
/// issue 1 of `app` (followed when `follow`) and whose exploration opened
/// issue 2 of `fixes`:
/// answers when its next exploration is due, in clock milliseconds.
async fn Trial::waits_with_repair(
  self : Trial,
  id : String,
  follow~ : Bool,
) -> Int64 {
  self.seed(1, "Old work", status="closed")
  self.explorer(id, follow~)
  self.runner(["grant", id, "--checkout", "fixes", "--revision", "1"]) |> ignore
  let waiting : Json = {
    "fact": "client B is not on this host",
    "next": "run the cross-client check once client B is here",
    "status": "waiting",
    "lead": "where status spends its time",
  }
  self.reply(
    if follow {
      merged(waiting, { "await": "linked" })
    } else {
      waiting
    },
  )
  self.once("waiting") |> ignore
  self.clock(self.due_at(id))
  self.reply(repair_opened())
  let out = self.once("waiting")
  assert_true(
    out is { "tracker": { "status": "done", "issue": 2, .. }, .. },
    msg=out.stringify(),
  )
  self.due_at(id)
}

///|
async test "a repair opened while a followed source waits wakes its mandate once when it closes" {
  trial(t => {
    let explore_at = t.waits_with_repair("self", follow=true)
    let start = 1000000L + 900000L
    let told = t.messages()
    // Filing and work under way wake nothing, and the source stays the same.
    t.clock(start + 60000L)
    t.briefing(["tick"]) |> ignore
    t.repair_moves(2, "working", "c1")
    t.clock(start + 120000L)
    t.briefing(["tick"]) |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), told)
    assert_true(
      t.plan("self") is { "wakes_on": String(on), "awaits": String(what), .. } &&
      what.contains("app#1") &&
      what.contains("fixes#2") &&
      on.contains("fixes#2"),
      msg=t.plan("self").stringify(),
    )
    // Its closure, before the next exploration, returns once, naming it.
    t.repair_moves(2, "closed", "c2")
    t.clock(start + 180000L)
    t.briefing(["tick"]) |> ignore
    t.briefing(["tick"]) |> ignore
    assert_true(start + 180000L < explore_at)
    t.reply({
      "fact": "the repair landed: status takes 0.2 s",
      "problem": "slow status",
      "resolved": true,
      "next": "run the cross-client check once client B is here",
      "status": "waiting",
      "await": "linked",
    })
    t.once("waiting") |> ignore
    assert_eq(t.messages(), told + 1)
    let back = t.queued("thread-a")[told]
    assert_true(back.contains("fixes#2"), msg=back)
    // Replay and restart repeat nothing.
    t.briefing(["tick"]) |> ignore
    t.clock(start + 240000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), told + 1)
    // A later material change of the source still returns once.
    t.issue(3, comments=[("owner", "client B is installed")])
    t.briefing(["tick"]) |> ignore
    t.briefing(["tick"]) |> ignore
    t.reply({
      "fact": "the cross-client check passes",
      "check": 1,
      "validation": "test",
      "reference": "cross-client run",
      "next": "watch for a regression",
      "status": "waiting",
    })
    t.once("waiting") |> ignore
    assert_eq(t.messages(), told + 2)
    // Its closure read by the turn it woke, the repair is followed no more.
    let shown = t.briefing(["show", "self"])
    assert_true(
      shown is { "sources": { "self": "app#1", .. }, "repairs": Object(r), .. } &&
      r.is_empty(),
      msg=shown.stringify(),
    )
    assert_true(
      t.queued("thread-a")[told + 1].contains("client B is installed"),
      msg=t.queued("thread-a")[told + 1],
    )
    t.clock(start + 300000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), told + 2)
  })
}

///|
async test "with no source a repair becomes the source and wakes once; a disabled mandate is never woken" {
  trial(t => {
    t.waits_with_repair("self", follow=false) |> ignore
    let told = t.messages()
    t.clock(1000000L + 960000L)
    t.briefing(["tick"]) |> ignore
    let shown = t.briefing(["show", "self"])
    assert_true(
      shown
      is { "sources": { "self": "fixes#2", .. }, "repairs": Object(r), .. } &&
      r.is_empty(),
      msg=shown.stringify(),
    )
    t.repair_moves(2, "closed", "c1")
    t.clock(1000000L + 1020000L)
    t.briefing(["tick"]) |> ignore
    t.reply({ "fact": "landed", "next": "verify", "status": "waiting" })
    t.once("waiting") |> ignore
    assert_eq(t.messages(), told + 1)
    assert_true(
      t.queued("thread-a")[told].contains("fixes#2"),
      msg=t.queued("thread-a")[told],
    )
  })
  trial(t => {
    t.waits_with_repair("self", follow=true) |> ignore
    let told = t.messages()
    t.runner(["disable", "self"]) |> ignore
    t.clock(1000000L + 960000L)
    t.briefing(["tick"]) |> ignore
    t.repair_moves(2, "closed", "c1")
    t.clock(1000000L + 1020000L)
    t.briefing(["tick"]) |> ignore
    t.once("idle") |> ignore
    t.clock(1000000L + 2L * 86400000L)
    t.once("idle") |> ignore
    assert_eq(t.messages(), told)
  })
}

///|
async test "a repair whose first read already holds a person's word wakes nothing" {
  trial(t => {
    @fs.write_text(
      t.db + ".fixes.2.comments",
      "{\"by\":\"owner\",\"text\":\"status is slow here too\"}\n",
    )
    t.waits_with_repair("self", follow=true) |> ignore
    let told = t.messages()
    let start = 1000000L + 900000L
    t.clock(start + 60000L)
    t.briefing(["tick"]) |> ignore
    t.repair_moves(2, "working", "c1")
    t.clock(start + 120000L)
    t.briefing(["tick"]) |> ignore
    t.once("idle") |> ignore
    assert_eq(t.messages(), told)
  })
}
