#!/bin/sh
# A due question's decision (docs/adr/0072) against the calls it replaces, on
# real Rex, read-only: nothing is typed, no store, mandate or setting read.
#
#   scripts/sight-parity.sh SERVER SESSION BLOCK [PAIRS]
#
# BLOCK is a live Codex block of SESSION on SERVER. Each of PAIRS (21) asks
# whoami, block inspect, program_status and title, and the one `rex do` that
# service/origin.mbt builds, in alternating order. Prints one JSON object:
# pairs, those whose host, program status and title are the same, and each
# side's median wall and client CPU seconds, answer bytes and processes.
set -eu
exec uv run --no-project python -I - "$(cd "$(dirname "$0")/.." && pwd)/service/origin.mbt" "$@" <<'PY'
import json, re, resource, statistics, subprocess, sys, time
source, server, session, block = sys.argv[1:5]
pairs = int(sys.argv[5]) if len(sys.argv) > 5 else 21
text = open(source).read()
def lua(name):
    said = re.search(r"let %s : String = (.*?)\n\n" % name, text, re.S).group(1)
    parts = re.findall(r'"(?:[^"\\]|\\.)*"|\w+', said)
    return "".join(json.loads(part) if part[0] == '"' else lua(part) for part in parts)
script = lua("sight_lua")
def rex(*args):
    done = subprocess.run(["rex", "-S", server, "--autostart=false", *args], capture_output=True, check=True)
    return json.loads(done.stdout), len(done.stdout)
def before():
    who, a = rex("whoami", "--json")
    _, b = rex("block", "inspect", block, "--json")
    status, c = rex("block", "call", "-s", session, "-b", block, "program_status", "{}")
    title, d = rex("block", "call", "-s", session, "-b", block, "title", "{}")
    return (who["host_id"], status, title), a + b + c + d
host = rex("whoami", "--json")[0]["host_id"]
given = json.dumps({"host": host, "session": session, "block": block})
def after():
    said, n = rex("do", "-s", session, "--json", "-e", script, "--args", given)
    return (said["host_id"], said["program_status"], said["title"]), n
def cpu():
    used = resource.getrusage(resource.RUSAGE_CHILDREN)
    return used.ru_utime + used.ru_stime
# What the decision reads, and no time of the status's last change.
def read(said):
    first = (said[1]["records"] or [{}])[0]
    return said[0], first.get("state"), first.get("effective_app"), first.get("owner"), said[2]
seen = {before: [], after: []}
same = 0
for i in range(pairs):
    answers = {}
    for side in (before, after) if i % 2 == 0 else (after, before):
        wall, used = time.perf_counter(), cpu()
        answers[side], size = side()
        seen[side].append((time.perf_counter() - wall, cpu() - used, size))
    same += read(answers[before]) == read(answers[after])
def told(side, processes):
    wall, used, size = (statistics.median(x) for x in zip(*seen[side]))
    return {"wall_s": round(wall, 4), "cpu_s": round(used, 4), "bytes": size, "processes": processes}
print(json.dumps({"pairs": pairs, "same": same, "before": told(before, 4), "after": told(after, 1)}))
PY
