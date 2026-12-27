# Replays what one real mandate's followed goal did over some days, its own
# reports given back as its conversation gave them, through one moontractor
# executable, against the stand-ins on a simulated clock (docs/adr/0086):
# a disposable store, never a real engine, tracker, owner mandate or setting.
#
#   uv run --no-project scripts/gather-replay.py BINARY STANDINS STORE CHANGES \
#     MANDATE GOAL CHECKOUT FROM TO [--await first]
#
# STORE is a copy of the store holding MANDATE; CHANGES the tracker's events
# of CHECKOUT and of goals, one archived JSON event per line.
# FROM and TO are UTC dates or times. Every turn delivered is answered with the
# newest report the conversation had given by then, after the time that turn
# took; with `--await first`, that report also awaits, as data, the first
# issue its next step names and the checkout's next QA trial. Prints one JSON
# object: the messages, and of each landing its followed issues made the
# minutes until a message told its number, and whether a report acted on it.
import atexit
import json
import os
import pathlib
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from datetime import datetime, timezone

# The tracker, compiled: a pass reads each open issue, a process each.
STUB = r"""
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
int main(int n, char **a) {
  char path[4096], buf[65536];
  size_t k;
  const char *file;
  if (n > 2 && !strcmp(a[1], "changes") && !strcmp(a[2], "--limit")) file = "base";
  else if (n > 2 && !strcmp(a[1], "changes")) file = "events";
  else if (n > 2 && !strcmp(a[1], "goal")) file = "goal";
  else if (n > 2 && !strcmp(a[1], "checkout")) file = "checkouts";
  else if (n > 5) snprintf(buf, sizeof buf, "%s.brief", a[4]), file = strdup(buf);
  else if (n > 4) file = a[4];
  else return 2;
  snprintf(path, sizeof path, "%s/%s", getenv("REPLAY"), file);
  FILE *f = fopen(path, "r");
  if (!f) { puts("{\"error\":{\"code\":\"no_issue\",\"message\":\"none\"}}"); return 1; }
  while ((k = fread(buf, 1, sizeof buf, f))) fwrite(buf, 1, k, stdout);
  return 0;
}
"""


def main() -> None:
    binary, standins, store, changes, mandate, goal, repo, since, until = sys.argv[1:10]
    typed = sys.argv[10:] == ["--await", "first"]
    day = lambda s: int(datetime.fromisoformat(s).replace(tzinfo=timezone.utc).timestamp() * 1000)
    lo, hi = day(since), day(until)
    real = sqlite3.connect(store)
    reports = real.execute(
        "SELECT started,ended,detail FROM attempts WHERE id=? AND detail IS NOT NULL AND ended IS NOT NULL ORDER BY turn",
        [mandate],
    ).fetchall()
    issues: dict[int, dict] = {}
    halted: dict[int, str] = {}
    members: set[int] = set()
    steps = []
    for line in open(changes):
        e = json.loads(line)
        if e["kind"] == "goal" or e["event"] in (
            "IssueOpened", "IssueClosed", "WorkerLimited", "WorkerResumed", "WorkerUnparked",
        ) or (e["event"] == "IssueCommented" and e["data"]["by"] == "owner"):
            steps.append(e)

    work = pathlib.Path(tempfile.mkdtemp(prefix="gather-replay."))
    atexit.register(shutil.rmtree, work, ignore_errors=True)
    (work / "bin").mkdir()
    subprocess.run(["cc", "-O2", "-x", "c", "-", "-o", str(work / "bin/replay-tracker")], input=STUB, text=True, check=True)
    (work / "base").write_text('{"cursor":"base","changes":[]}')
    (work / "checkouts").write_text(json.dumps([{"checkout": repo, "path": "/nowhere"}]))
    db = work / "store.db"
    env = {
        "MOONTRACTOR_REPLAY": "tracker",
        "PATH": f"{work}/bin:{os.path.abspath(standins)}:/bin:/usr/bin",
        "HOME": str(work), "TRIAL": str(db), "TZ": "UTC", "REPLAY": str(work),
    }
    here = env | {"REX_BLOCK": "block:a", "CODEX_THREAD_ID": "thread-a", "CODEX_HOME": f"{db}.codex-home"}

    def run(*args: str, env: dict = env) -> dict:
        done = subprocess.run([binary, "--db", str(db), *args], capture_output=True, text=True, env=env)
        if done.returncode:
            sys.exit(f"{args}: {done.stdout}{done.stderr}")
        return json.loads(done.stdout.splitlines()[-1])

    def sql(text: str, *args) -> None:
        with sqlite3.connect(db, timeout=10) as c:
            c.execute(text, args)

    def at(ms: int) -> None:
        sql("INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',?)", ms)

    def show(n: int) -> None:
        i = issues[n]
        i["status"] = "closed" if i["reason"] else "parked" if n in halted else "working"
        (work / str(n)).write_text(json.dumps(i))
        doing = {"status": "waiting" if n in halted else "working", "why": halted.get(n), "since": 1}
        (work / f"{n}.brief").write_text(json.dumps({"status": i["status"], "doing": doing}))

    def take(e: dict) -> int | None:
        """Plays one event; answers the issue it closed as landed."""
        n, data = e.get("number"), e["data"]
        if e["kind"] == "goal":
            for p in data.get("parts", []) if data.get("goal") == int(goal) else []:
                where, m = p["issue"].split("#")
                if where == repo and int(m) in issues:
                    members.add(int(m))
            return None
        if e["event"] == "IssueOpened":
            issues[n] = {"checkout": repo, "number": n, "title": data["title"], "reason": None, "waits": [], "comments": []}
        if n not in issues:
            return None
        if e["event"] == "IssueClosed":
            issues[n]["reason"] = data.get("reason") or "closed"
        elif e["event"] == "IssueCommented":
            issues[n]["comments"].append({"by": "owner", "text": data["text"], "decided": None, "at": e["at"]})
        elif e["event"] == "WorkerLimited":
            halted[n] = data["said"]
        elif e["event"] != "IssueOpened" and halted.pop(n, None) is None:
            return None
        show(n)
        landed = e["event"] == "IssueClosed" and (data.get("reason") or "").startswith("landed as")
        return n if landed else None

    def publish(count: int, touched: list[dict]) -> None:
        rows: dict[str, list] = {"done": [], "under_way": []}
        for m in sorted(members):
            done = bool(issues[m]["reason"])
            row = {"issue": f"{repo}#{m}"} | ({"finished": True} if done else {"at": "working"})
            rows["done" if done else "under_way"].append(row)
        (work / "goal").write_text(json.dumps(
            {"goal": int(goal), "name": "g", "state": "open", "of": len(members), "stuck": [], **rows}
        ))
        (work / "events").write_text(json.dumps({"changes": touched, "cursor": f"c{count}"}))

    # A member closed before, or that nothing happens to, is left out: each
    # would only be read again at every pass.
    for e in [e for e in steps if e["at"] < lo]:
        take(e)
    steps = [e for e in steps if lo <= e["at"] < hi]
    moving = {e.get("number") for e in steps}
    members &= {m for m in moving if m in issues and not issues[m]["reason"]}
    publish(0, [])

    def report(ms: int) -> tuple[dict, int]:
        given = [r for r in reports if r[0] <= ms][-1]
        full = json.loads(given[2])
        said = {"fact": f"{ms}: {full['fact']}", "next": full["next"], "status": "waiting"}
        first = re.search(r"#(\d+)", full["next"])
        if typed:
            named = [f"{repo}#{first[1]}"] if first else []
            said["await"] = ",".join([*named, f"next:{repo}:QA trial"])
        return said, given[1] - given[0]

    queue = pathlib.Path(f"{db}.queued.thread-a")
    typed_at: list[tuple[int, str]] = []
    pathlib.Path(f"{db}.rex-blocks").write_text("block:a\n")
    pathlib.Path(f"{db}.rex-thread.block:a").write_text("thread-a\n")
    run("mandate", "create", "m", "--words", "follow the goal", "--outcome", "o", "--scope", "s",
        "--criterion", "c", "--next", "read the goal", "--mode", "ongoing", "--key", "k", env=here)
    at(lo)
    sql("INSERT OR REPLACE INTO projects VALUES('m',?)", repo)
    run("briefing", "follow", "m", "--source", f"goal:{goal}", "--revision", "1")
    run("runner", "enable", "m")
    # Its own questions are no part of what the goal wakes.
    run("runner", "explore", "m", "--off")
    run("briefing", "tick")

    free = lo
    out: tuple[dict, int] | None = None

    def look(ms: int) -> None:
        """One pass at `ms`, or, with a turn out, its answer once it is due."""
        nonlocal free, out
        at(ms)
        if out:
            if ms < free:
                run("briefing", "tick")
                return
            turn = re.findall(r"--turn (\d+)", typed_at[-1][1])[-1]
            run("runner", "answer", "m", "--turn", turn, "--report", json.dumps(out[0]), env=here)
            out = None
        for _ in range(3):
            got = run("runner", "once", "--wait", "--timeout", "30")
            if got["runner"] == "delivered":
                message = queue.read_text().split("\n-- queued --\n")[len(typed_at)]
                typed_at.append((ms, message))
                out = report(ms)
                free = ms + out[1]
                return
            if got["runner"] == "idle":
                return

    look(lo)
    landings: list[tuple[int, int]] = []
    followed: dict[int, bool] = {}
    ticks = list(range(lo, hi, 900_000))
    count = 0
    while steps or ticks:
        nxt = min([s["at"] for s in steps[:1]] + ticks[:1] + ([free] if out else []))
        touched = []
        while steps and steps[0]["at"] <= nxt + 5000:
            e = steps.pop(0)
            if (n := take(e)) is not None:
                landings.append((e["at"], n))
            if e.get("number") in issues and e["event"] != "IssueOpened":
                touched.append({k: e[k] for k in ("kind", "event", "checkout", "number")})
        if ticks and ticks[0] <= nxt:
            ticks.pop(0)
        if touched:
            count += 1
            publish(count, touched)
        look(nxt + 5000)
        for ms, n in landings:
            if n not in followed and nxt - ms <= 60_000:
                with sqlite3.connect(db, timeout=10) as c:
                    seen = c.execute("SELECT observed FROM following WHERE id='m'").fetchone()[0] or ""
                followed[n] = f'"{repo}#{n}"' in seen

    acted = lambda ms, n: any(r[0] >= ms and re.search(rf"#{n}\b", json.loads(r[2])["fact"]) for r in reports)
    told, untold = [], []
    for ms, n in landings:
        if not followed.get(n):
            continue
        first = next((t for t, m in typed_at if t >= ms and re.search(rf"{repo}#{n}\b", m)), None)
        row = {"issue": n, "title": issues[n]["title"][:60], "acted_on": acted(ms, n)}
        if first is None:
            untold.append(row | {"member": n in members})
        else:
            told.append(row | {"minutes": round((first - ms) / 60000, 1)})
    delays = sorted(r["minutes"] for r in told) or [0]
    json.dump({
        "messages": len(typed_at) - 1,
        "halts_told": sum("limit" in m.lower() for _, m in typed_at),
        "landings_told": len(told), "median_minutes": delays[len(delays) // 2], "longest_minutes": delays[-1],
        "acted_on_told": sum(r["acted_on"] for r in told), "members_untold": sum(r["member"] for r in untold),
        "told": told, "untold": untold, "sent": typed_at,
    }, sys.stdout, ensure_ascii=False)


main()
