///|
/// A mandate's origin: the agent conversation, in a Rex terminal block, that
/// created it or was bound to it (docs/adr/0013). A wake is delivered there
/// and its report comes back from there; its block's closure stops the
/// mandate. Identity alone: it enrolls nothing.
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
  /// Whether it has been told the rules that hold now: 0 while it may still
  /// hold a limit an earlier build's turns named (docs/adr/0081).
  rules : Int32
}

///|
/// The columns of `origins` an `Origin` reads, in its order.
let origin_columns : String = "serial,id,server,host,rex_session,block,engine,conversation,home,dir,turns,rules"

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
    home: opt_text(r, 8),
    dir: opt_text(r, 9),
    turns: r.int(10),
    rules: r.int(11),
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
/// and an agent conversation, before any check.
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
/// Where the calling process runs: a Rex block and each agent conversation
/// its environment names, or why it runs in none. A block or a pid alone
/// names no conversation. More than one is named when one client runs
/// inside another's tool: `capture` keeps the one its block shows.
fn callers() -> Result[Array[Caller], String] {
  guard variable("REX_BLOCK") is Some(block) else {
    return Err("not run in a Rex terminal block (no REX_BLOCK)")
  }
  let found = []
  for e in engines {
    if variable(e.1) is Some(conversation) {
      found.push({ block, engine: e.0, conversation, home: engine_home(e.0), })
    }
  }
  if found.is_empty() {
    return Err(
      "no agent conversation in the environment (none of " +
      engines.map(e => e.1).join(", ") +
      ")",
    )
  }
  Ok(found)
}

///|
/// What `rex` answered: its exit code and stdout, or -1 when it did not
/// answer in time. Never starts a server (`--autostart=false`). Given
/// `asked`, one watch pass's answers by server and command, a command asked
/// already in that pass is answered from it, not asked again.
async fn rex(
  server : String?,
  args : Array[String],
  asked? : Map[String, (Int32, String)],
  meter? : Meter,
) -> (Int32, String) {
  let key = "\{server.unwrap_or("")} \{args.join(" ")}"
  if asked.bind(a => a.get(key)) is Some(answer) {
    return answer
  }
  let target = match server {
    Some(s) => ["-S", s]
    None => []
  }
  let began = @async.now()
  let ran = exec(
    "rex",
    [..target, "--autostart=false", ..args],
    timeout_ms=10000,
  )
  let answer = match ran {
    Some(r) => (r.exit_code, r.stdout_text())
    None => (-1, "")
  }
  note("rex", args, "", answer.0 == 0, answer.1, @async.now() - began, meter?)
  if asked is Some(a) {
    a[key] = answer
  }
  answer
}

///|
/// Whether `self` is the conversation bound as origin `o`, in its block.
fn Caller::is_origin(self : Caller, o : Origin) -> Bool {
  self.block == o.block &&
  self.engine == o.engine &&
  self.conversation == o.conversation
}

///|
/// The calling conversation, verified by its Rex server: the block `rex
/// whoami` names must be the caller's own.
async fn capture() -> Result[(Caller, Json), String] {
  let who = callers()
  guard who is Ok(found) else { return Err(who.unwrap_err()) }
  let block = found[0].block
  let (code, out) = rex(None, ["whoami", "--json"])
  let json = parse_json(out)
  guard code == 0 &&
    json
    is {
      "block_id": String(named),
      "session_id": String(session),
      "host_id": String(host),
      "endpoint": String(server),
      ..
    } &&
    named == block else {
    return Err(
      "rex whoami did not confirm block \{block} (exit \{code}): no origin is bound",
    )
  }
  if found.length() == 1 {
    return Ok((found[0], json))
  }
  // One client in another's tool: the one its block shows now, never a
  // guess between them.
  let shown = []
  for c in found {
    let o : Origin = {
      serial: 0,
      id: "",
      server: server.to_string(),
      host: host.to_string(),
      rex_session: session.to_string(),
      block,
      engine: c.engine,
      conversation: c.conversation,
      home: c.home,
      dir: None,
      turns: 0,
      rules: 0,
    }
    if displays(o) is None {
      shown.push(c)
    }
  }
  guard shown is [c] else {
    return Err(
      "the environment names conversations of " +
      found.map(c => c.engine).join(" and ") +
      ", and block \{block} does not show exactly one of them now: run it from the client itself, in front in its block",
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
  // A reviewer is never an origin: its answer goes to the origin once.
  if reviewer_block(tx, c.block) {
    fail("an independent reviewer's terminal")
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
    "INSERT INTO origins(id,server,host,rex_session,block,engine,conversation,home,dir,bound,why,state,rules) VALUES(?,?,?,?,?,?,?,?,?,?,?,'bound',1)",
    [
      Text(id),
      Text(server.to_string()),
      Text(host.to_string()),
      Text(session.to_string()),
      Text(c.block),
      Text(c.engine),
      Text(c.conversation),
      c.home.map_or(Null, h => Text(h)),
      @env.current_dir().map_or(Null, d => Text(d)),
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
fn supersede_attempts(
  tx : @db.Tx,
  target : @moondb.Value,
  at : Int64,
  by_origin~ : Bool = false,
) -> Unit raise {
  let col = if by_origin { "origin" } else { "id" }
  tx.execute(
    "UPDATE attempts SET outcome='superseded',ended=? WHERE \{col}=? AND ended IS NULL AND outcome IN ('delivered','answered','held')",
    [Int64(at), target],
  )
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
  supersede_attempts(tx, Int(o.serial), at, by_origin=true)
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
  supersede_attempts(tx, Text(id), @jobs.clock(tx))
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
        checked(
          store,
          id,
          store.write(dry_run=false, tx => {
            if reviewer_block(tx, c.block) {
              let refused : Json = {
                "bound": false,
                "why": "an independent reviewer's terminal is never an origin",
              }
              return refused
            }
            bind_origin(tx, id, c, who, "the conversation that created it")
          }).0 catch {
            _ => { "bound": false, "why": "the store refused the binding" }
          },
        )
    },
  )
}

///|
/// `runner bind ID`: the calling conversation, verified, becomes the
/// mandate's origin, replacing any other. `runner unbind ID`: none, and the
/// mandate is parked: recorded and readable, it runs nothing and queues
/// nothing until bound again (docs/adr/0015).
async fn rebind(store : @db.Store, id : String, bind : Bool) -> @core.Answer {
  let captured = if bind { Some(capture()) } else { None }
  if captured is Some(Err(why)) {
    return @core.Answer::usage(
      "run bind from the agent conversation in Rex that should be the origin: \{why}",
    )
  }
  // A binding made, then checked; else the answer as it is.
  let made : Result[Json, @core.Answer] = store.write(dry_run=false, tx => {
      guard latest(tx, id, now(tx)) is Some(b) else {
        return Err(@core.Answer::usage("no such mandate `\{id}`"))
      }
      match captured {
        Some(Ok((c, who))) => {
          guard b.status is ("ready" | "waiting" | "blocked" | "paused") else {
            return Err(
              @core.Answer::usage(
                "mandate `\{id}` is \{b.status}: only an active or paused mandate takes an origin",
              ),
            )
          }
          if reviewer_block(tx, c.block) {
            return Err(
              @core.Answer::usage(
                "an independent reviewer's terminal is never an origin: run bind from the conversation that works on `\{id}`",
              ),
            )
          }
          Ok(bind_origin(tx, id, c, who, "bound by the owner"))
        }
        _ => {
          guard bound(tx, id) is Some(o) else {
            return Err(
              @core.Answer::usage("mandate `\{id}` has no bound origin"),
            )
          }
          end_origin(tx, o, "unbound by the owner", "unbound")
          Err(
            handoff({
              "runner": "unbound",
              "origin": origin_json(o, "unbound"),
              "parked": Json::string(parked(id)),
            }),
          )
        }
      }
    }).0
  match made {
    Ok(origin) =>
      handoff({ "runner": "bound", "origin": checked(store, id, origin) })
    Err(answer) => answer
  }
}

///|
/// How a parked mandate, one with no origin, goes on: nothing runs or is
/// queued for it until a conversation binds it (docs/adr/0015).
fn parked(id : String) -> String {
  "it runs nothing and queues nothing until bound: run `\{@core.binary} runner bind \{id}` from the agent conversation in Rex that should take its turns"
}

///|
/// Whether `block` is a reviewer's terminal now (docs/adr/0015).
fn reviewer_block(tx : @db.Tx, block : String) -> Bool raise {
  !tx
  .query(
    "SELECT 1 FROM attempts WHERE review_block=? AND outcome='reviewing'",
    [Text(block)],
  )
  .is_empty()
}

///|
/// What a Rex server says of an origin's block now: whether it is there
/// (`liveness`), or whether it shows the origin's conversation (`showing`).
priv enum Liveness {
  /// Confirmed: the block is there, or shows the conversation.
  Live
  /// The verified server holds no block by that id: it was closed.
  Closed
  /// Not confirmed: the server is down, another or did not answer, or the
  /// block shows something else; why, and how the owner goes on.
  Unknown(String)
}

///|
/// Ask `o`'s server about its block: whoami must name the same host, then
/// the block is looked up by its full id, unscoped, so a block moved to
/// another session is still found. Only "not found" (exit 3) on the
/// verified server is closure; a timeout, a failure or another server is
/// never.
async fn liveness(
  o : Origin,
  asked? : Map[String, (Int32, String)],
  shared_server~ : Bool = false,
  meter? : Meter,
) -> Liveness {
  // A whoami shared across multiple live origins on the same server is
  // never billed to the first mandate alone (docs/adr/0026).
  let who_meter = if shared_server {
    meter.map(m => m.for_mandate(None))
  } else {
    meter
  }
  let (code, out) = rex(
    Some(o.server),
    ["whoami", "--json"],
    asked?,
    meter?=who_meter,
  )
  let who = parse_json(out)
  guard code == 0 && who is { "host_id": String(host), .. } else {
    return Unknown("its Rex server did not answer (exit \{code})")
  }
  guard host == o.host else {
    return Unknown("another Rex server answers at \{o.server}")
  }
  match
    rex(Some(o.server), ["block", "inspect", o.block, "--json"], asked?, meter?).0 {
    0 => Live
    3 => Closed
    code => Unknown("rex block inspect exited \{code}")
  }
}

///|
/// Whether `o`'s block shows its conversation now, with no model and
/// nothing typed: the block is live on its verified server, and its
/// engine's own signal names that conversation in front (`displays`).
async fn showing(
  o : Origin,
  asked? : Map[String, (Int32, String)],
  meter? : Meter,
) -> Liveness {
  let alive = liveness(o, asked?, meter?)
  guard alive is Live else { return alive }
  match displays(o, wake=true, asked?, meter?) {
    None => Live
    Some(why) => Unknown(why)
  }
}

///|
/// Whether `status`, a block's program status, says its program is busy
/// with a turn now; not known is not busy.
fn working(status : Json) -> Bool {
  status is { "records": [{ "state": "working", .. }, ..], .. }
}

///|
/// Whether `o`'s block shows its conversation now, as `showing` says, and
/// if so whether it is busy, for a question that must not interrupt it. A
/// Codex block is asked by one `rex do` of its own, never the watch's
/// (docs/adr/0072), and judged by the same rules when the answer is plain:
/// the bound host's, with the block's program status and title. Any other
/// answer is no verdict, and the block is asked as before; only that
/// confirms a closure. Not asked by `rex do` while its server has a record
/// of refusing it (docs/adr/0037); a failure here teaches nothing, the
/// next watch's own does.
async fn sight(
  store : @db.Store,
  o : Origin,
  meter? : Meter,
) -> (Liveness, Bool) {
  if o.engine == "codex" &&
    !refuses_do(store, o) &&
    one_call(o, sight_lua, meter?)
    is {
      "host_id": String(host),
      "program_status": { "records": Array(_), .. } as status,
      "title": Object(_) as title,
      ..
    } &&
    host == o.host {
    let why = match codex_in_front(o, status) {
      Ok(pid) => titled(o, title, by=pid)
      Err(why) => Some(why)
    }
    return match why {
      None => (Live, working(status))
      Some(why) => (Unknown(why), false)
    }
  }
  // Both judgements read one program status.
  let asked = Map([])
  let alive = showing(o, asked~, meter?)
  (
    alive,
    alive is Live && working(block_call(o, "program_status", asked~, meter?)),
  )
}

///|
/// What the method `what` of `o`'s block answers, or null.
async fn block_call(
  o : Origin,
  what : String,
  asked? : Map[String, (Int32, String)],
  meter? : Meter,
) -> Json {
  let (code, out) = rex(
    Some(o.server),
    ["block", "call", "-s", o.rex_session, "-b", o.block, what, "{}"],
    asked?,
    meter?,
  )
  if code == 0 {
    parse_json(out)
  } else {
    Json::null()
  }
}

///|
/// The binding `origin` of mandate `id` just made, with whether its block
/// shows its conversation now (`shown`) and, if not, a `warning` saying how
/// to go on: what each wake would find, kept for status.
async fn checked(store : @db.Store, id : String, origin : Json) -> Json {
  guard origin is Object(fields) &&
    fields.get("state") is Some("bound") &&
    (store.read(tx => bound(tx, id)) catch { _ => None }) is Some(o) else {
    return origin
  }
  // Its block is live: whoami named it just now.
  let why = displays(o)
  seen(store, o, why.unwrap_or("shown"), column="shown") catch {
    _ => ()
  }
  let (shown, warning) = readiness(o, Some(why.unwrap_or("shown")))
  fields["shown"] = shown
  fields["warning"] = warning
  origin
}

///|
/// Origin `o`'s readiness as status shows it, from what was last seen of
/// it (`seen`, the column `shown`): whether its block shows its
/// conversation (null while never checked), and a warning unless it does.
fn readiness(o : Origin, seen : String?) -> (Json, Json) {
  if !delivers(o.engine) {
    return (
      Json::boolean(false),
      Json::string(
        "no supported path delivers to a \{o.engine} conversation: its wakes wait, nothing typed and nothing started, until `\{@core.binary} runner bind \{o.id}` binds it from a Codex, Claude Code or agy conversation in Rex",
      ),
    )
  }
  match seen {
    Some("shown") => (Json::boolean(true), Json::null())
    Some(why) => (Json::boolean(false), Json::string(why))
    None =>
      (
        Json::null(),
        Json::string(
          "not checked since it was bound whether its block shows conversation \{o.conversation}: a runner checks as it starts, before any wake, and while it watches; until it does, nothing is delivered. \{go_on(o)}",
        ),
      )
  }
}

///|
/// Origin `serial`, while it is bound.
fn live_origin(tx : @db.Tx, serial : Int32) -> Origin? raise {
  tx
  .query(
    "SELECT \{origin_columns} FROM origins WHERE serial=? AND ended IS NULL",
    [Int(serial)],
  )
  .get(0)
  .map(origin_of)
}

///|
/// Confirmed closure of origin `serial`'s block: the binding ends, and its
/// mandate, if still active or paused, stops with a mandate stop's
/// semantics (its link withdrawn, its unsent writes withdrawn, its session closed),
/// its outstanding turns superseded. Rechecked here, under the writer lock:
/// an origin already ended or rebound changes nothing, so a duplicate or
/// late closure is no second transition.
fn close_origin(tx : @db.Tx, serial : Int32) -> Json? raise {
  guard live_origin(tx, serial) is Some(o) else { return None }
  end_origin(tx, o, "its Rex terminal block was closed", "closed")
  let stopped = match latest(tx, o.id, now(tx)) {
    Some(b) if b.status is ("ready" | "waiting" | "blocked" | "paused") => {
      let key = internal_key(tx, o.id, "origin-closed-\{o.serial}")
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
/// How each `rex do` of an origin's block begins, constant: its server's
/// host id, and nothing more unless that is the bound one. What it is given
/// comes apart, in `rex.args`, never in the code.
let bound_host_lua : String = "local s, e = rex.call(\"server.status\"); if not s then return {error = e} end; if s.host_id ~= rex.args.host then return {host_id = s.host_id} end; "

///|
/// How each then reads the block's title, `t`, by its exact session and id.
let title_lua : String = "local t, f = rex.call(\"block.method\", {session_id = rex.args.session, block_id = rex.args.block, method = \"title\", args = {}}); if not t then return {host_id = s.host_id, error = f} end; "

///|
/// What `glance` runs in Rex, constant: the bound host's id and the block's
/// title.
let glance_lua : String = bound_host_lua +
  title_lua +
  "return {host_id = s.host_id, title = t}"

///|
/// What `sight` runs in Rex, constant: as `glance_lua`, the block's program
/// status first, then its title, as `showing` reads them.
let sight_lua : String = bound_host_lua +
  "local p, d = rex.call(\"block.method\", {session_id = rex.args.session, block_id = rex.args.block, method = \"program_status\", args = {}}); if not p then return {host_id = s.host_id, error = d} end; " +
  title_lua +
  "return {host_id = s.host_id, program_status = p, title = t}"

///|
/// What the one-call watch of an origin's block (`glance`) came to.
priv enum Glance {
  /// Not asked: not a Codex origin, or its server's probe is backed off.
  Unasked
  /// The bound host answered with the block's title, judged by `titled`.
  Seen(String?)
  /// `rex do` answered, but not plainly (another host, a block not there
  /// or moved): it works there, and the block is asked as before.
  Answered
  /// `rex do` was refused, timed out or answered what is no JSON.
  Failed
}

///|
/// What the constant Lua script `lua`, given only `o`'s host, session and
/// block, answers from its server in one `rex do`: an answer names the host
/// it came from. Null when it was refused, timed out or is no JSON.
async fn one_call(
  o : Origin,
  lua : String,
  asked? : Map[String, (Int32, String)],
  meter? : Meter,
) -> Json {
  let given : Json = {
    "host": Json::string(o.host),
    "session": Json::string(o.rex_session),
    "block": Json::string(o.block),
  }
  let (code, out) = rex(
    Some(o.server),
    [
      "do",
      "-s",
      o.rex_session,
      "--json",
      "-e",
      lua,
      "--args",
      given.stringify(),
    ],
    asked?,
    meter?,
  )
  if code == 0 {
    parse_json(out)
  } else {
    Json::null()
  }
}

///|
/// A Codex origin's block checked by one `rex do`, as a watch reads it
/// (`liveness`, then `displays`), when the answer is plain: its verified
/// server holds the block in its session, so it is live, and what its
/// title says (`titled`). Anything else (another engine, another or no
/// server, a block not there or moved, a call refused, an answer it does
/// not know) is no verdict: the caller asks as before, and only that
/// confirms a closure. Shared in a pass like any call. Not asked while
/// its server is `skipped` (`fast_check_learned`).
async fn glance(
  o : Origin,
  asked : Map[String, (Int32, String)],
  meter : Meter,
  skipped~ : Bool,
) -> Glance {
  guard o.engine == "codex" && !skipped else { return Unasked }
  let answer = one_call(o, glance_lua, asked~, meter~)
  guard answer is { "host_id": String(host), .. } else { return Failed }
  guard host == o.host && answer is { "title": Object(_) as title, .. } else {
    return Answered
  }
  Seen(titled(o, title))
}

///|
/// What a pass does with a server's fast-check record (docs/adr/0037,
/// docs/adr/0043).
priv enum FastCheck {
  /// Its skip spent: probed, and a failure is learned.
  Due
  /// Backed off: not probed.
  Skipped
  /// Backed off, but the local `rex` was replaced since the failure:
  /// probed once, and only an answer is learned.
  Hinted
}

///|
/// `look`, asked at most once however often its answer is: the local `rex`
/// of one pass (`rex_on_path`), looked up only when a fast-check record
/// asks.
fn once_a_pass(look : async () -> String?) -> async () -> String? {
  let mut found = None
  async fn() {
    if found is Some(known) {
      return known
    }
    let now = look()
    found = Some(now)
    now
  }
}

///|
/// What names the `rex` this process's PATH runs: its resolved path, size,
/// and modification and change times, to the nanosecond. None when it is
/// not found or any of them cannot be read.
async fn rex_on_path() -> String? {
  guard which("rex") is Some(path) else { return None }
  try {
    let real = @fs.realpath(path)
    let modified = @fs.mtime(real)
    let changed = @fs.ctime(real)
    let size = @fs.file_size(real)
    Some(
      "\{real} \{size} \{modified.sec()}.\{modified.subsec_nanos()} \{changed.sec()}.\{changed.subsec_nanos()}",
    )
  } catch {
    _ => None
  }
}

///|
/// What this pass does with each server's fast-check record. One pass of
/// each skip is spent here; a skipped record whose local `rex` was replaced
/// (both known, and not the same) is `Hinted`, and the replacement is kept
/// with it now, so it hints once whatever its probe meets. Unknown on
/// either side, as a record from before keeps none, is no replacement.
/// Written only when some server is skipped.
async fn fast_checks_now(
  store : @db.Store,
  here : async () -> String?,
) -> Map[(String, String), FastCheck] {
  let known = store.read(tx => {
    tx
    .query("SELECT server, host, skip, rex FROM fast_checks", [])
    .map(r => ((r.text(0), r.text(1)), r.int64(2) > 0L, opt_text(r, 3)))
  })
  let checks = Map([])
  let hints = []
  for record in known {
    let (key, skipped, kept) = record
    checks[key] = if !skipped {
      Due
    } else if kept is Some(was) && here() is Some(now) && was != now {
      hints.push((key, now))
      Hinted
    } else {
      Skipped
    }
  }
  if known.iter().any(k => k.1) {
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE fast_checks SET skip=skip-1 WHERE skip>0", [])
      for hint in hints {
        let ((server, host), rex) = hint
        tx.execute("UPDATE fast_checks SET rex=? WHERE server=? AND host=?", [
          Text(rex),
          Text(server),
          Text(host),
        ])
      }
    })
    |> ignore
  }
  checks
}

///|
/// Whether the last watch that asked `o`'s server by `rex do` was refused:
/// an answer ends the record (docs/adr/0037).
fn refuses_do(store : @db.Store, o : Origin) -> Bool raise {
  store.read(tx => {
    !tx
    .query("SELECT 1 FROM fast_checks WHERE server=? AND host=?", [
      Text(o.server),
      Text(o.host),
    ])
    .is_empty()
  })
}

///|
/// Keep what a probe of `o`'s server taught: answered, its record goes;
/// failed while whoami named the bound host, another failure in a row,
/// skipped for 2^(n-1) passes after the n-th, at most 16 (docs/adr/0037),
/// with the local `rex` that was refused, if known (docs/adr/0043).
fn fast_check_learned(
  store : @db.Store,
  o : Origin,
  answered : Bool,
  rex~ : String? = None,
) -> Unit raise {
  store.write(dry_run=false, tx => {
    if answered {
      tx.execute("DELETE FROM fast_checks WHERE server=? AND host=?", [
        Text(o.server),
        Text(o.host),
      ])
    } else {
      tx.execute(
        "INSERT INTO fast_checks(server, host, failures, skip, rex) VALUES(?,?,1,1,?) ON CONFLICT(server, host) DO UPDATE SET failures=failures+1, skip=MIN(16, 1<<MIN(failures, 4)), rex=excluded.rex",
        [
          Text(o.server),
          Text(o.host),
          match rex {
            Some(r) => Text(r)
            None => Null
          },
        ],
      )
    }
  })
  |> ignore
}

///|
/// Check every bound origin's block once, without a model: a confirmed
/// closure stops its mandate; an unknown answer is only shown. Answers what
/// closed. An origin whose mandate has ended (completed, stopped, expired)
/// is not asked: no closure could change it, and its binding stays.
/// Origins sharing a server, block or title ask Rex each once in this pass;
/// each judges the answer by its own host and conversation, and the next
/// pass asks again. A server whose `rex do` failed while it answered
/// whoami as the bound host is not probed for a bounded number of passes
/// (`fast_check_learned`), unless the local `rex` was replaced since: then
/// once (`fast_checks_now`). Only that capability, and the `rex` refused,
/// are kept between passes.
/// One whose block shows only its shell, look after look for
/// `EXIT_AFTER_MS`, has exited: its mandate is parked (`leave_origin`).
/// `left` keeps the origins the last look of one runner found so; without
/// it, a single pass, no exit could be confirmed and none is asked about.
async fn watch_origins(
  store : @db.Store,
  meter : Meter,
  left? : Map[Int32, Away],
) -> Array[Json] {
  let live = store.read(tx => {
    tx
    .query(
      "SELECT \{origin_columns} FROM origins WHERE ended IS NULL ORDER BY serial",
      [],
    )
    .map(origin_of)
    .filter(o => {
      let at = now(tx)
      !(latest(tx, o.id, at) is Some(b) && b.ended())
    })
  })
  let ended = []
  let asked = Map([])
  // Kept on only by a look that finds the shell again.
  let before = left.map_or(Map([]), l => l.copy())
  if left is Some(l) {
    l.clear()
  }
  // What the block showed of its conversation, kept for status before a
  // wake comes; and, when nothing, whether its agent is gone.
  let watched = async fn(o : Origin, why : String?, m : Meter) {
    seen(store, o, "live")
    seen(store, o, why.unwrap_or("shown"), column="shown")
    if why is Some(_) && left is Some(left) && at_shell(o, asked~, meter=m) {
      let now = Away::again(before.get(o.serial), store.read(@jobs.clock))
      left[o.serial] = now
      if now.last - now.since >= EXIT_AFTER_MS &&
        store.write(dry_run=false, tx => leave_origin(tx, o.serial)).0
        is Some(e) {
        ended.push(e)
      }
    }
  }
  let here = once_a_pass(rex_on_path)
  let fast = if live.is_empty() {
    Map([])
  } else {
    fast_checks_now(store, here)
  }
  for o in live {
    let shared_server = live.iter().filter(x => x.server == o.server).count() >
      1
    let m = meter.for_mandate(Some(o.id))
    let key = (o.server, o.host)
    // A healthy Codex block, in one call; anything else as before.
    let glanced = glance(o, asked, m, skipped=fast.get(key) is Some(Skipped))
    match glanced {
      Seen(_) | Answered if fast.contains(key) => {
        fast_check_learned(store, o, true)
        fast.remove(key)
      }
      _ => ()
    }
    if glanced is Seen(why) {
      watched(o, why, m)
      continue
    }
    let alive = liveness(o, asked~, shared_server~, meter=m)
    // Refused by the server whose whoami just named the bound host: the
    // next passes skip it, and so does every other origin there now. A
    // hint's probe teaches no failure: its schedule stays as it was.
    if glanced is Failed && alive is (Live | Closed) {
      if !(fast.get(key) is Some(Hinted)) {
        fast_check_learned(store, o, false, rex=here())
      }
      fast[key] = Skipped
    }
    match alive {
      Closed =>
        if store.write(dry_run=false, tx => close_origin(tx, o.serial)).0
          is Some(c) {
          ended.push(c)
        }
      Live => watched(o, displays(o, asked~, meter=m), m)
      Unknown(why) => seen(store, o, why)
    }
  }
  ended
}

///|
/// How long a block shows only its shell before its agent is taken to have
/// exited, in milliseconds: a client restarted meanwhile (its own update, a
/// sign-in) goes on as if it had never left (docs/adr/0084).
const EXIT_AFTER_MS : Int64 = 60000L

///|
/// The longest between two looks that still count as one stretch: a gap, as
/// over a host's sleep, was not watched.
const LOOK_GAP_MS : Int64 = 30000L

///|
/// A stretch of looks that each found only the shell in an origin's block.
priv struct Away {
  since : Int64
  last : Int64
}

///|
/// The stretch `before`, if any, with a look at `at` that found only the
/// shell again; else one that begins with it.
fn Away::again(before : Away?, at : Int64) -> Away {
  match before {
    Some(a) if at - a.last <= LOOK_GAP_MS => { ..a, last: at, }
    _ => { since: at, last: at, }
  }
}

///|
/// Origin `serial`'s agent exited to the shell of its block: the binding
/// ends and its mandate is parked, as `runner unbind` leaves it, never
/// stopped: `runner bind` goes on. Not while a report of it, or a review,
/// is still to be settled: the next look tries again. Rechecked here, under
/// the writer lock, as a closure is.
fn leave_origin(tx : @db.Tx, serial : Int32) -> Json? raise {
  guard live_origin(tx, serial) is Some(o) &&
    tx
    .query(
      "SELECT 1 FROM attempts WHERE id=? AND ended IS NULL AND outcome IN (\{settling})",
      [Text(o.id)],
    )
    .is_empty() else {
    return None
  }
  end_origin(
    tx,
    o,
    "its agent exited, leaving the shell in its block; show it again (\{resumed(o)}), then bind it",
    "exited",
  )
  Some({
    "runner": "origin exited",
    "id": Json::string(o.id),
    "origin": ToJson::to_json(o.serial),
  })
}

///|
/// Keep what the last check of `o` said, written only when it changed: in
/// `state`, of its block; in `shown`, whether it shows its conversation
/// (`shown`), else why not.
fn seen(
  store : @db.Store,
  o : Origin,
  state : String,
  column~ : String = "state",
) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute(
      "UPDATE origins SET \{column}=? WHERE serial=? AND ended IS NULL AND COALESCE(\{column},'')<>?",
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
      "SELECT \{origin_columns},ended,why,state,bound,shown,checkout FROM origins WHERE ended IS NULL OR serial IN (SELECT serial FROM origins ORDER BY serial DESC LIMIT 20) ORDER BY serial DESC",
      [],
    )
    .map(r => {
      let o = origin_of(r)
      let live = r.is_null(12)
      let json = origin_json(o, if live { "bound" } else { r.text(14) })
      if json is Object(fields) {
        fields["bound_ms"] = Json::number(r.int64(15).to_double())
        fields["ended_ms"] = number_at(r, 12)
        fields["why"] = text_at(r, 13)
        fields["checked"] = if live { text_at(r, 14) } else { Json::null() }
        fields["checkout"] = text_at(r, 17)
        // What its engine can do, apart from what was verified of it.
        fields["delivers"] = Json::boolean(delivers(o.engine))
        let (shown, warning) = readiness(
          o,
          if live {
            opt_text(r, 16)
          } else {
            None
          },
        )
        fields["shown"] = shown
        fields["warning"] = if !live {
          Json::null()
        } else if latest(tx, o.id, now(tx)) is Some(b) && b.ended() {
          Json::string(
            "mandate `\{o.id}` is \{b.status}: its block is no longer checked, and `checked` and `shown` are what the last check found",
          )
        } else {
          warning
        }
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
/// What one delivery into an origin's block came to (docs/adr/0090).
priv enum Delivery {
  /// Rex wrote the whole paste and Enter. Only the agent can answer it.
  Typed
  /// Refused before anything was typed, and why.
  Refused(String)
  /// No answer in time, or one it does not know: it may have been typed.
  Unknown
}

///|
/// One write to the verified server, session and block, never the focused
/// pane. Keep newlines inside a bracketed paste. Control characters from
/// untrusted evidence cannot close the paste or type extra keys.
async fn type_in(o : Origin, message : String) -> Delivery {
  let text = String::from_iter(
    message.iter().filter(c => c == '\n' || !control_char(c)),
  )
  let data = "\u001b[200~\{text}\u001b[201~\r"
  let payload : Json = { "data": Json::string(data) }
  let (code, out) = rex(Some(o.server), [
    "block",
    "call",
    "-s",
    o.rex_session,
    "-b",
    o.block,
    "write",
    payload.stringify(),
  ])
  match (code, parse_json(out)) {
    (0, { "bytes_written": Number(n, ..), .. }) if n ==
      @utf8.encode(data).length().to_double() => Typed
    (3, _) => Refused("Rex could not find the target block in its session")
    _ => Unknown
  }
}

///|
/// `runner answer ID --turn N --token T --report JSON`: the report of a
/// turn delivered to the mandate's origin, from that very conversation.
/// Kept only for the outstanding turn of that number and token, of the
/// origin bound now, from a caller whose block and conversation are that
/// origin's; the runner applies it on its next pass, under its own checks.
/// While a runner job another build than `build` drives runs, it is held
/// instead, for no such build to apply as it would (a lead it does not
/// know dropped): a runner of `build` applies it, once, after the owner's
/// restart (docs/adr/0019). A second answer to the same turn is refused:
/// it is received once.
fn answer(
  store : @db.Store,
  id : String,
  turn : Int32,
  given : String?,
  report : String,
  build : String,
  verified? : Caller,
) -> @core.Answer raise {
  let parsed = parse_json(report)
  guard parsed is Object(raw) else {
    return @core.Answer::usage("give --report as one flat JSON object")
  }
  let who = match verified {
    Some(c) => Ok([c])
    None => callers()
  }
  store.write(dry_run=false, tx => {
    guard tx
      .query(
        "SELECT outcome,token,origin,revision,phase,COALESCE(wake,'') FROM attempts WHERE turn=? AND id=?",
        [Int(turn), Text(id)],
      )
      .get(0)
      is Some(r) &&
      !r.is_null(1) &&
      given.map_or(true, g => r.text(1) == g) else {
      return @core.Answer::usage(
        "turn \{turn} of `\{id}` was never delivered" +
        (if given is Some(_) { " with that token" } else { "" }),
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
    guard who is Ok(found) && found.iter().any(c => c.is_origin(o)) else {
      return @core.Answer::refuse(
        Conflict,
        "this answer does not come from the conversation turn \{turn} was delivered to",
        "answer from that conversation, in its Rex block",
      )
    }
    let behind = behind(tx, build)
    let outcome = if behind.is_empty() { "answered" } else { "held" }
    tx.execute(
      "UPDATE attempts SET outcome=?,answer=? WHERE turn=? AND outcome='delivered'",
      [Text(outcome), Text(report), Int(turn)],
    )
    let result : Json = {
      "runner": Json::string(outcome),
      "turn": ToJson::to_json(turn),
      "id": Json::string(id),
    }
    tx.change(kind="attempt", id~, from=None, to=Some(result))
    if result is Object(fields) {
      // What became of each question it gave, now (docs/adr/0085).
      let waiting = field(parsed, "status") is ("waiting" | "blocked")
      if plan_for(tx, id, with_problems=waiting) is Some(p) {
        let given = intake(tx, p.brief, turn, parsed, explores=p.explore)
        if !given.is_empty() {
          fields["questions"] = Json::array(given)
        }
        if waiting && p.takes_answer(r.int(3)) {
          fields["wake"] = preview_wait(
            tx,
            { ..p, phase: r.text(4), due_reason: r.text(5), },
            turn,
            reported(raw),
            held=outcome == "held",
          )
        }
      }
      fields["next"] = Json::string(
        if behind.is_empty() {
          "the runner applies it on its next pass; runner status shows its outcome"
        } else {
          "kept, not applied: \{behind.join("; ")}, which would apply it as that build does. A runner that restarts itself takes up this job on its own as installed, within seconds, and applies it once; if runner status still names that build after, ask the owner for \{restart}"
        },
      )
    }
    handoff(result)
  }).0
}
