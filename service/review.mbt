///|
/// How often a reviewer running in Rex is looked at, with no model: its
/// answer, its terminal's closure, its lifetime.
const REVIEW_POLL_MS : Int64 = 5000

///|
/// How long a reviewer's terminal may run when its mandate gives no time
/// of its own (`runner enable --seconds`): past it, the runner closes it.
const REVIEW_SECONDS : Int32 = 1800

///|
/// The label of the reviewer's terminal of turn `turn` of mandate `id`: how
/// a person finds it, and how the runner finds it again after a lost
/// receipt or a restart.
fn review_label(id : String, turn : Int32) -> String {
  "moontractor review \{id} turn \{turn}"
}

///|
/// A reviewer running now: where it runs and how to see it, as the plan of
/// its mandate says while it waits for it.
fn reviewing(tx : @db.Tx, turn : Int32) -> String raise {
  guard tx
    .query(
      "SELECT a.review_label,a.review_block,o.server FROM attempts a JOIN origins o ON o.serial=a.origin WHERE a.turn=?",
      [Int(turn)],
    )
    .get(0)
    is Some(r) else {
    return "turn \{turn} is an independent review"
  }
  let place = if r.is_null(1) {
    "its terminal, labelled \"\{r.text(0)}\", is being looked up in Rex"
  } else {
    "in the Rex terminal labelled \"\{r.text(0)}\": `rex -S \{r.text(2)} block focus \{r.text(1)}` shows it"
  }
  "turn \{turn} is an independent review, running \{place}; its answer returns to the origin conversation once"
}

///|
/// Run this turn's independent review: a fresh reviewer, in a terminal of
/// its own in the Rex session of origin `o`, a new window that takes no
/// focus, labelled by mandate and turn (docs/adr/0015). Only with that
/// origin bound and showing its conversation now, as a delivered turn
/// needs; else deferred, nothing started. The reviewer is Codex, whatever
/// the origin's engine (with the origin's home when that is Codex),
/// ephemeral and read-only, with the evidence and
/// the question alone; it writes its answer to a file of the runner's, which
/// `settle_reviews` applies once and returns to the origin with the
/// experiment. Kept `reviewing` before it starts, so a lost receipt or a
/// restart finds it again by its label and never starts a second.
async fn Turn::review(self : Turn, o : Origin, db : String) -> Json {
  let id = self.plan.brief.id
  let store = self.job.store
  if self.reach(o) is Some(result) {
    return result
  }
  let label = review_label(id, self.number)
  let file = absolute(db) + ".reviews/turn-\{self.number}.json"
  let lifetime = match self.plan.seconds {
    Finite(s) => s
    Unlimited => REVIEW_SECONDS
  }
  let prepared = store.write(dry_run=false, tx => {
      guard self.valid(tx) &&
        bound(tx, id) is Some(now) &&
        now.serial == o.serial else {
        return Err(self.end(tx, "superseded"))
      }
      tx.execute(
        "UPDATE enrollment SET budget=budget-1,last_turn=? WHERE id=?",
        [Int(self.number), Text(id)],
      )
      let (context, _) = self.framed(tx, tracker=None, first=false, review=true)
      context["mandate"] = Json::string(id)
      let prompt = review_instructions +
        "\n" +
        Json::object(context).stringify()
      tx.execute(
        "UPDATE attempts SET outcome='reviewing',origin=?,wake=?,prompt_bytes=?,review_label=?,review_file=?,review_until=? WHERE turn=?",
        [
          Int(o.serial),
          Text(self.plan.due_reason),
          Int(@utf8.encode(prompt).length()),
          Text(label),
          Text(file),
          Int64(@jobs.clock(tx) + lifetime.to_int64() * 1000L),
          Int(self.number),
        ],
      )
      Ok(prompt)
    }).0
  guard prepared is Ok(prompt) else { return prepared.unwrap_err() }
  // What an earlier store left at this path is no answer of this turn.
  let (code, out, said) = try {
    @fs.mkdir(absolute(db) + ".reviews", recursive=true, allow_existing=true)
    @fs.remove(file, allow_missing=true)
    launch_reviewer(o, label, file, prompt)
  } catch {
    e => (1, "", "its answer file could not be prepared: \{e}")
  }
  let json = @json.parse(out) catch { _ => Json::null() }
  store.write(dry_run=false, tx => {
    let result : Map[String, Json] = {
      "turn": ToJson::to_json(self.number),
      "id": Json::string(id),
      "label": Json::string(label),
      "server": Json::string(o.server),
    }
    match json {
      { "block_ids": [String(block), ..], .. } if code == 0 => {
        tx.execute(
          "UPDATE attempts SET review_block=? WHERE turn=? AND outcome='reviewing'",
          [Text(block), Int(self.number)],
        )
        result["runner"] = Json::string("reviewing")
        result["block"] = Json::string(block)
        result["find"] = Json::string("rex -S \{o.server} block focus \{block}")
        tx.change(kind="attempt", id~, from=None, to=Some(Json::object(result)))
        Json::object(result)
      }
      _ if code > 0 && out.trim().is_empty() => {
        // Refused, nothing started: tried again in a minute, never
        // anywhere else.
        let why = said.trim().split("\n").next().map_or("", l => l.to_owned())
        tx.execute(
          "UPDATE enrollment SET budget=budget+1 WHERE id=? AND budget IS NOT NULL",
          [Text(id)],
        )
        unlaunched(
          tx,
          id,
          self.plan.brief.revision,
          "the independent review could not start in Rex (\{why})",
        )
        let ended = self.end(tx, "unlaunched")
        if ended is Object(fields) {
          fields["refused"] = Json::string(why)
        }
        ended
      }
      _ => {
        // No answer that names a block: one may run. Found by its label.
        result["runner"] = Json::string("reviewing")
        result["block"] = Json::null()
        result["uncertain"] = Json::string(
          "Rex did not confirm the launch: its terminal is looked up by its label, and none is started meanwhile",
        )
        Json::object(result)
      }
    }
  }).0
}

///|
/// How the reason of a review that started no reviewer begins: its plan
/// shows it while the review is due again.
let no_reviewer : String = "an independent review started no reviewer"

///|
/// A review that started no reviewer: due again in a minute, at its
/// revision, saying why; nothing runs anywhere else meanwhile.
fn unlaunched(
  tx : @db.Tx,
  id : String,
  revision : Int32,
  why : String,
) -> Unit raise {
  tx.execute("UPDATE enrollment SET revision=?,due=?,hold=0,why=? WHERE id=?", [
    Int(revision),
    Int64(@jobs.clock(tx) + 60000L),
    Text(
      "\{no_reviewer}: \{why}: tried again in a minute; no reviewer runs anywhere else, and none is called independent that is not",
    ),
    Text(id),
  ])
}

///|
/// Start the reviewer in origin `o`'s Rex session: a new window, labelled,
/// taking no focus, started directly (no shell reads its words), in the
/// origin's directory (and Codex home, for a Codex origin), with its prompt
/// as one argument and
/// its answer written to `file`. Answers Rex's exit code, its answer and
/// its words; -1 when it did not answer in time.
async fn launch_reviewer(
  o : Origin,
  label : String,
  file : String,
  prompt : String,
) -> (Int32, String, String) {
  guard which("codex") is Some(codex) else {
    return (1, "", "codex is not on the runner's PATH")
  }
  let args = [
    "-S",
    o.server,
    "--autostart=false",
    "run",
    "--session",
    o.rex_session,
    "--label",
    label,
    "--focus=false",
    "--shell=none",
  ]
  if o.dir is Some(d) {
    args.append(["--cwd", d])
  }
  // Codex's home is the origin's only when the origin is Codex: another
  // client's state is never a reviewer's.
  if o.engine == "codex" && o.home is Some(h) {
    args.append(["--env", "CODEX_HOME=\{h}"])
  }
  args.append([
    "--json", "--", codex, "exec", "--ephemeral", "--sandbox", "read-only", "--skip-git-repo-check",
    "--ignore-user-config", "--no-subagents", "--color", "never", "-o", file, "--",
    prompt,
  ])
  let ran = Some(
    @async.with_timeout(15000, () => {
      @process.run("rex", args, stdin=Empty, stdout=Collect, stderr=Collect, accepted_exit_code=_ => {
        true
      })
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
/// The full path of program `name` on this process's PATH, if any.
async fn which(name : String) -> String? {
  for dir in variable("PATH").unwrap_or("").split(":") {
    let path = "\{dir}/\{name}"
    let found = @fs.exists(path) catch { _ => false }
    if !dir.is_empty() && found {
      return Some(path)
    }
  }
  None
}

///|
/// A reviewing turn as the store keeps it.
priv struct Review {
  turn : Int32
  id : String
  revision : Int32
  origin : Origin
  label : String
  file : String
  block : String?
  until : Int64
}

///|
/// Settle each reviewer running in Rex, with no model: an answer it wrote
/// is applied once, as the review's reply, and its experiment goes to the
/// origin; one whose mandate moved on (a steer, a pause, a stop, a disable,
/// a rebind, its origin's closure) is discarded and its terminal closed;
/// one whose terminal closed without an answer, or that ran past its
/// lifetime, ends, and its review waits for a new signal; one whose launch
/// was never confirmed is found by its label, or, when Rex holds none, ends
/// unlaunched. Answers the first that ended, if any.
async fn settle_reviews(job : @jobs.Job) -> Json? {
  let store = job.store
  let running = store.read(tx => {
    let rows = tx.query(
      "SELECT turn,id,revision,review_label,review_file,review_block,review_until,origin FROM attempts WHERE outcome='reviewing' ORDER BY turn",
      [],
    )
    let found : Array[Review] = []
    for r in rows {
      guard tx
        .query("SELECT \{origin_columns} FROM origins WHERE serial=?", [
          Int(r.int(7)),
        ])
        .get(0)
        is Some(o) else {
        continue
      }
      found.push({
        turn: r.int(0),
        id: r.text(1),
        revision: r.int(2),
        label: r.text(3),
        file: r.text(4),
        block: if r.is_null(5) {
          None
        } else {
          Some(r.text(5))
        },
        until: r.int64(6),
        origin: origin_of(o),
      })
    }
    found
  })
  let mut first = None
  for review in running {
    if review.settle(job) is Some(result) && first is None {
      first = Some(result)
    }
  }
  first
}

///|
/// The plan this review was made for, while it still stands: its mandate
/// enrolled and active at the same revision, its origin the one bound.
fn Review::current(self : Review, tx : @db.Tx) -> Plan? raise {
  guard bound(tx, self.id) is Some(o) && o.serial == self.origin.serial else {
    return None
  }
  schedule(tx)
  .iter()
  .find_first(p => {
    p.brief.id == self.id &&
    p.brief.revision == self.revision &&
    p.brief.status is ("ready" | "waiting" | "blocked")
  })
}

///|
/// Settle this review once, as `settle_reviews` says.
async fn Review::settle(self : Review, job : @jobs.Job) -> Json? {
  let store = job.store
  let o = self.origin
  if store.read(tx => self.current(tx)) is None {
    let block = match self.block {
      Some(b) => Some(b)
      None => self.find().0
    }
    if block is Some(b) {
      rex(Some(o.server), ["block", "close", b]) |> ignore
    }
    @fs.remove(self.file, allow_missing=true) catch {
      _ => ()
    }
    return store.write(dry_run=false, tx => {
        tx.execute(
          "UPDATE attempts SET outcome='superseded',ended=? WHERE turn=? AND outcome='reviewing'",
          [Int64(@jobs.clock(tx)), Int(self.turn)],
        )
        guard tx.query("SELECT changes()", [])[0].int(0) == 1 else { None }
        let result : Json = {
          "runner": "superseded",
          "turn": ToJson::to_json(self.turn),
          "id": Json::string(self.id),
          "closed": match block {
            Some(b) => Json::string(b)
            None => Json::null()
          },
        }
        tx.change(kind="attempt", id=self.id, from=None, to=Some(result))
        Some(result)
      }).0
  }
  if self.answer() is Some(text) {
    return self.apply(job, text)
  }
  let block = match self.block {
    Some(b) => b
    None =>
      match self.find() {
        (Some(b), _) => {
          store.write(dry_run=false, tx => {
            tx.execute(
              "UPDATE attempts SET review_block=? WHERE turn=? AND outcome='reviewing'",
              [Text(b), Int(self.turn)],
            )
          })
          |> ignore
          b
        }
        // Rex answered and holds none: its launch made nothing.
        (None, true) =>
          return self.end(
            job,
            "unlaunched",
            "its reviewer's launch was never confirmed and Rex holds no terminal labelled \"\{self.label}\"",
            retry=true,
          )
        (None, false) => return None
      }
  }
  match liveness({ ..o, block, }) {
    Closed =>
      // Its answer may have come as it closed.
      match self.answer() {
        Some(text) => self.apply(job, text)
        None =>
          self.end(
            job, "unanswered", "its independent reviewer's terminal closed without an answer",
          )
      }
    Live if store.read(@jobs.clock) > self.until => {
      rex(Some(o.server), ["block", "close", block]) |> ignore
      self.end(
        job, "expired", "its independent reviewer ran past its lifetime, and its terminal was closed",
      )
    }
    _ => None
  }
}

///|
/// The answer this review's reviewer wrote, if any.
async fn Review::answer(self : Review) -> String? {
  let there = @fs.exists(self.file) catch { _ => false }
  guard there else { return None }
  Some(@fs.read_text(self.file)) catch {
    _ => None
  }
}

///|
/// This review's terminal, by its exact label in its origin's Rex session,
/// and whether Rex answered at all.
async fn Review::find(self : Review) -> (String?, Bool) {
  let (code, out) = rex(Some(self.origin.server), [
    "block",
    "ls",
    "-s",
    self.origin.rex_session,
    "--json",
  ])
  let listed = @json.parse(out) catch { _ => Json::null() }
  guard code == 0 && listed is { "blocks": Array(blocks), .. } else {
    return (None, false)
  }
  for b in blocks {
    if b is { "block_id": String(id), "label": String(l), .. } &&
      l == self.label {
      return (Some(id.to_string()), true)
    }
  }
  (None, true)
}

///|
/// Apply the reviewer's answer `text` once, as the review's reply, under
/// the runner's lease and the mandate's revision: the review's answer then
/// goes to the origin with its experiment (`Turn::apply`). An answer that
/// is not one flat JSON object is refused as a review is.
async fn Review::apply(self : Review, job : @jobs.Job, text : String) -> Json? {
  // A model may wrap its object: the outermost braces hold it.
  let object = match (text.find("{"), text.rev_find("}")) {
    (Some(a), Some(b)) if a < b => text[a:b + 1].to_owned()
    _ => ""
  }
  let parsed = @json.parse(object) catch { _ => Json::null() }
  let report = match parsed {
    Object(obj) => reported(obj)
    _ => Json::object({})
  }
  let applied = job.store.write(dry_run=false, tx => {
      guard @jobs.owns(tx, job.id, @jobs.pid()) && self.current(tx) is Some(p) else {
        return None
      }
      let turn : Turn = {
        plan: { ..p, phase: "review", },
        number: self.turn,
        job,
      }
      Some(turn.apply(tx, { report, usage: Json::null(), }))
    }).0
  if applied is Some(_) {
    @fs.remove(self.file, allow_missing=true) catch {
      _ => ()
    }
  }
  applied
}

///|
/// End this review as `outcome`, saying `why` in its mandate's plan: it
/// waits for a new signal, or with `retry`, is due again in a minute.
fn Review::end(
  self : Review,
  job : @jobs.Job,
  outcome : String,
  why : String,
  retry~ : Bool = false,
) -> Json? raise {
  job.store.write(dry_run=false, tx => {
    guard self.current(tx) is Some(p) else { return None }
    let turn : Turn = {
      plan: { ..p, phase: "review", },
      number: self.turn,
      job,
    }
    if retry {
      tx.execute(
        "UPDATE enrollment SET budget=budget+1 WHERE id=? AND budget IS NOT NULL",
        [Text(self.id)],
      )
      unlaunched(tx, self.id, self.revision, why)
    } else {
      tx.execute(
        "UPDATE enrollment SET revision=?,due=NULL,hold=0,why=? WHERE id=?",
        [
          Int(self.revision),
          Text(
            "\{why}: new linked evidence or an owner update starts another review",
          ),
          Text(self.id),
        ],
      )
    }
    Some(turn.end(tx, outcome))
  }).0
}
