///|
/// The trial with a `rex` of its own first on its PATH, a copy of the
/// stand-in, which `replace_rex` replaces as an upgrade would.
async fn Trial::own_rex(self : Trial) -> Trial {
  let bin = self.db + ".bin"
  @fs.mkdir(bin, allow_existing=true)
  let t = { ..self, path: bin + ":" + self.path, }
  t.replace_rex()
  t
}

///|
/// Replace the trial's own `rex` at once, as an upgrade does: a new file,
/// longer by a line, renamed over the old.
async fn Trial::replace_rex(self : Trial) -> Unit {
  let rex = self.db + ".bin/rex"
  let was = if @fs.exists(rex) { @fs.read_text(rex) } else { "" }
  let stand_in = @fs.read_text(
    @env.current_dir().unwrap() + "/tests/standins/rex",
  )
  @fs.write_text(
    rex + ".new",
    stand_in + "#\{was.length()}\n",
    permission=0o755,
  )
  @fs.rename(rex + ".new", rex, replace=true)
}

///|
/// Each delivery typed so far, as the stand-in keeps them.
async fn Trial::delivered(self : Trial) -> String {
  let path = self.db + ".deliver-calls"
  if @fs.exists(path) {
    @fs.read_text(path)
  } else {
    ""
  }
}

///|
/// The refusals in a row kept of the trial's server.
async fn Trial::refusals(self : Trial) -> Int64 {
  let store = jobs_store(self.db)
  defer store.close()
  store.read(tx => {
    tx.query("SELECT COALESCE(MAX(failures),0) FROM fast_checks", [])[0].int64(
      0,
    )
  })
}

///|
/// The Rex calls of one idle pass, in all.
async fn Trial::idle_total(self : Trial) -> Int32 {
  self.idle_calls().values().fold(init=0, (n, c) => n + c)
}

///|
/// A Codex origin, waiting, in `block:a` of the trial's own `rex`, whose
/// server refuses `rex do` for `passes` passes an hour apart: their calls.
async fn Trial::refused_for(self : Trial, passes : Int32) -> Int32 {
  self.reply({ "fact": "f", "next": "await", "status": "waiting" })
  self.conversation("block:a", "thread-a")
  self.create_in(self.in_rex("block:a", "thread-a"), "a") |> ignore
  self.settle()
  @fs.write_text(self.db + ".rex-do", "fail")
  let mut spent = 0
  for pass in 1..<=passes {
    self.clock(1000000L + pass.to_int64() * HOUR)
    spent += self.idle_total()
  }
  spent
}

///|
/// The calls of each later pass, numbered on from `first`, to `last`.
async fn Trial::passes(
  self : Trial,
  first : Int32,
  last : Int32,
) -> Array[Int32] {
  let calls = []
  for pass in first..<=last {
    self.clock(1000000L + pass.to_int64() * HOUR)
    calls.push(self.idle_total())
  }
  calls
}

///|
async test "a local rex replaced while its server is backed off is probed on the next pass, once: 82 calls over 20 refused and 17 recovered passes, where the schedule spent 114" {
  trial(t => {
    let t = t.own_rex()
    // Probes at passes 1, 3, 6, 11 and 20; the next scheduled at 37.
    assert_eq(t.refused_for(20), 65)
    let delivered = t.delivered()
    t.replace_rex()
    @fs.remove(t.db + ".rex-do")
    let after = t.passes(21, 37)
    assert_eq(after, Array::make(17, 1))
    assert_eq(65 + after.fold(init=0, (n, c) => n + c), 82)
    assert_eq(
      t.origins_by_id()["a"],
      (Json::boolean(true), Json::string("live")),
    )
    // No false stop, nothing typed again.
    assert_eq(t.shown("a"), "waiting")
    assert_eq(t.delivered(), delivered)
  })
}

///|
async test "after 10 refused passes, 33 calls, a replaced rex answers on the 11th in one call" {
  trial(t => {
    let t = t.own_rex()
    assert_eq(t.refused_for(10), 33)
    t.replace_rex()
    @fs.remove(t.db + ".rex-do")
    assert_eq(t.passes(11, 12), [1, 1])
  })
}

///|
async test "a rex unchanged, a server that recovers alone, or a record from before keeps the scheduled probe at pass 37" {
  for case in ["unchanged", "from before"] {
    trial(t => {
      let t = t.own_rex()
      assert_eq(t.refused_for(20), 65, msg=case)
      if case == "from before" {
        t.sql("UPDATE fast_checks SET rex=NULL")
        t.replace_rex()
      }
      @fs.remove(t.db + ".rex-do")
      let want = Array::make(16, 3)
      want.push(1)
      assert_eq(t.passes(21, 37), want, msg=case)
    })
  }
}

///|
async test "a replaced rex still refusing costs one probe more, and the schedule keeps pass 37" {
  trial(t => {
    let t = t.own_rex()
    assert_eq(t.refused_for(20), 65)
    t.replace_rex()
    let want = [4]
    for _ in 22..<=36 {
      want.push(3)
    }
    want.push(4)
    assert_eq(t.passes(21, 37), want)
    // A second replacement hints once more; the first is spent.
    t.replace_rex()
    assert_eq(t.passes(38, 39), [4, 3])
  })
}

///|
async test "a replacement met by an outage or another host is spent, learns nothing and keeps the schedule" {
  // Down as it supports `do`: back up, no hint is left, the schedule's
  // probe at 37 answers.
  trial(t => {
    let t = t.own_rex()
    assert_eq(t.refused_for(20), 65)
    t.replace_rex()
    @fs.remove(t.db + ".rex-do")
    @fs.write_text(t.db + ".rex-down", "")
    assert_eq(
      t.idle_calls(),
      Map::from_array([(glanced("block:a"), 1), ("whoami --json", 1)]),
    )
    @fs.remove(t.db + ".rex-down")
    let want = Array::make(15, 3)
    want.push(1)
    assert_eq(t.passes(22, 37), want)
    assert_eq(t.shown("a"), "waiting")
  })
  // Refused while another host answers whoami: no failure learned, so
  // 37 is still the probe, refused there.
  trial(t => {
    let t = t.own_rex()
    assert_eq(t.refused_for(20), 65)
    t.replace_rex()
    @fs.write_text(t.db + ".rex-host", "host-other")
    assert_eq(
      t.idle_calls(),
      Map::from_array([(glanced("block:a"), 1), ("whoami --json", 1)]),
    )
    @fs.remove(t.db + ".rex-host")
    let want = Array::make(15, 3)
    want.push(4)
    assert_eq(t.passes(22, 37), want)
    assert_eq(t.shown("a"), "waiting")
  })
}

///|
async test "a replaced rex probes a server shared by two origins once, each judged by its own block, a switched thread and a closure seen in that pass" {
  trial(t => {
    let t = t.own_rex()
    t.reply({ "fact": "f", "next": "await", "status": "waiting" })
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "a") |> ignore
    t.conversation("block:b", "thread-b")
    t.create_in(t.in_rex("block:b", "thread-b"), "b") |> ignore
    t.settle()
    @fs.write_text(t.db + ".rex-do", "fail")
    let both = ["block:a", "block:b"]
    assert_eq(t.idle_calls(), as_before(both, probe="block:a"))
    assert_eq(t.idle_calls(), as_before(both))
    assert_eq(t.idle_calls(), as_before(both, probe="block:a"))
    // Skipped now: replaced, still refused, one probe for both.
    t.replace_rex()
    assert_eq(t.idle_calls(), as_before(both, probe="block:a"))
    assert_eq(t.idle_calls(), as_before(both))
    // The schedule's probe, refused: the next is 4 passes away.
    assert_eq(t.idle_calls(), as_before(both, probe="block:a"))
    // Replaced again, answering: block:a closed, block:b switched.
    t.replace_rex()
    @fs.remove(t.db + ".rex-do")
    t.close_block("block:a")
    t.shows("block:b", "thread-other")
    assert_eq(
      t.idle_calls(),
      Map::from_array([
        (glanced("block:a"), 1),
        ("whoami --json", 1),
        ("block inspect block:a --json", 1),
        (glanced("block:b"), 1),
      ]),
    )
    assert_eq(t.shown("a"), "stopped")
    assert_eq(t.shown("b"), "waiting")
    assert_eq(t.origins_by_id()["b"].0, Json::boolean(false))
    assert_eq(t.idle_calls(), Map::from_array([(glanced("block:b"), 1)]))
  })
}

///|
async test "a resident runner probes a backed-off server within two passes of its rex replaced, not at the schedule" {
  trial(t => {
    let t = t.own_rex()
    t.reply({ "fact": "f", "next": "await", "status": "waiting" })
    t.conversation("block:a", "thread-a")
    t.create_in(t.in_rex("block:a", "thread-a"), "a") |> ignore
    t.settle()
    @fs.write_text(t.db + ".rex-do", "fail")
    let calls = t.db + ".rex-calls"
    let probe = glanced("block:a")
    let job = queued_id(t.runner(["start"]))
    // Three refusals in a row, kept: the next probe is 4 passes away.
    @async.with_timeout(60000, () => {
      while t.refusals() < 3L {
        @async.sleep(50)
      }
    })
    t.replace_rex()
    @fs.remove(t.db + ".rex-do")
    let before = @fs.read_text(calls).length()
    @async.with_timeout(60000, () => {
      while !@fs.read_text(calls)[before:].to_owned().contains(probe) {
        @async.sleep(50)
      }
    })
    t.runner(["stop"]) |> ignore
    ignore(job)
    let since = @fs.read_text(calls)[before:].to_owned().split("\n")
    let passes = since
      .iter()
      .take_while(l => l != probe)
      .filter(l => l == "whoami --json")
      .count()
    assert_true(passes <= 2, msg="\{passes} passes before the probe")
    assert_eq(t.shown("a"), "waiting")
  })
}
