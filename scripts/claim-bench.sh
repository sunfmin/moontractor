#!/bin/sh
# Contended job claims (docs/adr/0050, 0052, 0073, 0078), on one fixed workload, against
# the stand-ins: a disposable store and Rex block, never a real engine,
# tracker, owner mandate or setting.
#
#   [MAKER=BINARY] [LEFT=COMMAND] scripts/claim-bench.sh BINARY STANDINS [COMPETITORS [JOBS [LIMIT [ENDED [WAITING]]]]]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. The
# workload: an enabled mandate made in the block's conversation; then
# COMPETITORS jobs (default 1) another runner runs under a lease not yet
# past, and JOBS `runner once` jobs (default 37) queued behind them, with
# `jobs_max` LIMIT (default 0, half the cores), after ENDED `runner once`
# jobs done (default 0), the history a busy runner keeps. WAITING, when set,
# has the run name the last job queued, and WAITING more queued before that
# one: once JOBS are done a trigger holds the store to one job at a time, so
# the run ends with the WAITING left as they were (`untouched`). `in_order`
# says whether it ran the last, then the oldest in turn. LEFT is the JSON
# command of those left (default that of `runner once`). MAKER, when set, is
# the executable that makes the store, so the timed run is BINARY's first
# open of it, as an upgrade's is. Then one `job run`, timed through its exit.
# Prints one JSON object: the jobs it ran, each done with an answer, those
# left queued, and the runners that ran them; getconf launches (a
# getconf on PATH that counts each, then runs the host's); Rex calls;
# messages typed to the origin; the wall, user and system seconds of the
# run, its children's included.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
competitors=${3:-1}
jobs=${4:-37}
limit=${5:-0}
ended=${6:-0}
waiting=${7:-}
maker=${MAKER:-$binary}
once='{"command":"runner","verb":"once"}'
left=${LEFT:-$once}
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
mt() { "$maker" --db "$db" "$@"; }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$@"; }
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" \
  mt mandate create ship --key open --words Review --outcome "Release verified" \
  --scope Samples --criterion "the replay passes" --next Start > /dev/null
"$(dirname "$0")/enroll.sh" "$maker" "$db" ship
mt job list > /dev/null
sql "UPDATE store_config SET value = $limit WHERE key = 'jobs_max'"
sql "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < $ended) INSERT INTO jobs (command, status, answer) SELECT '$once', 'done', '{}' FROM n WHERE $ended > 0"
i=0
while [ "$i" -lt "$competitors" ]; do
  sql "INSERT INTO jobs (command, status, runner, lease_until) VALUES ('{\"command\":\"monitor\"}', 'running', $((999990 + i)), 9999999999999)"
  i=$((i + 1))
done
first=$(sql "SELECT COALESCE(MAX(id), 0) + 1 FROM jobs")
sql "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < $((jobs + ${waiting:-0}))) INSERT INTO jobs (command, status) SELECT CASE WHEN i >= $jobs AND i < $((jobs + ${waiting:-0})) THEN '$left' ELSE '$once' END, 'queued' FROM n WHERE $((jobs + ${waiting:-0})) > 0"
last=
if [ -n "$waiting" ]; then
  last=$((first + jobs + waiting - 1))
  sql "CREATE TABLE bench_ran (n INTEGER PRIMARY KEY, id INTEGER);
    CREATE TRIGGER bench_claimed AFTER UPDATE OF status ON jobs WHEN NEW.status = 'running' BEGIN INSERT INTO bench_ran (id) VALUES (NEW.id); END;
    CREATE TRIGGER bench_full AFTER UPDATE OF status ON jobs WHEN NEW.status = 'done' AND (SELECT COUNT(*) FROM bench_ran) >= $jobs BEGIN UPDATE store_config SET value = 1 WHERE key = 'jobs_max'; END"
fi
: > "$db.rex-calls"
: > "$db.getconf"
/usr/bin/time -p "$binary" --db "$db" job run $last 2> "$work/time"
ran=$(sql "SELECT COUNT(*) FROM jobs WHERE id >= $first AND status = 'done' AND answer IS NOT NULL")
runners=$(sql "SELECT COUNT(DISTINCT runner) FROM jobs WHERE id >= $first AND status = 'done'")
queued=$(sql "SELECT COUNT(*) FROM jobs WHERE id >= $first AND status = 'queued'")
messages=$(grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0)
more=
if [ -n "$waiting" ]; then
  more=$(sql "SELECT json_object('in_order', json(CASE WHEN (SELECT group_concat(id) FROM (SELECT id FROM bench_ran ORDER BY n)) = (SELECT group_concat(id) FROM (SELECT $last AS id UNION ALL SELECT * FROM (SELECT id FROM jobs WHERE id >= $first AND id < $last ORDER BY id LIMIT $((jobs - 1))))) THEN 'true' ELSE 'false' END), 'untouched', (SELECT COUNT(*) FROM jobs WHERE id >= $first AND status = 'queued' AND runner IS NULL AND lease_until IS NULL AND answer IS NULL AND why IS NULL))")
  more=",${more#?}"
  more=${more%?}
fi
seconds() { awk -v k="$1" '$1 == k {print $2}' "$work/time"; }
printf '{"ran":%s,"queued":%s,"runners":%s,"getconf":%s,"rex_calls":%s,"messages":%s,"wall_s":%s,"user_s":%s,"sys_s":%s%s}\n' \
  "$ran" "$queued" "$runners" "$(wc -l < "$db.getconf" | tr -d ' ')" \
  "$(wc -l < "$db.rex-calls" | tr -d ' ')" "$messages" \
  "$(seconds real)" "$(seconds user)" "$(seconds sys)" "$more"
