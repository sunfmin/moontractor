#!/bin/sh
# An answer naming a landing by a number or digits an older landing shares,
# once that one is no more among the newest 20 (docs/adr/0063), against the
# stand-ins: a disposable store, Rex block, Codex thread and tracker, never a
# real engine, tracker or mandate.
#
#   scripts/evicted-bench.sh OLD NEW STANDINS OTHERS SAYS [LATER [FIRST [HISTORY]]]
#
# OLD and NEW are moontractor executables: OLD keeps the store until SAYS is
# answered, NEW after. At day 3 the first of checkout `app` lands, answered
# FIRST (default "Verified" and its name); at day 4 OTHERS issues land; at
# day 6 the first of `fixes` lands as a commit of the eight digits LATER
# (default abcdef24; the other's are abcdef12), answered SAYS. With HISTORY,
# that many reports naming nothing and as many old landings are then in the
# store. NEW is started three times, a third lands at day 9 and the tool
# awaited is installed at day 10. Prints one JSON object: that landing's
# coverage and the landings kept as OLD left them and as NEW did, what the
# question after day 9 lists, the messages of the restarts, the installation
# and after it, whether history stayed, NEW's calls and ms.
set -eu
old=$1 new=$2 standins=$(cd "$3" && pwd) others=$4 says=$5
later=${6:-abcdef24}
one=app#
numbered=fixes#
first=${7:-Verified ${one}1} long=${8:-0}
work=$(mktemp -d "${TMPDIR:-/tmp}/evicted-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/tool" <<'TOOL'
#!/bin/sh
echo "tool $(cat "$TRIAL.tool-version")"
TOOL
chmod +x "$work/bin/tool"
export PATH="$work/bin:$standins/../replay:$standins:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC HOME="$db.home"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
binary=$old
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$1"; }
clock() { sql "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || true; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
once() { got=$(mt runner once --wait --timeout 30 | jq -r .runner); }
answer() { here mt runner answer self --turn "$(turn)" --report "$1" > /dev/null; }
said() { jq -nc --arg f "$1" --arg a "${2:-installed:tool>1.0.0}" '{fact:$f,next:"run the check once it can",status:"waiting",unchanged:true,await:$a}'; }
# Issue $1 is seen landed as the eight digits $2, under way without them.
members=
shows() {
  status=working reason=null
  [ -z "${2:-}" ] || { status=closed; reason="\"landed as ${2}33333333333333333333333333333333\""; }
  if [ "$1" = "${one}1" ]; then
    echo "{\"checkout\":\"app\",\"number\":1,\"status\":\"$status\",\"reason\":$reason,\"comments\":[],\"waits\":[]}" > "$db.issue"
  else
    f=$db.fixes.${1#*#}
    echo "Work" > "$f.title"
    echo "$status" > "$f.status"
    [ "$reason" = null ] || printf '%s' "$reason" | tr -d '"' > "$f.reason"
  fi
  members=$(printf '%s\n' "$members" | grep -v "^$1 " || true; echo "$1 $status")
}
# The goal of every issue shown, as event $1.
goal() {
  rows=$(printf '%s\n' "$members" | jq -Rnc '[inputs|select(.!="")|split(" ")|{issue:.[0],at:"working",finished:(.[1]=="closed")}]')
  echo "$rows" | jq -c '{goal:7,of:length,name:"batch",state:"open",stuck:[],under_way:map(select(.finished|not)|del(.finished)),done:map(select(.finished)|del(.at))}' > "$db.goal"
  echo "$rows" | jq -c --arg c "c$1" '{changes:([{kind:"goal",data:{goal:7}}]+map(.issue|split("#")|{kind:"issue",checkout:.[0],number:(.[1]|tonumber)})),cursor:$c}' > "$db.events"
}
# Passes three hours of day $1, each question answered $2.
asked='[]'
passes() {
  for hour in 0 1 2; do
    clock $((1000000 + $1 * 86400000 + hour * 3600000))
    once
    if [ "$got" = delivered ]; then
      asked=$(last | grep -o 'since then .* landed' | head -1 | grep -oE '(fixes|app)#[0-9]+' | jq -Rnc '[inputs]')
      answer "$2"
      once
    fi
  done
}
kept() { sql "SELECT json_object('covered',(SELECT covered FROM landings WHERE topic='${numbered}1'),'landings',COUNT(*)) FROM landings WHERE topic NOT LIKE 'far%'"; }
ms() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
echo 1.0.0 > "$db.tool-version"
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
for i in "${one}1" "${numbered}1" "${numbered}3" $(seq -f 'fixes#%g' 100 $((99 + others))); do shows "$i"; done
goal 0
here mt mandate create self --key open --words "Batch the reads" --outcome "The batch is faster" \
  --scope Samples --criterion "The batch is faster" --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source goal:7 --revision 1 > /dev/null
mt briefing tick > /dev/null
once
answer "$(said "batched the reads" | jq -c '.+{check:1,validation:"measurement",reference:"app fixes bench",before:"2.0",after:"1.4",timing:"work",quality:"equal",unchanged:false}')"
once
passes 1 "$(said "nothing new")"
shows "${one}1" abcdef12; goal 1; passes 3 "$(said "$first")"
for i in $(seq 100 $((99 + others))); do shows "fixes#$i" "${i}00$i"; done
goal 2; passes 4 "$(said "nothing new")"
shows "${numbered}1" "$later"; goal 3; passes 6 "$(said "$says")"
before=$(kept)
if [ "$long" -gt 0 ]; then
  sql "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<$long) INSERT INTO history(id,key,at,request,brief) SELECT 'self','old-'||i,1000,'{\"verb\":\"report\",\"fact\":\"nothing new, the check still waits\"}',(SELECT brief FROM history WHERE brief IS NOT NULL ORDER BY seq DESC LIMIT 1) FROM n"
  # Only a build that keeps every landing has a long record of them.
  [ "$(sql "SELECT COUNT(*) FROM sqlite_master WHERE name='landings_at'")" = 0 ] ||
    sql "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<$long) INSERT INTO landings SELECT 'self','far#'||(i+1000),printf('%040x',i*7919),i,0 FROM n"
  # The newest row stays the newest: the mandate's state is read from it.
  sql "UPDATE history SET seq=-seq WHERE key LIKE 'old-%'"
fi
history=$(sql "SELECT * FROM history WHERE key NOT LIKE 'old-%' ORDER BY seq")
newest=$(sql "SELECT MAX(seq) FROM history")
binary=$new
rm -f "$db.rex-calls" "$db.tracker"
start=$(ms) sent=$(messages)
for i in 1 2 3; do once; done
restarts=$(($(messages) - sent))
# A long history grounds a question on its growth, told before.
[ "$long" = 0 ] || passes 8 "$(said "nothing new")"
shows "${numbered}3" 96ed321c; goal 4; passes 9 "$(said "nothing new")"
after=$(kept) sent=$(messages)
echo 1.1.0 > "$db.tool-version"
clock $((1000000 + 10 * 86400000))
once
answer "$(said "nothing new" "installed:tool>1.1.0")"
once
installed=$(($(messages) - sent))
for i in 1 2 3; do once; done
same=false
[ "$(sql "SELECT * FROM history WHERE seq<=$newest AND key NOT LIKE 'old-%' ORDER BY seq")" = "$history" ] && same=true
jq -nc --arg says "$says" --argjson others "$others" --argjson old "$before" --argjson new "$after" --argjson asked "$asked" \
  --argjson restarts "$restarts" --argjson installed "$installed" --argjson after "$(($(messages) - sent - installed))" --argjson same "$same" \
  --argjson rex "$(count rex-calls)" --argjson tracker "$(count tracker)" --argjson models "$(count launches)" --argjson ms "$(($(ms) - start))" \
  '{says:$says,others:$others,old:$old,new:$new,asked:$asked,restart_messages:$restarts,installation_messages:$installed,messages_after:$after,history_kept:$same,rex_calls:$rex,tracker_calls:$tracker,models:$models,ms:$ms}'
