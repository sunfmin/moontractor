///|
/// How long what a mandate's next step does not wait for is kept to be told
/// together, when no other wake comes first (docs/adr/0086).
const GATHER_MS : Int64 = 3600000L

///|
/// The most issues a message lists of what was gathered; its details hold all.
const GATHERED_SAID : Int32 = 20

///|
/// A followed issue that came to something its mandate's next step did not
/// wait for, not told yet: its title, and its state as its line of evidence
/// gives it.
#derive(ToJson)
priv struct Gathered {
  link : String
  title : String
  state : String
}

///|
/// Keep that issue `g` came to its state, to be told with others: waiting
/// since the first of its news not told.
fn gather(tx : @db.Tx, id : String, g : Gathered) -> Unit raise {
  tx.execute(
    "INSERT OR REPLACE INTO gathered(id,topic,title,state,at) SELECT ?1,?2,?3,?4,COALESCE((SELECT at FROM gathered WHERE id=?1 AND topic=?2),?5) FROM enrollment WHERE id=?1",
    [
      Text(id),
      Text(g.link),
      Text(g.title),
      Text(g.state),
      Int64(@jobs.clock(tx)),
    ],
  )
}

///|
/// What waits to be told to mandate `id`, oldest first, and the serial of the
/// last of it.
fn gathered(tx : @db.Tx, id : String) -> (Array[Gathered], Int64) raise {
  let mut upto = 0L
  let all = tx
    .query(
      "SELECT topic,title,state,serial FROM gathered WHERE id=? ORDER BY serial",
      [Text(id)],
    )
    .map(r => {
      upto = r.int64(3)
      { link: r.text(0), title: r.text(1), state: r.text(2), }
    })
  (all, upto)
}

///|
/// Forget what waits to be told to mandate `id`, up to `upto` or, with
/// `topic`, of that issue alone, as it is told or nothing is followed.
fn ungather(
  tx : @db.Tx,
  id : String,
  upto~ : Int64 = 9223372036854775807L,
  topic? : String,
) -> Unit raise {
  tx.execute(
    "DELETE FROM gathered WHERE id=?1 AND serial<=?2 AND topic=COALESCE(?3,topic)",
    [Text(id), Int64(upto), topic.map_or(Null, t => Text(t))],
  )
}

///|
/// Turn `number`'s message was typed: what it listed is told. One that only
/// may have been keeps it, told again: twice is better than never.
fn told_gathered(tx : @db.Tx, id : String, number : Int32) -> Unit raise {
  let upto = tx
    .query(
      "SELECT json_extract(context,'$.gathered.upto') FROM attempts WHERE turn=?",
      [Int(number)],
    )
    .get(0)
  if upto is Some(r) && !r.is_null(0) {
    ungather(tx, id, upto=r.int64(0))
  }
}

///|
/// Hold what waits to be told to mandate `id` at least `wait` ms more: its
/// delivery was put off.
fn put_off_gathered(tx : @db.Tx, id : String, wait : Int64) -> Unit raise {
  tx.execute("UPDATE gathered SET at=MAX(at,?) WHERE id=?", [
    Int64(@jobs.clock(tx) + wait - GATHER_MS),
    Text(id),
  ])
}

///|
/// What a message says of `all` that was gathered: each issue by its number
/// and title, and what it came to.
fn gathered_said(zh : Bool, all : Array[Gathered]) -> String {
  let say = (en : String, cn : String) => if zh { cn } else { en }
  let listed = all
    .iter()
    .take(GATHERED_SAID)
    .map(g => {
      let meant = if g.state.contains(landed_as) {
        say("has landed", "已合入")
      } else {
        state_said(zh, g.state).unwrap_or_else(() => {
          say(
            "now reads \{quote(zh, g.state)}",
            "现在是\{quote(zh, g.state)}",
          )
        })
      }
      "\{g.link} \{quote(zh, g.title)} \{meant}"
    })
    .collect()
    .join(say("; ", "；"))
  let more = all.length() - GATHERED_SAID
  let rest = if more > 0 {
    say(
      "; and \{more} more, in the details",
      "；另有 \{more} 个，见详情",
    )
  } else {
    ""
  }
  say(
    "Other issues since the last message: \{listed}\{rest}.",
    "上次之后其他票的变化：\{listed}\{rest}。",
  )
}
