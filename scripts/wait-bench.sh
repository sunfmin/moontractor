#!/bin/sh
# How long `--wait` keeps its caller after the job is done (docs/adr/0043),
# on one fixed workload, against the stand-ins: a disposable store, Rex block
# and Codex thread, never a real engine, tracker, owner mandate or setting.
#
#   scripts/wait-bench.sh BINARY STANDINS
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. Prints one
# JSON object, a member per group of commands: how many, their done-to-exit
# seconds (from the job's status turning done, by a trigger the bench adds
# to the store, to the command's exit), wall seconds, the waiting command's
# CPU seconds, its reads of the job's state and events (lines
# `wait-bench: state|events` on its stderr, which only a build that counts
# them prints), the stand-ins' processes and Rex calls; and each pass's
# outcome.
#
# The workload: a mandate made in block:a's conversation waits, unchanged.
# Then `runner once --wait --timeout 15` passes, each a new process: 20
# with Rex refusing `rex do` (refused), 17 answering it (supported), 7 with
# the block busy (busy); then long jobs, `monitor --wait` of 20 and 50
# steps of 100 ms (long); then a monitor queued behind another, jobs_max 1
# (queued).
set -eu
binary=$1
standins=$(cd "$2" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/wait-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
# Each stand-in's start is counted.
for s in rex factorium-rex codex factorium; do
  printf '#!/bin/sh\necho %s >> "%s.procs"\nexec "%s/%s" "$@"\n' "$s" "$db" "$standins" "$s" > "$work/bin/$s"
  chmod +x "$work/bin/$s"
done
uv=$(command -v uv)
export PATH="$work/bin:/bin:/usr/bin" TRIAL="$db" STABLEHAND_CONFIG_DIR="$db.empty-home" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" "$@"; }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$@"; }
# Runs "$@", timed: prints its start, its end and its CPU seconds (user and
# system, of it alone, by wait4), its stdout to $work/out and its stderr
# appended to $work/err.
timed() {
  "$uv" run --no-project python -I -c '
import os, sys, time
out, err, argv = sys.argv[1], sys.argv[2], sys.argv[3:]
o = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC)
e = os.open(err, os.O_WRONLY | os.O_CREAT | os.O_APPEND)
start = time.time()
pid = os.fork()
if pid == 0:
    os.dup2(o, 1); os.dup2(e, 2); os.execvp(argv[0], argv)
_, _, used = os.wait4(pid, 0)
end = time.time()
print("%.6f %.6f %.6f" % (start, end, used.ru_utime + used.ru_stime))
' "$work/out" "$work/err" "$@"
}
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
printf '{"checkout":"app","number":1,"status":"working","comments":[],"waits":[]}' > "$db.issue"
here mt mandate create ship --key open --words Review --outcome "Release verified" --scope Samples \
  --criterion "tool 1.2 passes the replay" --next Start > /dev/null
"$(dirname "$0")/enroll.sh" "$binary" "$db" ship
sql "CREATE TABLE IF NOT EXISTS bench_done (job INTEGER, at REAL);
  CREATE TRIGGER IF NOT EXISTS bench_done AFTER UPDATE OF status ON jobs WHEN NEW.status = 'done'
  BEGIN INSERT INTO bench_done VALUES (NEW.id, (julianday('now') - 2440587.5) * 86400.0); END;"
# The first turn, answered: it waits, unchanged, from then on.
reply() {
  last=$(awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a")
  turn=$(printf '%s' "$last" | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  token=$(printf '%s' "$last" | tr ' ' '\n' | awk 'p{print; exit} $0=="--token"{p=1}')
  here mt runner answer ship --turn "$turn" ${token:+--token "$token"} \
    --report '{"fact":"waiting for the release","next":"verify it","status":"waiting","unchanged":true}' > /dev/null
}
mt runner once --wait --timeout 15 > /dev/null 2>&1
[ -e "$db.queued.thread-a" ] && reply
mt runner once --wait --timeout 15 > /dev/null 2>&1
: > "$db.procs"
: > "$db.rex-calls"
: > "$work/err"
trace=
groups='{}'
# Runs "$@" $1 times as group $2, a new process each, and adds the group.
group() {
  n=$1 name=$2
  shift 2
  procs=$(wc -l < "$db.procs") rex=$(wc -l < "$db.rex-calls")
  states=$(grep -c '^wait-bench: state$' "$work/err" || true)
  events=$(grep -c '^wait-bench: events$' "$work/err" || true)
  latency=0 wall=0 cpu=0 i=0
  while [ "$i" -lt "$n" ]; do
    set -- $(timed "$@") "$@"
    start=$1 end=$2 used=$3
    shift 3
    job=$(jq -r '.job // .state // empty' "$work/out" | head -1)
    got=$(jq -r '.runner // .samples // .error.code // "?"' "$work/out")
    done_at=$(sql "SELECT at FROM bench_done ORDER BY rowid DESC LIMIT 1")
    latency=$(echo "$latency + $end - $done_at" | bc -l)
    wall=$(echo "$wall + $end - $start" | bc -l)
    cpu=$(echo "$cpu + $used" | bc -l)
    trace="$trace $name:$got"
    i=$((i + 1))
  done
  groups=$(jq -c --arg name "$name" --argjson n "$n" \
    --arg latency "$latency" --arg wall "$wall" --arg cpu "$cpu" \
    --argjson states "$(($(grep -c '^wait-bench: state$' "$work/err" || true) - states))" \
    --argjson events "$(($(grep -c '^wait-bench: events$' "$work/err" || true) - events))" \
    --argjson procs "$(($(wc -l < "$db.procs") - procs))" \
    --argjson rex "$(($(wc -l < "$db.rex-calls") - rex))" \
    '.[$name] = {commands: $n, done_to_exit_s: ($latency | tonumber), wall_s: ($wall | tonumber), cpu_s: ($cpu | tonumber), state_reads: $states, event_reads: $events, processes: $procs, rex_calls: $rex}' <<EOF
$groups
EOF
)
}
echo fail > "$db.rex-do"
group 20 refused "$binary" --db "$db" runner once --wait --timeout 15
rm "$db.rex-do"
group 17 supported "$binary" --db "$db" runner once --wait --timeout 15
echo busy > "$db.rex-state.block:a"
group 7 busy "$binary" --db "$db" runner once --wait --timeout 15
rm "$db.rex-state.block:a"
group 1 long20 "$binary" --db "$db" monitor --steps 20 --interval-ms 100 --wait --timeout 30
group 1 long50 "$binary" --db "$db" monitor --steps 50 --interval-ms 100 --wait --timeout 30
sql "UPDATE store_config SET value = 1 WHERE key = 'jobs_max'"
mt monitor --steps 10 --interval-ms 100 > /dev/null
group 1 queued "$binary" --db "$db" monitor --steps 1 --interval-ms 100 --wait --timeout 30
jq -n --argjson groups "$groups" --arg trace "${trace# }" '$groups + {passes: $trace}'
