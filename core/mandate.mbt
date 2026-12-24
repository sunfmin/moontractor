///|
#derive(ToJson, @json.FromJson)
struct Evidence {
  check : Int32
  validation : String
  reference : String
  fact : String
  /// When it was observed, Unix seconds, and at which revision.
  at : Double?
  revision : Int32?
  /// What it was made on: a version, a run.
  subject : String?
  value : Double?
  unit : String?
}

///|
/// When a failure or a hypothesis was last said to hold, and the criterion
/// the failure is of.
#derive(ToJson, @json.FromJson)
struct Since {
  at : Double
  revision : Int32
  check : Int32?
}

///|
#derive(ToJson, @json.FromJson)
struct Findings {
  fact : String
  reference : String?
  failed : String?
  failed_since : Since?
  hypothesis : String?
  hypothesis_since : Since?
  before_seconds : Double?
  after_seconds : Double?
  timing : String?
  resources : String?
  quality : String?
  unknowns : String?
}

///|
/// One bounded handoff. Historical reports stay in the log.
#derive(ToJson, @json.FromJson)
pub struct Brief {
  id : String
  revision : Int32
  words : String
  direction : String
  outcome : String
  scope : String
  criteria : Array[String]
  priority : String
  mode : String
  deadline : String?
  order : String
  status : String
  next : String
  paused_from : String?
  findings : Findings?
  evidence : Array[Evidence]
  rounds : Int32
}

///|
/// Whether a check of this brief rests on evidence `reference` already.
pub fn Brief::cites(self : Brief, reference : String) -> Bool {
  self.evidence.iter().any(e => e.reference == reference)
}

///|
fn missing(b : Brief) -> Array[String] {
  let pending = []
  for i, criterion in b.criteria {
    if !b.evidence.iter().any(e => e.check == i + 1) {
      pending.push(criterion)
    }
  }
  pending
}

///|
fn seconds(s : String) -> Int64 {
  @string.parse_int64(s) catch {
    _ => -1L
  }
}

///|
/// Whether the mandate has ended for good: completed, stopped or expired.
/// No write moves it again, so nothing it holds is watched.
pub fn Brief::ended(self : Brief) -> Bool {
  self.status is ("completed" | "stopped" | "expired")
}

///|
pub fn Brief::at(self : Brief, now : Int64) -> Brief {
  if self.status != "completed" &&
    self.status != "stopped" &&
    self.deadline is Some(end) &&
    seconds(end) <= now {
    { ..self, status: "expired", }
  } else {
    self
  }
}

///|
pub fn Brief::show(self : Brief) -> Json {
  let json = ToJson::to_json(self)
  if json is Object(fields) {
    fields["missing"] = ToJson::to_json(missing(self))
  }
  json
}

///|
/// How many later observations of a mandate's goal, or later writes to it,
/// make what was said of it old: told no more as so now, but asked about
/// (docs/adr/0087).
const OLD_OBSERVATIONS : Int32 = 10

///|
const OLD_UPDATES : Int32 = 20

///|
/// Whether what was observed is old, `observations` and `updates` later.
pub fn old(observations : Int32, updates : Int32) -> Bool {
  observations >= OLD_OBSERVATIONS || updates >= OLD_UPDATES
}

///|
/// How what is old is settled, for the agent asked.
let settling : String = "Each was so when it was observed and is not known to be now: never tell it as present. Settle it with your next report. For failed or hypothesis: hold, once you saw that it still holds, or drop. For a check: verify it again with check, or drop \"check N\"."

///|
/// When check `n` of this brief was verified, Unix seconds.
pub fn Brief::verified_at(self : Brief, n : Int32) -> Double? {
  self.evidence.iter().find_first(e => e.check == n).bind(e => e.at)
}

///|
/// This brief without the passes of `superseded` checks, each observed
/// again since: a pass holds until its criterion's next observation.
pub fn Brief::standing(self : Brief, superseded : Array[Int32]) -> Brief {
  {
    ..self,
    evidence: self.evidence.filter(e => !superseded.contains(e.check)),
  }
}

///|
/// This brief as it is told: what is so now, each with its age, and apart,
/// under `to_settle`, what only was so. `later` counts the observations made
/// after a time, and the releases or runs they were made on.
pub fn Brief::told(
  self : Brief,
  superseded : Array[Int32],
  later : (Double) -> (Int32, Int32) raise,
) -> Json raise {
  let to_settle : Array[Json] = []
  // Its age, once it may still be told as present.
  let age = (
    what : String,
    said : String,
    at : Double?,
    revision : Int32?,
    subject : String?,
    over : Bool,
  ) => {
    let age : Map[String, Json] = Map([])
    let mut settle = over || at is None
    if at is Some(t) {
      let (observations, releases) = later(t)
      let updates = self.revision - revision.unwrap_or(0)
      age["observations_since"] = ToJson::to_json(observations)
      age["releases_since"] = ToJson::to_json(releases)
      age["updates_since"] = ToJson::to_json(updates)
      settle = settle || old(observations, updates)
    }
    if settle {
      let entry : Map[String, Json] = {
        "what": Json::string(what),
        "was": Json::string(said),
        "age": Json::object(age),
      }
      if at is Some(t) {
        entry["at"] = Json::number(t)
      }
      if subject is Some(s) {
        entry["subject"] = Json::string(s)
      }
      to_settle.push(Json::object(entry))
      return None
    }
    Some(Json::object(age))
  }
  let evidence : Array[Json] = []
  for e in self.evidence {
    let over = superseded.contains(e.check)
    if age("check \{e.check}", e.fact, e.at, e.revision, e.subject, over)
      is Some(a) &&
      ToJson::to_json(e) is Object(fields) {
      fields["age"] = a
      evidence.push(Json::object(fields))
    }
  }
  guard self.standing(superseded).show() is Object(fields) else {
    return Json::null()
  }
  fields["evidence"] = Json::array(evidence)
  if self.findings is Some(f) && fields.get("findings") is Some(Object(told)) {
    for
      said in [
        ("failed", f.failed, f.failed_since),
        ("hypothesis", f.hypothesis, f.hypothesis_since),
      ] {
      let (name, text, since) = said
      guard text is Some(t) && !blank(t) else { continue }
      match
        age(
          name,
          t,
          since.map(s => s.at),
          since.map(s => s.revision),
          None,
          false,
        ) {
        Some(a) => told[name + "_age"] = a
        None => {
          told.remove(name)
          told.remove(name + "_since")
        }
      }
    }
  }
  if !to_settle.is_empty() {
    fields["to_settle"] = {
      "how": Json::string(settling),
      "items": Json::array(to_settle),
    }
  }
  Json::object(fields)
}

///|
fn may_finish(
  current : Int32,
  expected : Int32,
  expired : Bool,
  missing : Int32,
) -> Bool where {
  proof_ensure: result => {
    !result || (expected == current && !expired && missing == 0)
  },
} {
  expected == current && !expired && missing == 0
}

///|
fn retain(given : String?, previous : String?) -> String? {
  if given is None {
    previous
  } else {
    given
  }
}

///|
fn blank(value : String) -> Bool {
  value.trim().is_empty()
}

///|
/// The kinds of time a report's before and after can be, each with what it
/// is (docs/adr/0033). Only `work` is elapsed work to compare and cut; the
/// others stay evidence, never execution time.
pub let timings : Array[(String, String)] = [
  ("work", "each a complete, measured execution of the same workload"),
  ("planned", "a scheduled interval or wait the mandate chose"),
  ("simulated", "a step of a virtual or simulated clock"),
  ("lag", "the delay before a due step was picked up"),
]

///|
/// The kinds of time a report's before and after can be, in one sentence
/// naming every kind, for what tells a reporter.
pub fn timing_guide() -> String {
  let kinds = timings.map(k => "\{k.0} (\{k.1})").join(", ")
  "One of \{kinds}: only work is compared as elapsed work; a pair of another kind or none is kept as evidence only."
}

///|
/// The number `text` gives, or not a number.
fn number(text : String) -> Double {
  @string.parse_double(text) catch {
    _ => 0.0 / 0.0
  }
}

///|
/// The names a report's hold or drop gives, a comma between.
fn names(given : String?) -> Array[String] {
  given
  .unwrap_or("")
  .split(",")
  .map(n => n.trim().to_owned())
  .filter(n => n != "")
  .collect()
}

///|
fn conflict(message : String) -> Answer {
  Answer::refuse(
    Conflict,
    message,
    "read the current mandate with show and use its revision and a fresh key",
  )
}

///|
/// None on success means an old report, retained without a new brief.
pub fn decide(
  verb : MandateVerb,
  current : Brief?,
  now : Int64,
  agent_failed~ : Bool = false,
) -> Result[Brief?, Answer] {
  let expected = match verb {
    Steer(revision~, ..)
    | Report(revision~, ..)
    | Finish(revision~, ..)
    | Pause(revision~, ..)
    | Resume(revision~, ..)
    | Stop(revision~, ..) => revision
    Create(..) => 0
    _ => return Err(Answer::usage("expected a mandate write"))
  }
  let current = current.map(b => b.at(now))
  let revision = match current {
    None => {
      guard verb is Create(..) else { return Err(conflict("no such mandate")) }
      1
    }
    Some(b) => {
      if verb is Create(..) {
        return Err(conflict("mandate already exists"))
      }
      if verb is Report(..) && expected > 0 && expected < b.revision {
        return Ok(None)
      }
      if expected != b.revision {
        return Err(conflict("current revision is \{b.revision}"))
      }
      if b.ended() {
        return Err(conflict("mandate is \{b.status}"))
      }
      b.revision + 1
    }
  }
  match verb {
    Create(
      id~,
      words~,
      outcome~,
      scope~,
      criterion~,
      priority~,
      mode~,
      deadline~,
      notify_only~,
      next~,
      ..
    )
    | Steer(
      id~,
      words~,
      outcome~,
      scope~,
      criterion~,
      priority~,
      mode~,
      deadline~,
      notify_only~,
      next~,
      ..
    ) => {
      let allow = verb is Steer(allow_validation=true, ..)
      let clear = verb is Steer(clear_deadline=true, ..)
      if allow && notify_only {
        return Err(
          Answer::usage("choose one of --allow-validation and --notify-only"),
        )
      }
      if clear && deadline is Some(_) {
        return Err(
          Answer::usage("choose one of --clear-deadline and --deadline"),
        )
      }
      let priority = priority.unwrap_or_else(() => {
        current.map_or("normal", b => b.priority)
      })
      let mode = mode.unwrap_or_else(() => current.map_or("finite", b => b.mode))
      let deadline = if clear {
        None
      } else {
        retain(deadline, current.bind(b => b.deadline))
      }
      let restricted = current is Some({ order: "notify-only", .. })
      if id.contains("\n") ||
        id.contains("\r") ||
        criterion.is_empty() ||
        [id, words, outcome, scope, priority, next, ..criterion]
        .iter()
        .any(blank) {
        return Err(
          Answer::usage("give nonblank direction and at least one --criterion"),
        )
      }
      if !(mode is ("finite" | "ongoing" | "time-boxed")) ||
        (mode == "time-boxed" && deadline is None) ||
        (deadline is Some(end) && seconds(end) < 0L) {
        return Err(
          Answer::usage(
            "use --mode finite, ongoing or time-boxed. Give a Unix --deadline for time-boxed work or explicitly change --mode to clear it",
          ),
        )
      }
      let paused = current is Some({ status: "paused", .. })
      let b : Brief = {
        id,
        revision,
        words: current.map(b => b.words).unwrap_or(words),
        direction: words,
        outcome,
        scope,
        criteria: criterion,
        priority,
        mode,
        deadline,
        order: if notification_only(restricted, notify_only, allow) {
          "notify-only"
        } else {
          "validate"
        },
        status: if paused {
          "paused"
        } else {
          "ready"
        },
        next,
        paused_from: if paused {
          Some("ready")
        } else {
          None
        },
        findings: None,
        evidence: [],
        rounds: 0,
      }
      Ok(Some(b.at(now)))
    }
    _ => {
      guard current is Some(b) else { return Err(conflict("no such mandate")) }
      update(b, verb, revision, now, agent_failed~)
    }
  }
}

///|
fn update(
  b : Brief,
  verb : MandateVerb,
  revision : Int32,
  now : Int64,
  agent_failed~ : Bool,
) -> Result[Brief?, Answer] {
  match verb {
    Report(
      fact~,
      reference~,
      validation~,
      check~,
      withdraw~,
      failed~,
      hypothesis~,
      before~,
      after~,
      timing=kind,
      resources~,
      quality~,
      unknowns~,
      measured=quantity_of,
      value~,
      unit~,
      subject~,
      hold~,
      drop~,
      next~,
      status~,
      ..
    ) => {
      guard !blank(fact) &&
        !blank(next) &&
        status is ("ready" | "blocked" | "waiting") else {
        return Err(
          Answer::usage(
            "give a fact, next step and ready, blocked or waiting status",
          ),
        )
      }
      let baseline = before.map(number)
      let measured = after.map(number)
      match (baseline, measured) {
        (None, None) => ()
        (Some(a), Some(z)) if a >= 0 && z >= 0 && a.is_finite() && z.is_finite() =>
          ()
        _ =>
          return Err(
            Answer::usage("give both timings in nonnegative finite seconds"),
          )
      }
      if kind is Some(k) &&
        (measured is None || !timings.iter().any(t => t.0 == k)) {
        return Err(
          Answer::usage(
            "give timing beside both timings, as one of \{timings.map(t => t.0).join(", ")}",
          ),
        )
      }
      if b.status == "paused" {
        return Err(conflict("resume before reporting"))
      }
      if withdraw is Some(n) &&
        (
          n <= 0 ||
          n > b.criteria.length() ||
          check == withdraw ||
          failed.map_or(true, blank)
        ) {
        return Err(
          Answer::usage(
            "give --withdraw a criterion number other than --check, with --failed saying why",
          ),
        )
      }
      let value = value.map(number)
      let of_criterion = if quantity_of is None { check } else { quantity_of }
      if (value is None && (quantity_of is Some(_) || unit is Some(_))) ||
        (
          value is Some(v) &&
          !(v.is_finite() &&
          of_criterion is Some(n) &&
          n > 0 &&
          n <= b.criteria.length())
        ) {
        return Err(
          Answer::usage(
            "give a value as a number, of the criterion --measured or --check names",
          ),
        )
      }
      let held = names(hold)
      let dropped = names(drop)
      if !held.iter().all(n => n is ("failed" | "hypothesis")) ||
        !dropped
        .iter()
        .all(n => {
          n is ("failed" | "hypothesis") ||
          b.criteria.mapi((i, _) => "check \{i + 1}").contains(n)
        }) {
        return Err(
          Answer::usage(
            "hold names failed or hypothesis, drop those or check N, a comma between; to hold a check, verify it again with --check",
          ),
        )
      }
      let evidence = match (check, validation, reference) {
        (None, None, _) => b.evidence
        (Some(n), _, _) if agent_failed && n > 0 && n <= b.criteria.length() =>
          b.evidence.filter(e => e.check != n)
        (Some(n), Some(kind), Some(location)) if n > 0 &&
          n <= b.criteria.length() &&
          !blank(location) &&
          kind is ("test" | "measurement" | "observation") =>
          [
            ..b.evidence.filter(e => e.check != n),
            {
              check: n,
              validation: kind,
              reference: location,
              fact,
              at: Some(now.to_double()),
              revision: Some(revision),
              subject,
              value: if of_criterion == Some(n) {
                value
              } else {
                None
              },
              unit,
            },
          ]
        _ =>
          return Err(
            Answer::usage(
              "give a criterion number, validation (test, measurement or observation) and evidence reference",
            ),
          )
      }
      let evidence = evidence.filter(e => {
        withdraw != Some(e.check) && !dropped.contains("check \{e.check}")
      })
      let said = (
        name : String,
        given : String?,
        of_check : Int32?,
        before : (String?, Since?),
      ) => {
        let (kept, since) = before
        let at = now.to_double()
        if given is Some(_) {
          (given, Some({ at, revision, check: of_check, }))
        } else if dropped.contains(name) ||
          // Verified since, by the check that failed.
          (
            !agent_failed &&
            check is Some(_) &&
            since is Some(s) &&
            s.check == check
          ) {
          (None, None)
        } else if held.contains(name) && kept is Some(_) {
          (kept, Some({ at, revision, check: since.bind(s => s.check), }))
        } else {
          before
        }
      }
      let before = b.findings
      let (failed, failed_since) = said(
        "failed",
        failed,
        if check is None {
          withdraw
        } else {
          check
        },
        (before.bind(f => f.failed), before.bind(f => f.failed_since)),
      )
      let (hypothesis, hypothesis_since) = said(
        "hypothesis",
        hypothesis,
        None,
        (before.bind(f => f.hypothesis), before.bind(f => f.hypothesis_since)),
      )
      let findings : Findings = {
        fact,
        reference,
        failed,
        failed_since,
        hypothesis,
        hypothesis_since,
        before_seconds: baseline,
        after_seconds: measured,
        timing: kind,
        resources,
        quality,
        unknowns,
      }
      Ok(
        Some({
          ..b,
          revision,
          status,
          next,
          findings: Some(findings),
          evidence,
        }),
      )
    }
    Finish(revision=expected, ..) => {
      let pending = missing(b)
      guard may_finish(
        b.revision,
        expected,
        b.status == "expired",
        pending.length(),
      ) else {
        return Err(
          Answer::refuse(
            Unverified,
            "missing validation for \{pending.join(", ")}",
            "report a check with validation and an evidence reference for each missing criterion",
          ),
        )
      }
      if b.status != "ready" {
        return Err(conflict("cannot finish while \{b.status}"))
      }
      Ok(
        Some(
          if b.mode == "ongoing" {
            { ..b, revision, rounds: b.rounds + 1, evidence: [], }
          } else {
            { ..b, revision, status: "completed", rounds: b.rounds + 1, }
          },
        ),
      )
    }
    Pause(..) if b.status != "paused" =>
      Ok(
        Some({ ..b, revision, status: "paused", paused_from: Some(b.status), }),
      )
    Resume(..) if b.paused_from is Some(status) =>
      Ok(Some({ ..b, revision, status, paused_from: None, }))
    Stop(..) =>
      Ok(Some({ ..b, revision, status: "stopped", paused_from: None, }))
    _ => Err(conflict("operation unavailable while \{b.status}"))
  }
}

///|
/// A new direction alone cannot grant authority to validate.
fn notification_only(
  restricted : Bool,
  requested : Bool,
  allow : Bool,
) -> Bool where {
  proof_ensure: result => {
    (result || !requested) && (result || !restricted || allow)
  },
} {
  requested || (restricted && !allow)
}
