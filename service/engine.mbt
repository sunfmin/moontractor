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
  meter? : Meter,
) -> String? {
  match o.engine {
    "codex" if !wake => untitled(o, asked?, meter?)
    "codex" =>
      match codex_in_front(o, block_call(o, "program_status", asked?, meter?)) {
        Ok(pid) => untitled(o, by=pid, asked?, meter?)
        Err(why) => Some(why)
      }
    "claude-code" | "agy" => in_front(o, asked?, meter?)
    engine => Some("no supported path delivers to a \{engine} conversation")
  }
}

///|
/// The process of codex in front of `o`'s block, by `status`, the block's
/// program status; else why there is none.
fn codex_in_front(o : Origin, status : Json) -> Result[Json, String] {
  match status {
    {
      "records": [
        { "effective_app": "codex", "owner": { "pid": pid, .. }, .. },
        ..,
      ],
      ..
    } => Ok(pid)
    _ => Err("its block does not show codex now. \{go_on(o)}")
  }
}

///|
/// The Claude Code or agy check of `displays`: the processes of the block's
/// foreground process group, as Rex names its leader and `lsof` its
/// members and their open files, read on this machine, so only for a
/// server on it (a Unix socket).
async fn in_front(
  o : Origin,
  asked? : Map[String, (Int32, String)],
  meter? : Meter,
) -> String? {
  let client = if o.engine == "agy" { "agy" } else { "Claude Code" }
  guard o.server.has_prefix("unix://") else {
    return Some(
      "its Rex server \{o.server} is not on this machine, where \{client}'s own record of its conversation is read. \{go_on(o)}",
    )
  }
  guard block_call(o, "process", asked?, meter?)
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
      let parsed = parse_json(record)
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
  let ran = exec(
    "lsof",
    ["-a", "-g", pgid.to_string(), "-Fpn"],
    timeout_ms=10000,
  )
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
/// Why the title of `o`'s block does not name its conversation's thread
/// (Codex's `thread-id` title item), set by codex, by process `by` when
/// given; or None when it does. The title alone asks no program: what
/// create, bind and a watch check, before a wake asks more.
async fn untitled(
  o : Origin,
  by? : Json,
  asked? : Map[String, (Int32, String)],
  meter? : Meter,
) -> String? {
  titled(o, block_call(o, "title", asked?, meter?), by?)
}

///|
/// `untitled`'s judgement of `answer`, what the block's `title` method
/// answered (null when it did not): None when codex set it, by process
/// `by` when given, naming `o`'s thread.
fn titled(o : Origin, answer : Json, by? : Json) -> String? {
  match answer {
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
/// The command that shows `o`'s conversation again. Codex names its thread
/// in its title only with `thread-id` among `tui.terminal_title`'s items,
/// which `-c` sets for one run (measured on codex-cli 0.179.0).
fn resumed(o : Origin) -> String {
  match o.engine {
    "codex" =>
      "`codex resume \{o.conversation} -c 'tui.terminal_title=[\"thread-id\",\"project\"]'`, its thread id in the title for that run only"
    "claude-code" => "`claude --resume \{o.conversation}`"
    "agy" => "`agy --conversation \{o.conversation}`"
    _ => "its client"
  }
}

///|
/// How the owner goes on when `o`'s block does not show its conversation,
/// with no setting changed: show it there again, as its client resumes
/// it, or bind the conversation that should take its turns.
fn go_on(o : Origin) -> String {
  "To go on, with no setting changed: show it there again (\{resumed(o)}), or run `\{@core.binary} runner bind \{o.id}` from the conversation that should take its turns. Nothing runs anywhere else meanwhile."
}

///|
/// The shells a block's terminal is left to as its agent exits.
let shells : Array[String] = [
  "sh", "bash", "zsh", "fish", "dash", "ksh", "tcsh", "csh", "nu", "pwsh",
]

///|
/// Whether nothing but its shell is left in `o`'s live block, on a server of
/// this machine: a shell is in front, under the terminal's login or as its
/// first program, and no other process has that terminal. An agent idle,
/// signed out, showing another conversation, suspended or in the background
/// is still one of its processes, whatever its title or state says. What
/// cannot be read is no exit.
async fn at_shell(
  o : Origin,
  asked? : Map[String, (Int32, String)],
  meter? : Meter,
) -> Bool {
  guard o.server.has_prefix("unix://") &&
    block_call(o, "process", asked?, meter?)
    is {
      "child": { "pid": Number(first, ..), "name": String(login), .. },
      "foreground": { "pid": Number(front, ..), "name": String(shell), .. },
      ..
    } &&
    shells.contains(shell.to_string()) &&
    (login == "login" || shells.contains(login.to_string())) &&
    exec("ps", ["-A", "-o", "pid=,tty="], timeout_ms=10000) is Some(ran) &&
    ran.exit_code == 0 else {
    return false
  }
  let held = []
  for line in ran.stdout_text().split("\n") {
    if line.split(" ").filter(w => w != "").to_array() is [pid, tty] {
      held.push((pid.to_owned(), tty.to_owned()))
    }
  }
  let first = first.to_int().to_string()
  let front = front.to_int().to_string()
  guard held.iter().find_first(p => p.0 == first) is Some((_, tty)) &&
    !(tty is ("?" | "??")) else {
    return false
  }
  let there = held.filter(p => p.1 == tty).map(p => p.0)
  there.contains(front) && there.iter().all(p => p == first || p == front)
}
