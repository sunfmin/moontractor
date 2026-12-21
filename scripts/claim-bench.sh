#!/bin/sh
# Contended job claims (docs/adr/0049), on one fixed workload, against the
# stand-ins: a disposable store and Rex block, never a real engine,
# tracker, owner mandate or setting.
#
#   scripts/claim-bench.sh BINARY STANDINS [COMPETITORS [JOBS [LIMIT]]]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. The
# workload: an enabled mandate made in the block's conversation; then
# COMPETITORS jobs (default 1) another runner runs under a lease not yet
# past, and JOBS `runner once` jobs (default 37) queued behind them, with
# `jobs_max` LIMIT (default 0, half the cores). Then one `job run`, timed
# through its exit. Prints one JSON object: the jobs it ran, each done with an
# answer, those left queued, and the runners that ran them; getconf launches (a
# getconf on PATH that counts each, then runs the host's); Rex calls;
# messages typed to the origin; the wall, user and system seconds of the
# run, its children's included.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
competitors=${3:-1}
jobs=${4:-37}
limit=${5:-0}
work=$(mktemp -d "${TMPDIR:-/tmp}/claim-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/getconf" <<EOF
#!/bin/sh
echo "\$*" >> "$db.getconf"
exec /usr/bin/getconf "\$@"
EOF
chmod +x "$work/bin/getconf"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$@"; }
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" \
  mt mandate create ship --key open --words Review --outcome "Release verified" \
  --scope Samples --criterion "the replay passes" --next Start > /dev/null
mt runner enable ship > /dev/null
mt job list > /dev/null
sql "UPDATE store_config SET value = $limit WHERE key = 'jobs_max'"
i=0
while [ "$i" -lt "$competitors" ]; do
  sql "INSERT INTO jobs (command, status, runner, lease_until) VALUES ('{\"command\":\"monitor\"}', 'running', $((999990 + i)), 9999999999999)"
  i=$((i + 1))
done
first=$(sql "SELECT COALESCE(MAX(id), 0) + 1 FROM jobs")
i=0
while [ "$i" -lt "$jobs" ]; do
  sql "INSERT INTO jobs (command, status) VALUES ('{\"command\":\"runner\",\"verb\":\"once\"}', 'queued')"
  i=$((i + 1))
done
: > "$db.rex-calls"
: > "$db.getconf"
/usr/bin/time -p "$binary" --db "$db" job run 2> "$work/time"
ran=$(sql "SELECT COUNT(*) FROM jobs WHERE id >= $first AND status = 'done' AND answer IS NOT NULL")
runners=$(sql "SELECT COUNT(DISTINCT runner) FROM jobs WHERE id >= $first AND status = 'done'")
queued=$(sql "SELECT COUNT(*) FROM jobs WHERE id >= $first AND status = 'queued'")
messages=$(grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0)
seconds() { awk -v k="$1" '$1 == k {print $2}' "$work/time"; }
printf '{"ran":%s,"queued":%s,"runners":%s,"getconf":%s,"rex_calls":%s,"messages":%s,"wall_s":%s,"user_s":%s,"sys_s":%s}\n' \
  "$ran" "$queued" "$runners" "$(wc -l < "$db.getconf" | tr -d ' ')" \
  "$(wc -l < "$db.rex-calls" | tr -d ' ')" "$messages" \
  "$(seconds real)" "$(seconds user)" "$(seconds sys)"
