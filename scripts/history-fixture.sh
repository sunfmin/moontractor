#!/bin/sh
# Builds the two 30-mandate stores of ADR 0005 with binary $1 into
# directory $2: short.db (30 briefs, 30 attempts) and long.db (the same 30
# current briefs, byte for byte, after 30,000 older ones and stale reports;
# 30,000 finished attempts interleaved by id). Both hold one unresolved
# hold older than 20 rows, stale entries and retry/defer counters, on a
# fixed clock so every read answers the same bytes.
set -eu
exe=$1
dir=$2
mkdir -p "$dir"
rm -f "$dir"/short.db* "$dir"/long.db*
db=$dir/short.db
i=0
while [ $i -lt 30 ]; do
  id=$(printf 'm%02d' $i)
  "$exe" --db "$db" mandate create "$id" --key open --words "Review $id" \
    --outcome Validated --scope Samples --criterion Verify --next Start >/dev/null
  "$exe" --db "$db" runner enable "$id" >/dev/null
  i=$((i + 1))
done
sqlite3 "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',2000000000000)"

# $1 rows of attempts, interleaved by id; turn 5 an unresolved hold.
attempts() {
  cat <<SQL
WITH RECURSIVE n(k) AS (SELECT 1 UNION ALL SELECT k+1 FROM n WHERE k<$1)
INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,retry,pid,usage,detail)
SELECT k, printf('m%02d',(k-1)%30), 1, 'j'||k, 1, CASE WHEN k%7=0 THEN 'experiment' ELSE 'act' END,
 1000*k, 1000*k+5, CASE WHEN k=5 THEN NULL ELSE 1000*k+900 END,
 CASE WHEN k=5 THEN 'uncertain' WHEN k%5=0 THEN 'deferred' WHEN k%5=1 THEN 'verified'
      WHEN k%5=2 THEN 'progress' ELSE 'unchanged' END,
 k%3, CASE WHEN k%4=0 THEN NULL ELSE 100+k END, '{"tokens":'||k||'}', NULL
FROM n;
SQL
}

cp "$db" "$dir/long.db"
attempts 30 | sqlite3 "$db"
sqlite3 "$db" "INSERT INTO history(id,key,at,request,brief) SELECT id,'stale',at,request,NULL FROM history WHERE id IN ('m03','m17')"

# long: 1,000 older briefs per id and stale reports between them, then the
# current briefs again, so the latest of each is byte-equivalent.
sqlite3 "$dir/long.db" <<'SQL'
CREATE TEMP TABLE cur AS SELECT id,key,at,request,brief FROM history ORDER BY seq;
DELETE FROM history;
WITH RECURSIVE n(k) AS (SELECT 0 UNION ALL SELECT k+1 FROM n WHERE k<999)
INSERT INTO history(id,key,at,request,brief)
SELECT c.id, 'old'||n.k, c.at, c.request, c.brief FROM n, cur c ORDER BY n.k, c.id;
INSERT INTO history(id,key,at,request,brief) SELECT id,key,at,request,brief FROM cur;
SQL
attempts 30000 | sqlite3 "$dir/long.db"
sqlite3 "$dir/long.db" "INSERT INTO history(id,key,at,request,brief) SELECT id,'stale',at,request,NULL FROM history WHERE id IN ('m03','m17') AND key='open'"
for f in short long; do
  sqlite3 "$dir/$f.db" "SELECT '$f', (SELECT COUNT(*) FROM history), (SELECT COUNT(*) FROM history WHERE brief IS NULL), (SELECT COUNT(*) FROM attempts), (SELECT COUNT(*) FROM attempts WHERE ended IS NULL), (SELECT COUNT(*) FROM enrollment)"
done
