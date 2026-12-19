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
  /// Whether it has been told the rules that replace the read-only step
  /// earlier turns asked for (docs/adr/0015).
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
/// The agent clients an origin can be, each by the variable its own tool
/// processes carry their conversation's id in: Codex's thread, Claude Code's
/// session, Antigravity CLI's (agy) conversation. What reaches each is the
/// same Rex delivery (docs/adr/0018); which conversation its block shows is
/// read the client's own way (`displays`).
let engines : Array[(String, String)] = [
  ("codex", "CODEX_THREAD_ID"),
  ("claude-code", "CLAUDE_CODE_SESSION_ID"),
  ("agy", "ANTIGRAVITY_CONVERSATION_ID"),
]

///|
/// Whether a turn can be delivered to a conversation of `engine`.
fn delivers(engine : String) -> Bool {
  engines.iter().any(e => e.0 == engine)
}

///|
/// Where `engine` keeps its own state, as this process's environment says:
/// Codex's home, Claude Code's configuration directory (its `sessions/`),
/// agy's data directory (its `presence/` and `conversations/`).
fn engine_home(engine : String) -> String? {
  let home = variable("HOME")
  match engine {
    "codex" =>
      match variable("CODEX_HOME") {
        Some(h) => Some(h)
        None => home.map(h => h + "/.codex")
      }
    "claude-code" =>
      match variable("CLAUDE_CONFIG_DIR") {
        Some(h) => Some(h)
        None => home.map(h => h + "/.claude")
      }
    "agy" => home.map(h => h + "/.gemini/antigravity-cli")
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
  let answer = match ran {
    Some(r) => (r.exit_code, r.stdout_text())
    None => (-1, "")
  }
  note("rex", args, "", answer.0 == 0, answer.1, @async.now() - began)
  if asked is Some(a) {
    a[key] = answer
  }
  answer
}

///|
/// The calling conversation, verified by its Rex server: the block `rex
/// whoami` names must be the caller's own.
async fn capture() -> Result[(Caller, Json), String] {
  let who = callers()
  guard who is Ok(found) else { return Err(who.unwrap_err()) }
  let block = found[0].block
  let (code, out) = rex(None, ["whoami", "--json"])
  let json = @json.parse(out) catch { _ => Json::null() }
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
    "UPDATE attempts SET outcome='superseded',ended=? WHERE origin=? AND ended IS NULL AND outcome IN ('delivered','answered','held')",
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
    "UPDATE attempts SET outcome='superseded',ended=? WHERE id=? AND ended IS NULL AND outcome IN ('delivered','answered','held')",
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
) -> Liveness {
  let (code, out) = rex(Some(o.server), ["whoami", "--json"], asked?)
  let who = @json.parse(out) catch { _ => Json::null() }
  guard code == 0 && who is { "host_id": String(host), .. } else {
    return Unknown("its Rex server did not answer (exit \{code})")
  }
  guard host == o.host else {
    return Unknown("another Rex server answers at \{o.server}")
  }
  match rex(Some(o.server), ["block", "inspect", o.block, "--json"], asked?).0 {
    0 => Live
    3 => Closed
    code => Unknown("rex block inspect exited \{code}")
  }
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
/// Whether `o`'s block shows its conversation now, with no model and
/// nothing typed: the block is live on its verified server, and its
/// engine's own signal names that conversation in front (`displays`).
async fn showing(o : Origin, asked? : Map[String, (Int32, String)]) -> Liveness {
  let alive = liveness(o, asked?)
  guard alive is Live else { return alive }
  match displays(o, wake=true, asked?) {
    None => Live
    Some(why) => Unknown(why)
  }
}

///|
/// Why `o`'s live block does not show its conversation now, as its engine
/// says it, or None when it does. A thread or session changed in the block
/// (`/new`, `/clear`, a resume of another), a shell or another program in
/// front, or a client that names no conversation is not confirmed: a turn
/// typed then would land out of sight, so nothing is.
/// - Codex: the title codex set names the thread (`untitled`); for a
///   `wake`, set by the foreground program Rex reports, codex. Create, bind
///   and a watch read the title alone, asking the block's program nothing.
/// - Claude Code: a process of the block's foreground process group keeps
///   `sessions/<pid>.json` in its configuration directory naming the
///   session.
/// - agy: a process of that group holds its data directory's
///   `presence/<id>.lock` (held idle or busy) or `conversations/<id>.db`
///   (held during a turn) open, and no other conversation's of either.
async fn displays(
  o : Origin,
  wake~ : Bool = false,
  asked? : Map[String, (Int32, String)],
) -> String? {
  match o.engine {
    "codex" if !wake => untitled(o, asked?)
    "codex" => {
      guard block_call(o, "program_status", asked?)
        is {
          "records": [
            { "effective_app": "codex", "owner": { "pid": pid, .. }, .. },
            ..,
          ],
          ..
        } else {
        return Some("its block does not show codex now. \{go_on(o)}")
      }
      untitled(o, by=pid)
    }
    "claude-code" | "agy" => in_front(o)
    engine => Some("no supported path delivers to a \{engine} conversation")
  }
}

///|
/// Whether the program in `o`'s block is busy with a turn now, as Rex's
/// program status says; not known is not busy.
async fn busy(o : Origin, asked? : Map[String, (Int32, String)]) -> Bool {
  block_call(o, "program_status", asked?)
  is { "records": [{ "state": "working", .. }, ..], .. }
}

///|
/// The Claude Code or agy check of `displays`: the processes of the block's
/// foreground process group, as Rex names its leader and `lsof` its
/// members and their open files, read on this machine, so only for a
/// server on it (a Unix socket).
async fn in_front(o : Origin) -> String? {
  let client = if o.engine == "agy" { "agy" } else { "Claude Code" }
  guard o.server.has_prefix("unix://") else {
    return Some(
      "its Rex server \{o.server} is not on this machine, where \{client}'s own record of its conversation is read. \{go_on(o)}",
    )
  }
  guard block_call(o, "process")
    is { "foreground": { "pid": Number(n, ..), .. }, .. } else {
    return Some("its block names no foreground process. \{go_on(o)}")
  }
  let (pids, files) = group(n.to_int())
  guard o.home is Some(home) else {
    return Some(
      "where \{client} keeps its state was not known at bind. \{go_on(o)}",
    )
  }
  let others : Array[String] = []
  if o.engine == "claude-code" {
    for pid in pids {
      let record = @fs.read_text("\{home}/sessions/\{pid}.json") catch {
        _ => continue
      }
      let parsed = @json.parse(record) catch { _ => Json::null() }
      match parsed {
        { "sessionId": String(id), .. } if id == o.conversation => return None
        { "sessionId": String(id), .. } => others.push(id.to_string())
        _ => ()
      }
    }
  } else {
    let mut ours = false
    // Its presence lock, held while it runs, idle or not; its db, while
    // it works a turn (measured on a live agy).
    let signals = [
      ("\{home}/presence/", ".lock"),
      ("\{home}/conversations/", ".db"),
    ]
    for f in files {
      for signal in signals {
        let (prefix, suffix) = signal
        if f.has_prefix(prefix) && f.has_suffix(suffix) {
          let id = f[prefix.length():f.length() - suffix.length()].to_owned()
          if id == o.conversation {
            ours = true
          } else if !others.contains(id) {
            others.push(id)
          }
        }
      }
    }
    if ours && others.is_empty() {
      return None
    }
  }
  Some(
    if others.is_empty() {
      "its block does not show \{client} with conversation \{o.conversation} in front now (a shell or another program). \{go_on(o)}"
    } else {
      "its block's \{client} shows conversation " +
      others.join(", ") +
      ", not \{o.conversation}. \{go_on(o)}"
    },
  )
}

///|
/// The processes of process group `pgid` and the files they hold open, as
/// `lsof -a -g PGID -Fpn` lists them; none when it does not answer.
async fn group(pgid : Int32) -> (Array[Int32], Array[String]) {
  let ran = Some(
    @async.with_timeout(10000, () => {
      @process.run(
        "lsof",
        ["-a", "-g", pgid.to_string(), "-Fpn"],
        stdin=Empty,
        stdout=Collect,
        stderr=Discard,
        accepted_exit_code=_ => true,
      )
    }),
  ) catch {
    _ => None
  }
  let pids = []
  let files = []
  if ran is Some(r) {
    for line in r.stdout_text().split("\n") {
      if line.has_prefix("p") {
        let pid = @string.parse_int(line[1:]) catch { _ => -1 }
        if pid > 0 {
          pids.push(pid)
        }
      } else if line.has_prefix("n") {
        files.push(line[1:].to_owned())
      }
    }
  }
  (pids, files)
}

///|
/// How the owner goes on when `o`'s block does not show its conversation,
/// with no setting changed: show it there again, as its client resumes
/// it, or bind the conversation that should take its turns. Codex names
/// its thread in its title only with `thread-id` among
/// `tui.terminal_title`'s items, which `-c` sets for one run (measured on
/// codex-cli 0.179.0).
fn go_on(o : Origin) -> String {
  let again = match o.engine {
    "codex" =>
      "`codex resume \{o.conversation} -c 'tui.terminal_title=[\"thread-id\",\"project\"]'`, its thread id in the title for that run only"
    "claude-code" => "`claude --resume \{o.conversation}`"
    "agy" => "`agy --conversation \{o.conversation}`"
    _ => "its client"
  }
  "To go on, with no setting changed: show it there again (\{again}), or run `\{@core.binary} runner bind \{o.id}` from the conversation that should take its turns. Nothing runs anywhere else meanwhile."
}

///|
/// What the method `what` of `o`'s block answers, or null.
async fn block_call(
  o : Origin,
  what : String,
  asked? : Map[String, (Int32, String)],
) -> Json {
  let (code, out) = rex(
    Some(o.server),
    ["block", "call", "-s", o.rex_session, "-b", o.block, what, "{}"],
    asked?,
  )
  if code == 0 {
    @json.parse(out) catch {
      _ => Json::null()
    }
  } else {
    Json::null()
  }
}

///|
/// Why the title of `o`'s block does not name its conversation's thread
/// (Codex's `thread-id` title item), set by codex, by process `by` when
/// given; or None when it does. The title alone asks no program: what
/// create, bind and a watch check, before a wake asks more.
async fn untitled(
  o : Origin,
  by? : Json,
  asked? : Map[String, (Int32, String)],
) -> String? {
  match block_call(o, "title", asked?) {
    {
      "title": String(title),
      "owner": { "pid": setter, "name": "codex", .. },
      ..
    } if (by is None || by == Some(setter)) &&
      names_thread(title.to_string(), o.conversation) => None
    _ =>
      Some(
        "its block's Codex does not name conversation \{o.conversation} in its title: another may be shown there, or its title has no `thread-id` item. Each wake defers, nothing sent, until it does. \{go_on(o)}",
      )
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
/// closed. An origin whose mandate has ended (completed, stopped, expired)
/// is not asked: no closure could change it, and its binding stays.
/// Origins sharing a server, block or title ask Rex each once in this pass;
/// each judges the answer by its own host and conversation, and the next
/// pass asks again.
async fn watch_origins(store : @db.Store) -> Array[Json] {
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
  let closed = []
  let asked = Map([])
  for o in live {
    serve(Some(o.id))
    match liveness(o, asked~) {
      Closed =>
        if store.write(dry_run=false, tx => close_origin(tx, o.serial)).0
          is Some(c) {
          closed.push(c)
        }
      Live => {
        seen(store, o, "live")
        // What a wake would find, kept for status before one comes.
        seen(store, o, displays(o, asked~).unwrap_or("shown"), column="shown")
      }
      Unknown(why) => seen(store, o, why)
    }
  }
  serve(None)
  closed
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
      "SELECT \{origin_columns},ended,why,state,bound,shown FROM origins WHERE ended IS NULL OR serial IN (SELECT serial FROM origins ORDER BY serial DESC LIMIT 20) ORDER BY serial DESC",
      [],
    )
    .map(r => {
      let o = origin_of(r)
      let json = origin_json(
        o,
        if r.is_null(12) {
          "bound"
        } else {
          r.text(14)
        },
      )
      if json is Object(fields) {
        fields["bound_ms"] = Json::number(r.int64(15).to_double())
        fields["ended_ms"] = if r.is_null(12) {
          Json::null()
        } else {
          Json::number(r.int64(12).to_double())
        }
        fields["why"] = if r.is_null(13) {
          Json::null()
        } else {
          Json::string(r.text(13))
        }
        fields["checked"] = if r.is_null(12) && !r.is_null(14) {
          Json::string(r.text(14))
        } else {
          Json::null()
        }
        // What its engine can do, apart from what was verified of it.
        fields["delivers"] = Json::boolean(delivers(o.engine))
        let (shown, warning) = readiness(
          o,
          if r.is_null(12) && !r.is_null(16) {
            Some(r.text(16))
          } else {
            None
          },
        )
        fields["shown"] = shown
        fields["warning"] = if !r.is_null(12) {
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
/// What one delivery into an origin's block came to (docs/adr/0018).
priv enum Delivery {
  /// The text and its Enter were typed: `submitted` or `queued`, as
  /// `factorium-rex terminal deliver` says. A transport's answer only: it
  /// proves no agent read it.
  Typed(String)
  /// Refused before anything was typed, and why.
  Refused(String)
  /// No answer in time, or one it does not know: it may have been typed.
  Unknown
}

///|
/// Type `message` and one Enter into `o`'s block on its bound Rex server,
/// named explicitly whatever server is the default: one `factorium-rex
/// terminal deliver`, the same for every engine, the message one argument,
/// never read by a shell. No interrupt, no key to clear a draft, nothing
/// read of the composer first: text in it is the owner's to lose, by their
/// decision.
async fn type_in(o : Origin, message : String) -> Delivery {
  guard which("factorium-rex") is Some(program) else {
    return Refused("factorium-rex is not on the runner's PATH")
  }
  let ran = Some(
    @async.with_timeout(30000, () => {
      @process.run(
        program,
        ["terminal", "deliver", "--handle", o.block, "--text=" + message],
        extra_env={ "FACTORIUM_REX_SERVER": o.server },
        stdin=Empty,
        stdout=Collect,
        stderr=Collect,
        accepted_exit_code=_ => true,
      )
    }),
  ) catch {
    _ => None
  }
  guard ran is Some(r) else { return Unknown }
  match
    (r.exit_code, @json.parse(r.stdout_text()) catch { _ => Json::null() }) {
    (0, { "delivery": String("submitted" | "queued" as how), .. }) =>
      Typed(how.to_string())
    (code, { "error": String(why), .. }) if code > 0 => Refused(why.to_string())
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
) -> @core.Answer raise {
  let parsed = @json.parse(report) catch { _ => Json::null() }
  guard parsed is Object(_) else {
    return @core.Answer::usage("give --report as one flat JSON object")
  }
  let who = callers()
  store.write(dry_run=false, tx => {
    guard tx
      .query(
        "SELECT outcome,token,origin FROM attempts WHERE turn=? AND id=?",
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
    guard who is Ok(found) &&
      found
      .iter()
      .any(c => {
        c.block == o.block &&
        c.engine == o.engine &&
        c.conversation == o.conversation
      }) else {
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
      fields["next"] = Json::string(
        if behind.is_empty() {
          "the runner applies it on its next pass; runner status shows its outcome"
        } else {
          "kept, not applied: \{behind.join("; ")}, which would apply it as that build does. Ask the owner for \{restart}: the new runner applies it once"
        },
      )
    }
    handoff(result)
  }).0
}
