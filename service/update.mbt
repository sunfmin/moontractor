///|
/// What changed for this turn, in a line, from its `details` as
/// `Turn::framed` made them: a correction or a review's answer it is told
/// once, else the first line of linked evidence when it is `fresh`,
/// changes first, else what the owner said since the last turn. None when
/// the reason it is due says it all.
fn Turn::change(
  self : Turn,
  tx : @db.Tx,
  details : Map[String, Json],
  fresh : Bool,
) -> String? raise {
  let id = self.plan.brief.id
  match details.get("pending") {
    Some({ "correction": String(c), .. }) => return Some(c)
    Some({ "independent_review": review, .. }) =>
      return Some(
        "an independent review answered: \{label(review, "hypothesis")}",
      )
    _ => ()
  }
  // As `ToJson` keeps an optional text: the text, or it in an array.
  if fresh &&
    details.get("linked") is Some(String(evidence) | Array([String(evidence)])) {
    return evidence
      .split("\n")
      .next()
      .map(line => line.strip_prefix(id + " ").unwrap_or(line).to_owned())
  }
  // An owner update since the last turn: what the owner said.
  guard tx
    .query(
      "SELECT h.request FROM history h JOIN enrollment e ON e.id=h.id WHERE h.id=? AND e.revision<>? ORDER BY h.seq DESC LIMIT 1",
      [Text(id), Int(self.plan.brief.revision)],
    )
    .get(0)
    is Some(r) else {
    return None
  }
  match @json.parse(r.text(0)) {
    { "verb": "report", "fact": String(f), .. } =>
      Some("the owner reported: \{f}")
    { "verb": "steer", "words": String(w), .. } =>
      Some("the owner steered it: \{w}")
    _ => None
  }
}

///|
/// Whether `text` holds Chinese: the owner's words decide the language of
/// the labels of an update.
fn chinese(text : String) -> Bool {
  text.iter().any(c => c >= '\u{4E00}' && c <= '\u{9FFF}')
}

///|
/// `text` on one line, at most `n` characters.
fn line(text : String, n : Int32) -> String {
  let flat = text.replace_all(old="\n", new=" ").trim().to_owned()
  if flat.length() > n {
    clip(flat, n - 1) + "…"
  } else {
    flat
  }
}

///|
/// The update a delivered turn puts in its origin conversation: short and
/// legible, in the owner's language (docs/adr/0014). The mandate, why now,
/// what changed and the next step; the tracker grant when it changed since
/// the last turn delivered there, so a compacted conversation never acts
/// on one it lost or one it no longer holds; and the one command that reads
/// the turn's details and says how to report. No rules, brief, inventory,
/// history or token: those are the details' (`runner turn`).
fn Turn::message(
  self : Turn,
  tx : @db.Tx,
  change~ : String?,
  grant~ : (Int32, String)?,
  first~ : Bool,
  retold~ : Bool,
  details~ : String,
) -> String raise {
  let b = self.plan.brief
  let zh = chinese(b.words + b.outcome + b.next)
  let previous = tx
    .query(
      "SELECT shown FROM attempts WHERE id=? AND origin IS NOT NULL AND turn<? ORDER BY turn DESC LIMIT 1",
      [Text(b.id), Int(self.number)],
    )
    .get(0)
    .map(r => if r.is_null(0) { None } else { Some(r.int(0)) })
  let moved = match previous {
    None => grant is Some(_)
    Some(serial) => serial != grant.map(g => g.0)
  }
  let lines = [
    if zh {
      "Moon Tractor · 任务 \{b.id} · 第 \{self.number} 轮"
    } else {
      "Moon Tractor · mandate \{b.id} · turn \{self.number}"
    },
    (if zh { "目标：" } else { "Mandate: " }) + line(b.outcome, 120),
    (if zh { "为何现在：" } else { "Why now: " }) +
    line(self.plan.due_reason, 160),
  ]
  if change is Some(c) {
    lines.push((if zh { "变化：" } else { "Change: " }) + line(c, 240))
  }
  lines.push((if zh { "下一步：" } else { "Next: " }) + line(b.next, 160))
  if moved {
    lines.push(
      match (grant, zh) {
        (Some((_, c)), false) =>
          "Tracker: you may ask for one write to \{c}'s tracker this turn; the details say how."
        (Some((_, c)), true) =>
          "跟踪器：本轮可请求向 \{c} 写入一次；详情里有做法。"
        (None, false) => "Tracker: no grant now; ask for no write."
        (None, true) => "跟踪器：现在没有授权，不要请求写入。"
      },
    )
  }
  if first {
    lines.push(
      if zh {
        "这个对话创建了此任务或被绑定到它：Moon Tractor 把它的每次唤醒依次送到这里。按本项目自己的规则和对方给的范围，在这里做下一步。"
      } else {
        "This conversation created or was bound to this mandate: Moon Tractor brings each of its wakes here, one at a time. Take the next step here, under this project's own rules and the person's scope."
      },
    )
  }
  // A conversation an earlier turn told to take one read-only step hears,
  // once, that this no longer holds (docs/adr/0015).
  if retold {
    lines.push(
      if zh {
        "先前几轮要求的只读、无副作用的一步不再适用：按本项目自己的规则和对方给的范围，在这里做该做的修改和验证；详情里有规则。"
      } else {
        "The read-only, no-side-effect step earlier turns asked for no longer holds: make the edits and checks this step needs here, under this project's own rules and the person's scope; the details give the rules."
      },
    )
  }
  lines.push(
    if zh {
      "做完后照详情回报，再用一两句话告诉对方结果或需要的决定。详情：\{details}"
    } else {
      "When done, report as the details say, then tell the person the outcome, or the decision you need, in a line or two. Details: \{details}"
    },
  )
  lines.join("\n")
}

///|
/// `runner turn ID --turn N`: the details of a turn delivered to an
/// origin, as it was delivered: why it was due, the brief, new evidence,
/// anything it is told once, the rules, the grant it was shown and how to
/// report. With `issues`, the shown grant's checkout's last issues, read
/// now. Reads only: the turn's wake and pending were handed over as it
/// was delivered, whether this is read or not.
async fn details(
  store : @db.Store,
  id : String,
  turn : Int32,
  listing : Bool,
) -> @core.Answer {
  let found = store.read(tx => {
    tx
    .query(
      "SELECT a.outcome,a.context,(SELECT checkout FROM grants WHERE id=a.id AND serial=a.shown) FROM attempts a WHERE turn=? AND id=? AND context IS NOT NULL",
      [Int(turn), Text(id)],
    )
    .get(0)
    .map(r => {
      (r.text(0), r.text(1), if r.is_null(2) { None } else { Some(r.text(2)) })
    })
  })
  guard found is Some((outcome, context, checkout)) else {
    return @core.Answer::usage(
      "turn \{turn} of `\{id}` was never delivered to an origin",
    )
  }
  guard @json.parse(context) is Object(fields) else {
    return @core.Answer::usage("turn \{turn} of `\{id}` kept no details")
  }
  fields["runner"] = Json::string("turn")
  fields["outcome"] = Json::string(outcome)
  if listing {
    fields["issues"] = match checkout {
      None => Json::string("the turn was shown no tracker grant")
      Some(c) =>
        match issues(c) {
          None => Json::string("factorium could not list the issues of \{c}")
          Some(rows) => inventory(rows)
        }
    }
  }
  handoff(Json::object(fields))
}
