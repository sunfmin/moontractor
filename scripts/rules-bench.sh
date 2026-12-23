#!/bin/sh
# What each delivery leaves in the store, and whether every turn's details
# stay as delivered (docs/adr/0066), against the stand-ins: disposable
# stores, two Rex blocks and Codex threads, never a real engine, tracker,
# mandate or setting.
#
#   scripts/rules-bench.sh OLD NEW STANDINS TURNS [MORE]
#
# OLD and NEW are moontractor executables, STANDINS the directory of this
# revision's stand-ins. The same workload runs on a store of OLD and one of
# NEW, side by side, until TURNS turns are delivered and answered, on a
# simulated clock: `app` always has ready work and, on a build that has them,
# holds a tracker grant for the first half; `lib` waits for its owner and explores. Each turn's
# details are read as delivered, and all again at the end. NEW then opens
# OLD's store, reads them all, and delivers MORE (default 10) turns there.
# Prints one JSON object: for each of the three, the bytes and pages kept
# past the store as enabled, free pages and WAL apart; the bytes of rules
# in the turns' rows and shared; the outcomes; messages, calls and models;
# ms a turn and a read. `same` holds what must be true: details as
# delivered when read again, OLD's equal to NEW's but for the paths of the
# binary and the store, OLD's unchanged by the upgrade, a refused answer
# refused by each, and equal outcomes, messages and calls.
set -eu
old=$1 new=$2 standins=$(cd "$3" && pwd) turns=$4 more=${5:-10}
work=$(mktemp -d "${TMPDIR:-/tmp}/rules-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
export PATH="$standins:/bin:/usr/bin" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
now() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$1"; }
mt() { "$binary" --db "$db" "$@"; }
# Whether this build has tracker grants (before docs/adr/0081).
grants() { "$binary" runner --help | grep 'runner grant' > /dev/null; }
# In the conversation of mandate $1.
here() { (export REX_BLOCK="block:$1" CODEX_THREAD_ID="thread-$1" CODEX_HOME="$db.codex-home"; shift; "$@"); }
# Works on the store in directory $1 with the executable $2.
use() { dir=$work/$1 binary=$2 db=$work/$1/store.db; export TRIAL="$db" HOME="$db.home"; }
# Pages in use once the WAL is folded in.
pages() { sql "PRAGMA wal_checkpoint(TRUNCATE)" > /dev/null; sql "SELECT p.page_count-f.freelist_count FROM pragma_page_count p,pragma_freelist_count f"; }
detail() { mt runner turn "$1" --turn "$2" | jq -c 'del(.outcome)'; }
# Every turn's details, a line each, into $1.
read_all() { sql "SELECT id,turn FROM attempts WHERE context IS NOT NULL ORDER BY turn" | tr '|' ' ' | while read -r id n; do detail "$id" "$n"; done > "$1"; }
begin() {
  mkdir "$dir"
  for id in app lib; do
    echo "block:$id" >> "$db.rex-blocks"
    echo "thread-$id" > "$db.rex-thread.block:$id"
    here "$id" mt mandate create "$id" --key open --words "Look after $id" --outcome "$id is trusted" \
      --scope "$id" --criterion "People trust $id" --next Start --mode ongoing > /dev/null
    sql "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',1000000)"
    mt runner enable "$id" > /dev/null
  done
  if grants; then mt runner grant app --checkout fixes --revision 1 > /dev/null; fi
  pages > "$dir/base"
  echo 0 > "$dir/done"
  echo 1000000 > "$dir/clock"
}
# Delivers and answers until $1 turns are, its first answer refused once.
# With $2, the turn whose answer is followed by the grant's revoke.
work_on() {
  from=$(cat "$dir/done") clock=$(cat "$dir/clock") began=$(now)
  n=$from
  while [ "$n" -lt "$1" ]; do
    got=$(mt runner once --wait --timeout 30)
    case $got in
      *'"delivered"'*) ;;
      *)
        clock=$((clock + 1800000))
        sql "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$clock)"
        [ "$clock" -lt 4000000000 ] || { echo "rules-bench: nothing due: $got" >&2; exit 1; }
        continue ;;
    esac
    id=$(printf '%s' "$got" | jq -r .id) turn=$(printf '%s' "$got" | jq -r .turn)
    detail "$id" "$turn" >> "$dir/delivered"
    n=$((n + 1))
    if [ "$id" = app ]; then
      report=$(jq -nc --argjson n "$n" '{fact:"module \($n) measured",next:"measure module \($n+1)",status:"ready"}')
    else
      report=$(jq -nc --argjson n "$n" '{fact:"look \($n) verified",next:"wait for the owner",status:"waiting",await:"owner"}')
    fi
    # From the other mandate's conversation: refused, nothing kept.
    if [ "$n" = 1 ]; then
      other=lib; [ "$id" = app ] || other=app
      here "$other" mt runner answer "$id" --turn "$turn" --report "$report" > /dev/null 2>&1 || echo refused > "$dir/refused"
    fi
    here "$id" mt runner answer "$id" --turn "$turn" --report "$report" > /dev/null
    mt runner once --wait --timeout 30 > /dev/null
    clock=$((clock + 300000))
    sql "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$clock)"
    [ "$n" != "${2:-}" ] || ! grants || mt runner revoke app > /dev/null
  done
  echo "$n" > "$dir/done"
  echo "$clock" > "$dir/clock"
  echo $((($(now) - began) / (n - from))) > "$dir/ms"
}
measure() {
  wal=$(stat -f %z "$db-wal" 2>/dev/null || echo 0)
  used=$(pages)
  shared=0
  [ "$(sql "SELECT count(*) FROM sqlite_master WHERE name='turn_rules'")" = 0 ] || shared=$(sql "SELECT COALESCE(SUM(LENGTH(CAST(text AS BLOB))),0) FROM turn_rules")
  start=$(now)
  read_all "$dir/reread"
  end=$(now)
  jq -n --argjson turns "$(cat "$dir/done")" --argjson base "$(cat "$dir/base")" --argjson used "$used" --argjson wal "$wal" \
    --argjson free "$(sql 'PRAGMA freelist_count')" --argjson page "$(sql 'PRAGMA page_size')" --argjson shared "$shared" \
    --argjson rows "$(sql "SELECT COALESCE(SUM(LENGTH(CAST(json_extract(context,'\$.rules') AS BLOB))),0) FROM attempts WHERE json_type(context,'\$.rules')='text'")" \
    --argjson texts "$(jq -r '.rules|@base64' "$dir/reread" | sort -u | wc -l)" \
    --argjson outcomes "$(sql "SELECT json_group_object(outcome,n) FROM (SELECT outcome,count(*) n FROM attempts GROUP BY outcome)")" \
    --argjson messages "$(cat "$db".queued.thread-* | grep -c '^-- queued --$')" --argjson rex "$(count rex-calls)" --argjson models "$(count launches)" \
    --argjson ms "$(cat "$dir/ms")" --argjson read "$((end - start))" \
    '{turns:$turns,enabled_pages:$base,kept_pages:($used-$base),kept_bytes:(($used-$base)*$page),kept_bytes_a_turn:((($used-$base)*$page/$turns)|round),free_pages:$free,wal_bytes:$wal,
      rules_texts:$texts,rules_bytes_in_turns:$rows,rules_bytes_shared:$shared,outcomes:$outcomes,messages:$messages,rex_calls:$rex,models_started:$models,
      ms_a_turn:$ms,ms_a_read:(($read/$turns)|round)}' > "$dir/result"
}
run() {
  use "$1" "$2"
  begin
  work_on "$turns" $((turns / 2))
  measure
}
run old "$old" &
first=$!
run new "$new"
wait "$first"
# The upgrade: a copy of OLD's store, its stand-ins' files beside it, in its
# own place, since details name that path.
use old "$new"
cp "$dir/result" "$work/old.result"
cp "$dir/reread" "$work/old.reread"
read_all "$work/upgraded.reread"
work_on $((turns + more))
measure
cp "$dir/result" "$work/upgraded.result"
read_all "$work/upgraded.end"
plain() { sed -e "s#$2#BINARY#g" -e "s#$work/[a-z]*/store.db#STORE#g" "$1"; }
holds() { if "$@" > /dev/null 2>&1; then echo true; else echo false; fi; }
head -n "$turns" "$work/old/delivered" > "$work/old.delivered"
plain "$work/old.reread" "$old" > "$work/old.plain"
plain "$work/new/reread" "$new" > "$work/new.plain"
calls() { jq -c '[.outcomes,.messages,.rex_calls,.models_started]' "$1"; }
calls "$work/old.result" > "$work/old.calls"
calls "$work/new/result" > "$work/new.calls"
jq -n --slurpfile old "$work/old.result" --slurpfile new "$work/new/result" --slurpfile upgraded "$work/upgraded.result" \
  --argjson again "$(holds cmp "$work/new/delivered" "$work/new/reread")" \
  --argjson builds "$(holds cmp "$work/old.plain" "$work/new.plain")" \
  --argjson upgrade "$(holds cmp "$work/old.delivered" "$work/upgraded.reread")" \
  --argjson after "$(holds cmp "$work/old/delivered" "$work/upgraded.end")" \
  --argjson refused "$(holds test -f "$work/old/refused" -a -f "$work/new/refused")" \
  --argjson calls "$(holds cmp "$work/old.calls" "$work/new.calls")" \
  '{old:$old[0],new:$new[0],upgraded:$upgraded[0],same:{read_again:$again,both_builds:$builds,upgraded:$upgrade,after_more_turns:$after,refused:$refused,outcomes_and_calls:$calls}}'
