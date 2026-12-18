///|
/// A mandate's origin: the agent conversation, in a Rex terminal block, that
/// created it or was bound to it (docs/adr/0013). A wake is delivered there
/// and its report comes back from there; its block's closure stops the
/// mandate. Identity alone: it grants nothing, enrolls nothing.
priv struct Origin {
  serial : Int32
  id : String
  /// The Rex server's address, as `rex whoami` named it.
  server : String
  /// The server's host id: what proves a later answer comes from it.
  host : String
  rex_session : String
  block : String
  /// `codex` or `claude-code`.
  engine : String
  /// The engine's own conversation id: Codex's thread, Claude Code's session.
  conversation : String
  /// Where the engine keeps it: Codex's home.
  home : String?
  dir : String?
  /// The turns delivered to it.
  turns : Int32
}

///|
/// The columns of `origins` an `Origin` reads, in its order.
let origin_columns : String = "serial,id,server,host,rex_session,block,engine,conversation,home,dir,turns"

///|
fn origin_of(r : @moondb.Row) -> Origin raise {
  {
    serial: r.int(0),
    id: r.text(1),
    server: r.text(2),
    host: r.text(3),
    rex_session: r.text(4),
    block: r.text(5),
    engine: r.text(6),
    conversation: r.text(7),
    home: if r.is_null(8) {
      None
    } else {
      Some(r.text(8))
    },
    dir: if r.is_null(9) {
      None
    } else {
      Some(r.text(9))
    },
    turns: r.int(10),
  }
}

///|
/// Mandate `id`'s bound origin, if any.
fn bound(tx : @db.Tx, id : String) -> Origin? raise {
  tx
  .query("SELECT \{origin_columns} FROM origins WHERE id=? AND ended IS NULL", [
    Text(id),
  ])
  .get(0)
  .map(origin_of)
}

///|
/// The calling process's place, as its environment names it: its Rex block
/// and its agent conversation, before any check.
priv struct Caller {
  block : String
  engine : String
  conversation : String
  home : String?
}

///|
fn variable(name : String) -> String? {
  match @env.get_env_var(name) {
    Some(v) if !v.trim().is_empty() => Some(v.trim().to_owned())
    _ => None
  }
}

///|
/// Where the calling process runs: a Rex block and an agent conversation,
/// or why it runs in none. A block or a pid alone names no conversation.
fn caller() -> Result[Caller, String] {
  guard variable("REX_BLOCK") is Some(block) else {
    return Err("not run in a Rex terminal block (no REX_BLOCK)")
  }
  let (engine, conversation) = match
    (variable("CODEX_THREAD_ID"), variable("CLAUDE_CODE_SESSION_ID")) {
    (Some(thread), _) => ("codex", thread)
    (None, Some(session)) => ("claude-code", session)
    _ =>
      return Err(
        "no agent conversation in the environment (neither CODEX_THREAD_ID nor CLAUDE_CODE_SESSION_ID)",
      )
  }
  let home = if engine == "codex" {
    match variable("CODEX_HOME") {
      Some(h) => Some(h)
      None => variable("HOME").map(h => h + "/.codex")
    }
  } else {
    None
  }
  Ok({ block, engine, conversation, home, })
}

///|
/// What `rex` answered: its exit code and stdout, or -1 when it did not
/// answer in time. Never starts a server (`--autostart=false`).
async fn rex(server : String?, args : Array[String]) -> (Int32, String) {
  let target = match server {
    Some(s) => ["-S", s]
    None => []
  }
  let ran = Some(
    @async.with_timeout(10000, () => {
      @process.run(
        "rex",
        [..target, "--autostart=false", ..args],
        stdin=Empty,
        stdout=Collect,
        stderr=Discard,
        accepted_exit_code=_ => true,
      )
    }),
  ) catch {
    _ => None
  }
  match ran {
    Some(r) => (r.exit_code, r.stdout_text())
    None => (-1, "")
  }
}

///|
/// The calling conversation, verified by its Rex server: the block `rex
/// whoami` names must be the caller's own.
async fn capture() -> Result[(Caller, Json), String] {
  let who = caller()
  guard who is Ok(c) else { return Err(who.unwrap_err()) }
  let (code, out) = rex(None, ["whoami", "--json"])
  let json = @json.parse(out) catch { _ => Json::null() }
  guard code == 0 &&
    json
    is {
      "block_id": String(block),
      "session_id": String(_),
      "host_id": String(_),
      "endpoint": String(_),
      ..
    } &&
    block == c.block else {
    return Err(
      "rex whoami did not confirm block \{c.block} (exit \{code}): no origin is bound",
    )
  }
  Ok((c, json))
}

///|
/// Bind `caller`, verified, as mandate `id`'s origin: any other ends,
/// rebound, its outstanding turns superseded. One already bound to the same
/// conversation stays as it is.
fn bind_origin(
  tx : @db.Tx,
  id : String,
  c : Caller,
  who : Json,
  why : String,
) -> Json raise {
  guard who
    is {
      "endpoint": String(server),
      "host_id": String(host),
      "session_id": String(session),
      ..
    } else {
    fail("unverified")
  }
  if bound(tx, id) is Some(o) {
    if o.host == host.to_string() &&
      o.block == c.block &&
      o.conversation == c.conversation {
      return origin_json(o, "bound")
    }
    end_origin(tx, o, "rebound to another conversation", "rebound")
  }
  tx.execute(
    "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,home,dir,bound,why,state) VALUES(?,?,?,?,?,?,?,?,?,?,?,'bound')",
    [
      Text(id),
      Text(server.to_string()),
      Text(host.to_string()),
      Text(session.to_string()),
      Text(c.block),
      Text(c.engine),
      Text(c.conversation),
      match c.home {
        Some(h) => Text(h)
        None => Null
      },
      match @env.current_dir() {
        Some(d) => Text(d)
        None => Null
      },
      Int64(@jobs.clock(tx)),
      Text(why),
    ],
  )
  let o = bound(tx, id).unwrap()
  let shown = origin_json(o, "bound")
  tx.change(kind="origin", id~, from=None, to=Some(shown))
  shown
}

///|
/// End origin `o`'s binding, saying why, its outstanding turns superseded:
/// a late answer from it then finds none.
fn end_origin(
  tx : @db.Tx,
  o : Origin,
  why : String,
  state : String,
) -> Unit raise {
  let at = @jobs.clock(tx)
  tx.execute(
    "UPDATE origins SET ended=?,why=?,state=? WHERE serial=? AND ended IS NULL",
    [Int64(at), Text(why), Text(state), Int(o.serial)],
  )
  tx.execute(
    "UPDATE attempts SET outcome='superseded',ended=? WHERE origin=? AND ended IS NULL AND outcome IN ('delivered','answered')",
    [Int64(at), Int(o.serial)],
  )
  tx.change(
    kind="origin",
    id=o.id,
    from=Some(origin_json(o, "bound")),
    to=Some(origin_json(o, state)),
  )
}

///|
/// End mandate `id`'s turns delivered to an origin and not yet applied,
/// as a pause, steer, stop or disable ends a call in flight: a late answer
/// then finds none, and the next wake delivers a new turn.
fn supersede_delivered(tx : @db.Tx, id : String) -> Unit raise {
  tx.execute(
    "UPDATE attempts SET outcome='superseded',ended=? WHERE id=? AND ended IS NULL AND outcome IN ('delivered','answered')",
    [Int64(@jobs.clock(tx)), Text(id)],
  )
}

///|
fn origin_json(o : Origin, state : String) -> Json {
  {
    "serial": ToJson::to_json(o.serial),
    "id": Json::string(o.id),
    "state": Json::string(state),
    "engine": Json::string(o.engine),
    "conversation": Json::string(o.conversation),
    "block": Json::string(o.block),
    "rex_session": Json::string(o.rex_session),
    "server": Json::string(o.server),
    "host": Json::string(o.host),
    "turns": ToJson::to_json(o.turns),
  }
}

///|
/// The origin of a mandate just created: the conversation that created it,
/// when it runs in Rex and verifies; else why none. Outside Rex, none.
async fn origin_at_create(store : @db.Store, id : String) -> Json? {
  if variable("REX_BLOCK") is None {
    return None
  }
  Some(
    match capture() {
      Err(why) => { "bound": false, "why": Json::string(why) }
      Ok((c, who)) =>
        store.write(dry_run=false, tx => {
          bind_origin(tx, id, c, who, "the conversation that created it")
        }).0 catch {
          _ => { "bound": false, "why": "the store refused the binding" }
        }
    },
  )
}

///|
/// `runner bind ID`: the calling conversation, verified, becomes the
/// mandate's origin, replacing any other. `runner unbind ID`: none, and the
/// mandate runs headless.
async fn rebind(store : @db.Store, id : String, bind : Bool) -> @core.Answer {
  let captured = if bind { Some(capture()) } else { None }
  if captured is Some(Err(why)) {
    return @core.Answer::usage(
      "run bind from the agent conversation in Rex that should be the origin: \{why}",
    )
  }
  store.write(dry_run=false, tx => {
    guard latest(tx, id, now(tx)) is Some(b) else {
      return @core.Answer::usage("no such mandate `\{id}`")
    }
    match captured {
      Some(Ok((c, who))) => {
        guard b.status is ("ready" | "waiting" | "blocked" | "paused") else {
          return @core.Answer::usage(
            "mandate `\{id}` is \{b.status}: only an active or paused mandate takes an origin",
          )
        }
        handoff({
          "runner": "bound",
          "origin": bind_origin(tx, id, c, who, "bound by the owner"),
        })
      }
      _ => {
        guard bound(tx, id) is Some(o) else {
          return @core.Answer::usage("mandate `\{id}` has no bound origin")
        }
        end_origin(tx, o, "unbound by the owner: it runs headless", "unbound")
        handoff({ "runner": "unbound", "origin": origin_json(o, "unbound") })
      }
    }
  }).0
}

///|
/// What a Rex server says of an origin's block now.
priv enum Liveness {
  /// The block is there.
  Live
  /// The verified server holds no block by that id: it was closed.
  Closed
  /// Nothing can be told: the server is down, another, or did not answer.
  Unknown(String)
}

///|
/// Ask `o`'s server about its block: whoami must name the same host, then
/// the block is looked up by its full id, unscoped, so a block moved to
/// another session is still found. Only "not found" (exit 3) on the
/// verified server is closure; a timeout, a failure or another server is
/// never.
async fn liveness(o : Origin) -> Liveness {
  let (code, out) = rex(Some(o.server), ["whoami", "--json"])
  let who = @json.parse(out) catch { _ => Json::null() }
  guard code == 0 && who is { "host_id": String(host), .. } else {
    return Unknown("its Rex server did not answer (exit \{code})")
  }
  guard host == o.host else {
    return Unknown("another Rex server answers at \{o.server}")
  }
  match rex(Some(o.server), ["block", "inspect", o.block, "--json"]).0 {
    0 => Live
    3 => Closed
    code => Unknown("rex block inspect exited \{code}")
  }
}

///|
/// Whether a turn queued to `o`'s conversation would run in sight, where
/// the owner made the mandate (docs/adr/0013).
priv enum Showing {
  /// Its block shows it now.
  Shown
  /// Its block was closed.
  Ended
  /// Not shown, or not known to be: why, and how the owner goes on.
  Hidden(String)
}

///|
/// The characters of a thread id Codex's terminal title shows before it
/// cuts it with "...": 29 of 36, measured on codex-cli 0.179.0.
let title_id_chars : Int32 = 29

///|
/// Whether a terminal title Codex set names `thread`: one of its items,
/// " | " apart, is that thread id whole, or cut as Codex cuts it.
fn names_thread(title : String, thread : String) -> Bool {
  title
  .split(" | ")
  .any(item => {
    item == thread ||
    (
      item.has_suffix("...") &&
      item.length() - 3 >= title_id_chars &&
      thread.has_prefix(item[:item.length() - 3])
    )
  })
}

///|
/// Whether `o`'s block shows its conversation now, as its engine says it,
/// with no model and nothing typed: the block is live, its foreground
/// program is the engine, and the title that same process set names the
/// conversation's thread (Codex's `thread-id` title item). A thread changed
/// in the block (`/new`, a resume of another), a process started in its
/// place that has not named its thread, or a title that names none is
/// hidden: a turn queued then would run out of sight.
async fn showing(o : Origin) -> Showing {
  if o.engine != "codex" {
    return Hidden("no supported path delivers to a Claude Code conversation")
  }
  match liveness(o) {
    Closed => return Ended
    Unknown(why) => return Hidden(why)
    Live => ()
  }
  let call = async fn(what : String) -> Json {
    let (code, out) = rex(Some(o.server), [
      "block",
      "call",
      "-s",
      o.rex_session,
      "-b",
      o.block,
      what,
      "{}",
    ])
    if code == 0 {
      @json.parse(out) catch {
        _ => Json::null()
      }
    } else {
      Json::null()
    }
  }
  guard call("program_status")
    is {
      "records": [
        { "effective_app": "codex", "owner": { "pid": pid, .. }, .. },
        ..,
      ],
      ..
    } else {
    return Hidden("its block does not show codex now")
  }
  let continue_by =
    $|Nothing was sent. To go on: show that conversation there again (`codex resume \{o.conversation}`), or run `\{@core.binary} runner bind \{o.id}` from the conversation that should take its turns, or `\{@core.binary} runner unbind \{o.id}` to run it headless. Codex names its thread in that title with `thread-id` in `[tui] terminal_title` of its config
  match call("title") {
    { "title": String(title), "owner": { "pid": by, "name": "codex", .. }, .. } if by ==
      pid &&
      names_thread(title.to_string(), o.conversation) => Shown
    _ =>
      Hidden(
        "its block's Codex does not name conversation \{o.conversation} in its title: another may be shown there. \{continue_by}",
      )
  }
}

///|
/// Confirmed closure of origin `serial`'s block: the binding ends, and its
/// mandate, if still active or paused, stops with a mandate stop's
/// semantics (its link withdrawn, its grant revoked, its session closed),
/// its outstanding turns superseded. Rechecked here, under the writer lock:
/// an origin already ended or rebound changes nothing, so a duplicate or
/// late closure is no second transition.
fn close_origin(tx : @db.Tx, serial : Int32) -> Json? raise {
  guard tx
    .query(
      "SELECT \{origin_columns} FROM origins WHERE serial=? AND ended IS NULL",
      [Int(serial)],
    )
    .get(0)
    .map(origin_of)
    is Some(o) else {
    return None
  }
  end_origin(tx, o, "its Rex terminal block was closed", "closed")
  let stopped = match latest(tx, o.id, now(tx)) {
    Some(b) if b.status is ("ready" | "waiting" | "blocked" | "paused") => {
      let key = "origin-closed-\{o.serial}"
      append(
        tx,
        Stop(id=o.id, key~, revision=b.revision, dry_run=false),
        o.id,
        key,
      )
      |> ignore
      true
    }
    _ => false
  }
  Some({
    "runner": "origin closed",
    "id": Json::string(o.id),
    "origin": ToJson::to_json(o.serial),
    "stopped": Json::boolean(stopped),
  })
}

///|
/// Check every bound origin's block once, without a model: a confirmed
/// closure stops its mandate; an unknown answer is only shown. Answers what
/// closed.
async fn watch_origins(store : @db.Store) -> Array[Json] {
  let live = store.read(tx => {
    tx
    .query(
      "SELECT \{origin_columns} FROM origins WHERE ended IS NULL ORDER BY serial",
      [],
    )
    .map(origin_of)
  })
  let closed = []
  for o in live {
    match liveness(o) {
      Closed =>
        if store.write(dry_run=false, tx => close_origin(tx, o.serial)).0
          is Some(c) {
          closed.push(c)
        }
      Live => seen(store, o, "live")
      Unknown(why) => seen(store, o, why)
    }
  }
  closed
}

///|
/// Keep what the last check of `o` said, written only when it changed.
fn seen(store : @db.Store, o : Origin, state : String) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE origins SET state=? WHERE serial=? AND ended IS NULL AND COALESCE(state,'')<>?",
      [Text(state), Int(o.serial), Text(state)],
    )
  })
  |> ignore
}

///|
/// Each bound origin and the last 20 ended, newest first.
fn origins_json(tx : @db.Tx) -> Json raise {
  Json::array(
    tx
    .query(
      "SELECT \{origin_columns},ended,why,state,bound FROM origins WHERE ended IS NULL OR serial IN (SELECT serial FROM origins ORDER BY serial DESC LIMIT 20) ORDER BY serial DESC",
      [],
    )
    .map(r => {
      let o = origin_of(r)
      let json = origin_json(
        o,
        if r.is_null(11) {
          "bound"
        } else {
          r.text(13)
        },
      )
      if json is Object(fields) {
        fields["bound_ms"] = Json::number(r.int64(14).to_double())
        fields["ended_ms"] = if r.is_null(11) {
          Json::null()
        } else {
          Json::number(r.int64(11).to_double())
        }
        fields["why"] = if r.is_null(12) {
          Json::null()
        } else {
          Json::string(r.text(12))
        }
        fields["checked"] = if r.is_null(11) && !r.is_null(13) {
          Json::string(r.text(13))
        } else {
          Json::null()
        }
        fields["delivers"] = Json::boolean(o.engine == "codex")
      }
      json
    }),
  )
}

///|
/// A random token, hex: what a delivered turn's answer must carry.
fn token() -> String {
  let digits = "0123456789abcdef"
  let out = StringBuilder()
  let bytes = @env.rand(16).unwrap_or(b"")
  for b in bytes {
    out.write_char(digits[b.to_int() >> 4].to_char().unwrap())
    out.write_char(digits[b.to_int() & 15].to_char().unwrap())
  }
  out.to_string()
}

///|
/// Queue `message` for `o`'s conversation, as its engine's own supported
/// path does: for Codex, `codex queue` to its exact thread, in its home.
/// Answers the exit code and what it printed; -1 when it did not answer.
async fn queue(o : Origin, message : String) -> (Int32, String, String) {
  let env : Map[String, String] = Map([])
  if o.home is Some(h) {
    env["CODEX_HOME"] = h
  }
  let ran = Some(
    @async.with_timeout(30000, () => {
      @process.run(
        "codex",
        ["queue", "--thread", o.conversation, "--message", message],
        extra_env=env,
        stdin=Empty,
        stdout=Collect,
        stderr=Collect,
        cwd=o.dir.unwrap_or("."),
        accepted_exit_code=_ => true,
      )
    }),
  ) catch {
    _ => None
  }
  match ran {
    Some(r) => (r.exit_code, r.stdout_text(), r.stderr_text())
    None => (-1, "", "")
  }
}

///|
/// `runner answer ID --turn N --token T --report JSON`: the report of a
/// turn delivered to the mandate's origin, from that very conversation.
/// Kept only for the outstanding turn of that number and token, of the
/// origin bound now, from a caller whose block and conversation are that
/// origin's; the runner applies it on its next pass, under its own checks.
/// A second answer to the same turn is refused: it is received once.
fn answer(
  store : @db.Store,
  id : String,
  turn : Int32,
  given : String,
  report : String,
) -> @core.Answer raise {
  let parsed = @json.parse(report) catch { _ => Json::null() }
  guard parsed is Object(_) else {
    return @core.Answer::usage("give --report as one flat JSON object")
  }
  let who = caller()
  store.write(dry_run=false, tx => {
    guard tx
      .query(
        "SELECT outcome,token,origin FROM attempts WHERE turn=? AND id=?",
        [Int(turn), Text(id)],
      )
      .get(0)
      is Some(r) &&
      !r.is_null(1) &&
      r.text(1) == given else {
      return @core.Answer::usage(
        "turn \{turn} of `\{id}` was never delivered with that token",
      )
    }
    if r.text(0) != "delivered" {
      return @core.Answer::refuse(
        Conflict,
        "turn \{turn} of `\{id}` is \{r.text(0)}, no longer awaiting a report: it is received once",
        "runner status shows the mandate's outstanding turn; answer that one",
      )
    }
    guard bound(tx, id) is Some(o) && o.serial == r.int(2) else {
      return @core.Answer::refuse(
        Conflict,
        "the origin turn \{turn} was delivered to is no longer bound",
        "runner status shows the mandate's origin now",
      )
    }
    guard who is Ok(c) && c.block == o.block && c.conversation == o.conversation else {
      return @core.Answer::refuse(
        Conflict,
        "this answer does not come from the conversation turn \{turn} was delivered to",
        "answer from that conversation, in its Rex block",
      )
    }
    tx.execute(
      "UPDATE attempts SET outcome='answered',answer=? WHERE turn=? AND outcome='delivered'",
      [Text(report), Int(turn)],
    )
    let result : Json = {
      "runner": "answered",
      "turn": ToJson::to_json(turn),
      "id": Json::string(id),
    }
    tx.change(kind="attempt", id~, from=None, to=Some(result))
    if result is Object(fields) {
      fields["next"] = Json::string(
        "the runner applies it on its next pass; runner status shows its outcome",
      )
    }
    handoff(result)
  }).0
}
