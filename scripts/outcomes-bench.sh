#!/bin/sh
# What reading a mandate's outcomes costs, on a short and a long history
# (docs/adr/0059), against status, the ordinary read:
#
#   scripts/outcomes-bench.sh BEFORE AFTER [RUNS]
#
# BEFORE and AFTER are moontractor executables. The stores are those of
# scripts/history-fixture.sh, mandate m03 holding 1 and 1,000 of the finished
# attempts, each made a handoff that reported one of 40 problems, and as many
# more reports in its history. Each read runs RUNS times (default 21) in a
# fresh process, the two binaries in turn, with no Rex, Ringmaster or engine
# on its PATH but tripwires that record a call. Prints a JSON line a read: the
# medians of wall and CPU milliseconds and of peak memory in KB, the bytes
# answered, calls made of another program and whether the store changed.
set -eu
before=$1
after=$2
runs=${3:-21}
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/outcomes-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
"$here/history-fixture.sh" "$before" "$work" > /dev/null
mkdir "$work/bin"
for name in rex ringmaster replay-tracker codex claude agy; do
  printf '#!/bin/sh\necho %s >> "%s/calls"\n' "$name" "$work" > "$work/bin/$name"
done
chmod +x "$work/bin/"*
: > "$work/calls"
for size in short long; do
  sqlite3 "$work/$size.db" <<'SQL'
UPDATE attempts SET origin=1,wake=CASE WHEN turn%3=0 THEN 'ready work' ELSE 'an exploration of another direction in the mandate''s scope, the lead the agent named: question '||turn END,
 detail=json_object('fact','run '||turn||' answered in '||(turn%97)||' ms','next','go on','status','waiting','problem','problem '||(turn%40),'resolved',json(CASE WHEN turn%2 THEN 'true' ELSE 'false' END),'reference','runs/'||turn),
 context=json_object('turn',turn,'rules',printf('%.6000c','r'),'together',json_object('questions',json_array(json_object('question','question '||turn))))
WHERE outcome<>'uncertain' AND id='m03';
INSERT INTO history(id,key,at,request,brief,turn)
 SELECT a.id,'runner-'||a.turn,a.ended/1000,json_object('verb','report','fact','run '||a.turn,'check',1,'validation','test','before','3','after','2','timing','work','quality','equal','reference','bench'),
 (SELECT brief FROM history h WHERE h.id=a.id AND brief IS NOT NULL ORDER BY seq DESC LIMIT 1),a.turn
 FROM attempts a WHERE a.id='m03' AND outcome<>'uncertain';
SQL
done
uv run --no-project python - "$work" "$before" "$after" "$runs" <<'PY'
import json, os, shutil, statistics, subprocess, sys, time

work, before, after, runs = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
env = {"PATH": f"{work}/bin:/bin:/usr/bin", "HOME": work}


def measure(exe, db, read):
    out = open(f"{work}/out", "wb")
    start = time.perf_counter()
    child = subprocess.Popen([exe, "--db", db, *read.split()], stdout=out, env=env)
    _, status, used = os.wait4(child.pid, 0)
    wall = (time.perf_counter() - start) * 1000
    child.returncode = status
    out.close()
    if status:
        raise SystemExit(f"{exe} {read} failed: {status}")
    return wall, (used.ru_utime + used.ru_stime) * 1000, used.ru_maxrss / 1024


def dump(db):
    return subprocess.run(["sqlite3", db, ".dump"], capture_output=True, check=True).stdout


for history in ("short", "long"):
    for read in ("runner status", "runner compare m03"):
        sides = {"before": before, "after": after}
        kept = {}
        for side, exe in sides.items():
            # The first run of each binary opens its own copy, and migrates it.
            shutil.copy(f"{work}/{history}.db", f"{work}/{side}.db")
            measure(exe, f"{work}/{side}.db", read)
            kept[side] = dump(f"{work}/{side}.db")
        got = {side: [] for side in sides}
        size = {}
        for _ in range(runs):
            for side, exe in sides.items():
                got[side].append(measure(exe, f"{work}/{side}.db", read))
                size[side] = os.path.getsize(f"{work}/out")
        for side in sides:
            wall, cpu, kb = (round(statistics.median(v), 1) for v in zip(*got[side]))
            print(json.dumps({"read": read, "history": history, "build": side, "wall_ms": wall, "cpu_ms": cpu,
                              "peak_kb": kb, "bytes": size[side], "calls": sum(1 for _ in open(f"{work}/calls")),
                              "store_changed": dump(f"{work}/{side}.db") != kept[side]}))
PY
