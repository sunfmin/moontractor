///|
/// The conversation a turn speaks in (docs/adr/0011). A mandate's main
/// session is the engine's own, kept on disk by the engine under the
/// account's home and resumed by its explicit id, never by the latest or by
/// a person's: the store keeps which, and stays the authority. An
/// independent review speaks in none: it keeps nothing.
priv enum Conversation {
  /// A new main session: its row in `sessions`, and the id the runner gave
  /// it, where the engine takes one (Claude Code); Codex names its own.
  Start(Int32, String?, String)
  /// The main session by its verified id, in the directory it began in.
  Resume(Int32, String, String)
  /// An independent review, isolated from the main session.
  Independent
  /// The mandate's origin conversation, in Rex (docs/adr/0013), which the
  /// runner does not start: true on the first turn delivered to it.
  Origin(Bool)
}

///|
/// Whether a turn in this conversation continues one that already holds
/// the mandate's instructions and checkpoint, and gets a delta.
fn Conversation::resumed(self : Conversation) -> Bool {
  self is (Resume(_, _, _) | Origin(false))
}

///|
/// The share of a model's context window past which a session is closed
/// and the next turn starts a new one from the store's checkpoint.
const PRESSURE_PERCENT : Int64 = 50

///|
/// The turns a session holds where its engine reports no context window
/// (Codex exec): past them the next turn starts a new one.
const UNMEASURED_TURNS : Int32 = 24

///|
/// The main session of mandate `id` for this turn on `engine` and
/// `account`: its own while it is live on them; else a new one, the old
/// one closed as on another engine or account. Under the writer lock: one
/// live session a mandate (the `live` index).
fn converse(
  tx : @db.Tx,
  id : String,
  turn : Int32,
  engine : String,
  account : String,
  dir : String,
) -> Conversation raise {
  if tx
    .query(
      "SELECT serial,engine,account,session,dir FROM sessions WHERE id=? AND ended IS NULL",
      [Text(id)],
    )
    .get(0)
    is Some(r) {
    if r.text(1) == engine && r.text(2) == account && !r.is_null(3) {
      return Resume(r.int(0), r.text(3), r.text(4))
    }
    close_session(
      tx,
      id,
      if r.is_null(3) {
        "its id was never confirmed"
      } else {
        "stablehand picked another engine or account"
      },
    )
  }
  let named = if engine == "claude-code" {
    Some(uuid("\{id}|\{turn}|\{@jobs.clock(tx)}|\{@jobs.pid()}|\{dir}"))
  } else {
    None
  }
  tx.execute(
    "INSERT INTO sessions(id,engine,account,session,dir,first_turn) VALUES(?,?,?,?,?,?)",
    [
      Text(id),
      Text(engine),
      Text(account),
      match named {
        Some(s) => Text(s)
        None => Null
      },
      Text(dir),
      Int(turn),
    ],
  )
  Start(tx.query("SELECT last_insert_rowid()", [])[0].int(0), named, dir)
}

///|
/// Close mandate `id`'s live session, saying why: the next turn starts a
/// new one from the store's checkpoint.
fn close_session(tx : @db.Tx, id : String, why : String) -> Unit raise {
  tx.execute("UPDATE sessions SET ended=?,why=? WHERE id=? AND ended IS NULL", [
    Int64(@jobs.clock(tx)),
    Text(why),
    Text(id),
  ])
}

///|
/// The engine command of a turn in `conversation`, and the directory it
/// runs in: the same read-only sandbox, or no tools, whether it starts,
/// resumes or reviews.
fn Conversation::command(
  self : Conversation,
  engine : String,
) -> (Array[String], String?) {
  if engine == "codex" {
    let common = ["--ignore-user-config", "--skip-git-repo-check"]
    match self {
      Independent | Origin(_) =>
        (
          [
            "codex", "exec", ..common, "--ephemeral", "--sandbox", "read-only", "--json",
            "-",
          ],
          None,
        )
      Start(_, _, dir) =>
        (
          ["codex", "exec", ..common, "--sandbox", "read-only", "--json", "-"],
          Some(dir),
        )
      // `resume` takes no --sandbox of its own: exec's, before it, holds.
      Resume(_, session, dir) =>
        (
          [
            "codex", "exec", "--sandbox", "read-only", "resume", ..common, "--json",
            session, "-",
          ],
          Some(dir),
        )
    }
  } else {
    let (mode, dir) = match self {
      Independent | Origin(_) => (["--no-session-persistence"], None)
      Start(_, named, dir) => (["--session-id", named.unwrap_or("")], Some(dir))
      Resume(_, session, dir) => (["--resume", session], Some(dir))
    }
    (
      [
        "claude", "-p", "--tools", "", "--strict-mcp-config", ..mode, "--output-format",
        "json",
      ],
      dir,
    )
  }
}

///|
/// The session id a reply must carry: the one resumed or named, or any for
/// a session Codex starts.
fn Conversation::expected(self : Conversation) -> String? {
  match self {
    Start(_, named, _) => named
    Resume(_, session, _) => Some(session)
    Independent | Origin(_) => None
  }
}

///|
/// The row in `sessions` a turn speaks in, if any.
fn Conversation::serial(self : Conversation) -> Int32? {
  match self {
    Start(serial, _, _) | Resume(serial, _, _) => Some(serial)
    Independent | Origin(_) => None
  }
}

///|
/// Whether an engine's failure says the session it was asked to resume is
/// not there: no turn ran, nothing was printed, and its own words say so.
/// Its words are matched here and kept nowhere.
fn missing_session(
  engine : String,
  code : Int32,
  out : String,
  said : String,
) -> Bool {
  code != 0 &&
  out.trim().is_empty() &&
  said.contains(
    if engine == "codex" {
      "no rollout found for thread id"
    } else {
      "No conversation found with session ID"
    },
  )
}

///|
/// Record a turn the session took: its id where Codex named it, its turns
/// and context; and close it past half its context window, or past
/// `UNMEASURED_TURNS` where the engine reports none.
fn Conversation::took(
  self : Conversation,
  tx : @db.Tx,
  id : String,
  reply : Reply,
) -> Unit raise {
  guard self.serial() is Some(serial) else { return }
  let (used, window) = match reply.usage {
    {
      "context_tokens": Number(used, ..),
      "context_window": Number(window, ..),
      ..
    } => (Some(used.to_int64()), Some(window.to_int64()))
    _ => (None, None)
  }
  let turns = tx.query(
    "UPDATE sessions SET session=COALESCE(session,?),turns=turns+1,context=?,window=? WHERE serial=? RETURNING turns",
    [
      match reply.session {
        Some(s) => Text(s)
        None => Null
      },
      match used {
        Some(n) => Int64(n)
        None => Null
      },
      match window {
        Some(n) => Int64(n)
        None => Null
      },
      Int(serial),
    ],
  )[0].int(0)
  match (used, window) {
    (Some(u), Some(w)) if w > 0L && u * 100L >= w * PRESSURE_PERCENT =>
      close_session(tx, id, "its context reached half its window")
    (None, _) | (_, None) if turns >= UNMEASURED_TURNS =>
      close_session(
        tx,
        id,
        "\{UNMEASURED_TURNS} turns on an engine that reports no context window",
      )
    _ => ()
  }
}

///|
/// A version 4 UUID from `seed`: the runner names a Claude Code session
/// before it starts, so a lost reply still names it.
fn uuid(seed : String) -> String {
  let hex = fingerprint_hex(seed + "|a") + fingerprint_hex(seed + "|b")
  let chars = hex.to_array()
  chars[12] = '4'
  chars[16] = "89ab"[chars[16].to_int() % 4].to_char().unwrap()
  let s = String::from_array(chars)
  "\{s[0:8]}-\{s[8:12]}-\{s[12:16]}-\{s[16:20]}-\{s[20:32]}"
}

///|
/// The 64-bit FNV-1a fingerprint of `text`, as 16 hex digits.
fn fingerprint_hex(text : String) -> String {
  let mut h = 14695981039346656037UL
  for byte in @utf8.encode(text) {
    h = (h ^ byte.to_uint64()) * 1099511628211UL
  }
  let digits = "0123456789abcdef"
  let out = StringBuilder()
  for i = 15; i >= 0; i = i - 1 {
    out.write_char(digits[((h >> (i * 4)) & 15UL).to_int()].to_char().unwrap())
  }
  out.to_string()
}
