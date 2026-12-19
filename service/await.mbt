///|
/// Why an await beside a ready report is refused.
let await_status : String = "await goes with status waiting or blocked"

///|
/// Why an await of linked evidence is refused where nothing is followed.
let await_unfollowed : String = "await linked needs a followed source, and none is: await installed:PROGRAM>=VERSION or owner, or give wake_seconds"

///|
/// What a report's `await` names, checked: `linked` (a material change of
/// the followed source), `owner`, or `installed:PROGRAM>=VERSION` (or `>`),
/// a program the runner finds on its PATH and asks only `--version`
/// (docs/adr/0014). None when the report names none; Err says why one is
/// refused.
fn awaited_of(json : Json, followed : Bool) -> Result[String?, String] {
  let named = field(json, "await")
  if named == "" {
    return Ok(None)
  }
  guard field(json, "status") is ("waiting" | "blocked") else {
    return Err(await_status)
  }
  match named {
    "owner" => Ok(Some(named))
    "linked" if followed => Ok(Some(named))
    "linked" => Err(await_unfollowed)
    _ =>
      match installed(named) {
        Some(_) => Ok(Some(named))
        None =>
          Err(
            "await is linked, owner, or installed:PROGRAM>=VERSION (or >), PROGRAM a plain name on the PATH and VERSION digits and dots",
          )
      }
  }
}

///|
/// How the wake an awaited installation makes begins.
let await_came : String = "its await came: "

///|
/// Why a mandate is due once `installed:` await `named` came, as `seen`.
fn came_why(named : String, seen : String) -> String {
  "\{await_came}\{named[10:]} is installed (\{seen})"
}

///|
/// The `installed:` await a wake `why` says came, or None when it is no
/// such wake.
fn came_of(why : String) -> String? {
  guard why.strip_prefix(await_came) is Some(rest) &&
    rest.split_once(" is installed (") is Some((named, _)) else {
    return None
  }
  Some("installed:" + named.to_owned())
}

///|
/// The program, the comparison and the version an `installed:` await
/// names, or None when it is not one.
fn installed(named : String) -> (String, Bool, Array[Int32])? {
  guard named.strip_prefix("installed:") is Some(rest) else { return None }
  let (program, strict, version) = match rest.split_once(">=") {
    Some((p, v)) => (p, false, v)
    None =>
      match rest.split_once(">") {
        Some((p, v)) => (p, true, v)
        None => return None
      }
  }
  guard checkout_name(program.to_owned()) &&
    version_of(version.to_owned()) is Some(parts) &&
    parts.length() > 0 else {
    return None
  }
  Some((program.to_owned(), strict, parts))
}

///|
/// The numbers of a version of digits and dots, or None.
fn version_of(text : String) -> Array[Int32]? {
  let parts = []
  for part in text.split(".") {
    guard positive(part) || part == "0" else { return None }
    parts.push(@string.parse_int(part) catch { _ => return None })
  }
  Some(parts)
}

///|
/// The first version of digits and dots in what a program printed.
fn printed_version(out : String) -> Array[Int32]? {
  for word in out.split(" ") {
    let t = word.trim()
    let w = t.strip_prefix("v").unwrap_or(t).to_owned()
    if w.contains(".") && version_of(w) is Some(parts) {
      return Some(parts)
    }
  }
  None
}

///|
/// Whether version `got` is past `want` (`strict`) or at least `want`.
fn reaches(got : Array[Int32], want : Array[Int32], strict : Bool) -> Bool {
  let n = got.length().max(want.length())
  for i in 0..<n {
    let g = got.get(i).unwrap_or(0)
    let w = want.get(i).unwrap_or(0)
    if g != w {
      return g > w
    }
  }
  !strict
}

///|
/// Whether an installation mandate `id` awaits may still wake it: not once
/// it has ended (completed, stopped, expired), whatever its enrollment
/// still names.
fn may_wake(tx : @db.Tx, id : String) -> Bool raise {
  !(latest(tx, id, now(tx)) is Some(b) && b.ended())
}

///|
/// Check each waiting mandate's `installed:` await on this host, with no
/// model: its program is run with `--version` alone, for at most five
/// seconds. Met, the mandate is due now, its await cleared; else what was
/// seen is kept, written only when it changed (docs/adr/0014). A mandate
/// that has ended, before its turn in the queue or while its program ran,
/// is not asked, and nothing its program answered is kept.
async fn check_awaits(job : @jobs.Job) -> Unit {
  let waiting = job.store.read(tx => {
    guard @jobs.owns(tx, job.id, @jobs.pid()) else { return [] }
    tx
    .query(
      "SELECT id,awaits FROM enrollment WHERE awaits LIKE 'installed:%' ORDER BY id",
      [],
    )
    .map(r => (r.text(0), r.text(1)))
  })
  for pair in waiting {
    let (id, named) = pair
    guard installed(named) is Some((program, strict, want)) &&
      job.store.read(tx => may_wake(tx, id)) else {
      continue
    }
    serve(Some(id))
    let began = @async.now()
    let ran = Some(
      @async.with_timeout(5000, () => {
        @process.run(
          program,
          ["--version"],
          stdin=Empty,
          stdout=Collect,
          stderr=Discard,
          accepted_exit_code=_ => true,
        )
      }),
    ) catch {
      _ => None
    }
    let got = ran.bind(r => printed_version(r.stdout_text()))
    note(
      program,
      ["--version"],
      "",
      got is Some(_),
      ran.map_or("", r => r.stdout_text()),
      @async.now() - began,
    )
    serve(None)
    let seen = match got {
      Some(v) => "\{program} \{v.map(n => n.to_string()).join(".")}"
      None => "\{program} answered no version (not installed?)"
    }
    let met = got is Some(v) && reaches(v, want, strict)
    job.store.write(dry_run=false, tx => {
      if !may_wake(tx, id) {
        return
      }
      if met {
        tx.execute(
          "UPDATE enrollment SET awaits=NULL,awaited=?,due=?,hold=0,phase='unblock',why=? WHERE id=? AND awaits=?",
          [
            Text(seen),
            Int64(@jobs.clock(tx)),
            Text(came_why(named, seen)),
            Text(id),
            Text(named),
          ],
        )
        if tx.query("SELECT changes()", [])[0].int(0) == 1 {
          tx.change(
            kind="await",
            id~,
            from=Some(Json::string(named)),
            to=Some(Json::string(seen)),
          )
        }
      } else {
        tx.execute(
          "UPDATE enrollment SET awaited=? WHERE id=? AND awaits=? AND COALESCE(awaited,'')<>?",
          [Text(seen), Text(id), Text(named), Text(seen)],
        )
      }
    })
    |> ignore
  }
}
