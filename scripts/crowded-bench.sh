#!/bin/sh
# One relevant landing among many of another checkout seen by the same pass
# (docs/adr/0069), against the stand-ins: a disposable store, Rex block,
# Codex thread and tracker, never a real engine, tracker or mandate.
#
#   scripts/crowded-bench.sh BINARY STANDINS TOTAL [PLACE [NAME [SEEN [CASE [HISTORY]]]]]
#
# TOTAL issues of a followed goal land at day 4: the relevant issue, the
# first of the checkout `app`, which the case measured at day 0 names, at PLACE (default 1) of the goal's list, the rest
# of checkout NAME (aaa, the default, before app by name; fixes, after). SEEN
# is tied (default), all by one pass, or staggered, the relevant issue by
# the pass a second before. CASE is relevant (default), unrelated (the relevant issue stays under way) or
# predating (it landed before the measurement). HISTORY puts that many
# reports naming nothing, landings of `app` before the measurement and
# landings of `far` since in the store first. The answer verifies the relevant issue;
# three restarts follow, passes at days 5 and 6, and the tool awaited is
# installed at day 10. Prints one JSON object: the questions, whether they
# name the relevant issue and another, what is covered after, the messages of the
# restarts, the installation and after it, BINARY's calls, models and ms
# since the landing.
set -eu
one="app#1"
binary=$1 standins=$(cd "$2" && pwd) total=$3 place=${4:-1} name=${5:-aaa}
seen=${6:-tied} case=${7:-relevant} long=${8:-0}
work=$(mktemp -d "${TMPDIR:-/tmp}/crowded-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/tool" <<'TOOL'
#!/bin/sh
echo "tool $(cat "$TRIAL.tool-version")"
TOOL
chmod +x "$work/bin/tool"
jq=$(command -v jq)
export PATH="$work/bin:$standins/../replay:$standins:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC HOME="$db.home"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$1"; }
clock() { sql "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || true; }
asked() { grep 'Its last optimization took' "$db.queued.thread-a" 2>/dev/null | grep -c "$1" || true; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
once() { got=$(mt runner once --wait --timeout 30 | "$jq" -r .runner); }
answer() { here mt runner answer self --turn "$(turn)" --report "$1" > /dev/null; }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
ms() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
said() { "$jq" -nc --arg f "$1" --arg a "${2:-installed:tool>1.0.0}" '{fact:$f,next:"run the check once it can",status:"waiting",unchanged:true,await:$a}'; }
# Event $1: the relevant issue is $2 and the others are $3, working or closed.
shows() {
  reason=null
  [ "$2" = working ] || reason='"landed as 96ed321c7cc8f2c97bacc14d4270c0e5f3090ea6"'
  echo "{\"checkout\":\"app\",\"number\":1,\"status\":\"$2\",\"reason\":$reason,\"comments\":[],\"waits\":[]}" > "$db.issue"
  members= at=0 i=101
  while [ "$at" -lt "$total" ]; do
    at=$((at + 1))
    if [ "$at" = "$place" ]; then members="$members app#1=$2"; continue; fi
    f=$db.$name.$i
    echo Work > "$f.title"
    echo "$3" > "$f.status"
    [ "$3" = working ] || printf 'landed as %s' "${i}b${i}b${i}b${i}b${i}b${i}b${i}b${i}b${i}b${i}b" > "$f.reason"
    members="$members $name#$i=$3" i=$((i + 1))
  done
  rows=$(echo "$members" | tr ' ' '\n' | "$jq" -Rnc '[inputs|select(.!="")|split("=")|{issue:.[0],at:"working",finished:(.[1]=="closed")}]')
  echo "$rows" | "$jq" -c '{goal:7,of:length,name:"batch",state:"open",stuck:[],under_way:map(select(.finished|not)|del(.finished)),done:map(select(.finished)|del(.at))}' > "$db.goal"
  echo "$rows" | "$jq" -c --arg c "c$1" '{changes:([{kind:"goal",data:{goal:7}}]+map(.issue|split("#")|{kind:"issue",checkout:.[0],number:(.[1]|tonumber)})),cursor:$c}' > "$db.events"
}
passes() {
  for quarter in 0 1 2 3; do
    clock $((1000000 + $1 * 86400000 + quarter * 900000))
    once
    if [ "$got" = delivered ]; then answer "$2"; once; fi
  done
}
echo 1.0.0 > "$db.tool-version"
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
shows 0 working working
here mt mandate create self --key open --words "Batch the reads" --outcome "The batch is faster" \
  --scope Samples --criterion "The batch is faster" --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source goal:7 --revision 1 > /dev/null
mt briefing tick > /dev/null
app=closed
[ "$case" != unrelated ] || app=working
if [ "$case" = predating ]; then shows 1 closed working; mt briefing tick > /dev/null; fi
once
answer "$(said "batched the reads" | "$jq" -c '.+{check:1,validation:"measurement",reference:"app bench",before:"2.0",after:"1.4",timing:"work",quality:"equal",unchanged:false}')"
once
passes 1 "$(said "nothing new")"
if [ "$long" -gt 0 ]; then
  sql "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<$long) INSERT INTO history(id,key,at,request,brief) SELECT 'self','old-'||i,900,'{\"verb\":\"report\",\"fact\":\"nothing new, the check still waits\"}',(SELECT brief FROM history WHERE brief IS NOT NULL ORDER BY seq DESC LIMIT 1) FROM n;
    WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<$long) INSERT INTO landings SELECT 'self','app#'||(i+1000),printf('%040x',i*7919),i,0 FROM n;
    WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<$long) INSERT INTO landings SELECT 'self','far#'||(i+1000),printf('%040x',i*7927+1),2000000+i,0 FROM n;
    UPDATE history SET seq=-seq WHERE key LIKE 'old-%'"
  # A long history grounds a question on its growth, told before.
  passes 2 "$(said "nothing new")"
  passes 3 "$(said "nothing new")"
fi
rm -f "$db.rex-calls" "$db.tracker"
start=$(ms)
if [ "$seen" = staggered ]; then
  clock $((1000000 + 4 * 86400000 - 1000))
  shows 2 "$app" working
  mt briefing tick > /dev/null
fi
shows 3 "$app" closed
passes 4 "$(said "Verified $one")"
sent=$(messages)
for i in 1 2 3; do once; done
restarts=$(($(messages) - sent))
passes 5 "$(said "nothing new")"
passes 6 "$(said "nothing new")"
took=$(($(ms) - start)) sent=$(messages)
echo 1.1.0 > "$db.tool-version"
clock $((1000000 + 10 * 86400000))
once
answer "$(said "nothing new" "installed:tool>1.1.0")"
once
installed=$(($(messages) - sent))
for i in 1 2 3; do once; done
"$jq" -nc --arg place "$place/$total" --arg name "$name" --arg seen "$seen" --arg case "$case" --argjson history "$long" \
  --argjson questions "$(asked .)" --argjson of_app "$(asked 'since then app#1 (96ed321) landed')" --argjson of_others "$(asked "$name#")" \
  --argjson covered "$(sql "SELECT json_group_array(topic) FROM landings WHERE covered>0")" \
  --argjson restarts "$restarts" --argjson installed "$installed" --argjson after "$(($(messages) - sent - installed))" \
  --argjson rex "$(count rex-calls)" --argjson tracker "$(count tracker)" --argjson models "$(count launches)" --argjson ms "$took" \
  '{place:$place,name:$name,seen:$seen,case:$case,history:$history,questions:$questions,of_app_1:$of_app,of_others:$of_others,covered:$covered,restart_messages:$restarts,installation_messages:$installed,messages_after:$after,rex_calls:$rex,tracker_calls:$tracker,models:$models,ms:$ms}'
