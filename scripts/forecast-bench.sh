#!/bin/sh
# What a history's projected year does to the last checks of a mandate's
# landings (docs/adr/0074), against the stand-ins: a disposable store, Rex
# block, Codex thread and tracker, never a real engine, tracker or mandate.
#
#   scripts/forecast-bench.sh BINARY STANDINS BYTES SPAN [ROWS [LANDED [TOLD]]]
#
# LANDED relevant issues (default 21, or 0) land after a measured
# optimization; each reconsideration is answered naming the three it shows,
# until three are left. Then the history is made ROWS rows (default 10), or
# as many as the answers left if more, of BYTES UTF-8 bytes over SPAN
# seconds, and the growth band 2^TOLD told, when given. Passes, each a
# process, 0, 1, 6, 12, 18, 24 and 48 simulated hours after, where the
# pace of 6 hours can act, three more at the same time, then the tool awaited is installed. Prints one JSON object: the batches
# before; the messages after, each its kind, the simulated hours from the
# last answer it was due and was delivered at, the year's MB it says and the
# issues it names; BINARY's calls since, and the wall ms, apart from
# simulated time.
set -eu
binary=$1 standins=$(cd "$2" && pwd) bytes=$3 span=$4 rows=${5:-10} landed=${6:-21} told=${7:-}
work=$(mktemp -d "${TMPDIR:-/tmp}/forecast-bench.XXXXXX")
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
clock() { now=$1; sql "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || true; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
once() { got=$(mt runner once --wait --timeout 30 | "$jq" -r .runner); }
answer() { here mt runner answer self --turn "$(turn)" --report "$1" > /dev/null; }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
ms() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
said() { "$jq" -nc --arg f "$1" '{fact:$f,next:"run the check once it can",status:"waiting",unchanged:true,await:"installed:tool>1.0.0"}'; }
# The issues the last message's reconsideration names, none for another.
named() { last | sed -n 's/.*since then \(.*\) landed and no report.*/\1/p' | grep -o 'fixes#[0-9]*' | tr '\n' ' ' || true; }
# Event $1: every issue is $2, working or closed.
shows() {
  numbers=$("$jq" -nc --argjson n "$landed" '[range(100;100+$n)]')
  for i in $(echo "$numbers" | "$jq" '.[]'); do
    echo Work > "$db.fixes.$i.title"
    echo "$2" > "$db.fixes.$i.status"
    [ "$2" = working ] || printf 'landed as %s%s' "$i" abcd333333333333333333333333333333333 > "$db.fixes.$i.reason"
  done
  echo "$numbers" | "$jq" -c --arg s "$2" 'map({issue:"fixes#\(.)"}) as $all|{goal:7,of:length,name:"batch",state:"open",stuck:[],under_way:(if $s=="closed" then [] else $all|map(.+{at:"working"}) end),done:(if $s=="closed" then $all|map(.+{finished:true}) else [] end)}' > "$db.goal"
  echo "$numbers" | "$jq" -c --arg c "c$1" '{changes:([{kind:"goal",data:{goal:7}}]+map({kind:"issue",checkout:"fixes",number:.})),cursor:$c}' > "$db.events"
}
hour=3600000 start=$(ms)
echo 1.0.0 > "$db.tool-version"
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
shows 0 working
mt mandate list > /dev/null
clock 9000000000
here mt mandate create self --key open --words "Batch the reads" --outcome "The batch is faster" \
  --scope Samples --criterion "The batch is faster" --next Start --mode ongoing > /dev/null
mt runner enable self > /dev/null
mt briefing follow self --source goal:7 --revision 1 > /dev/null
mt briefing tick > /dev/null
once
answer "$(said "batched the reads" | "$jq" -c '.+{check:1,validation:"measurement",reference:"fixes bench",before:"2.0",after:"1.4",timing:"work",quality:"equal",unchanged:false}')"
once
# Its history is old from the start: no projection of a short one is asked.
sql "UPDATE history SET at=at-$span WHERE seq=(SELECT MIN(seq) FROM history)"
clock $((now + hour))
[ "$landed" = 0 ] || shows 1 closed
batches=0 left=$landed other=0
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
  [ "$left" -gt 3 ] || [ "$landed" = 0 ] || break
  once
  if [ "$got" = delivered ]; then
    names=$(named)
    if [ -n "$names" ]; then batches=$((batches + 1)) left=$((left - $(echo "$names" | wc -w))); else other=$((other + 1)); fi
    answer "$(said "Verified ${names:-nothing new}")"
    once
  fi
  [ "$left" -gt 3 ] || [ "$landed" = 0 ] || break
  clock $((now + 6 * hour))
done
# The history as asked for: none of it older than SPAN, its first row padded
# to the byte.
have=$(sql "SELECT COUNT(*) FROM history")
while [ "$have" -lt "$rows" ]; do
  have=$((have + 1))
  sql "INSERT INTO history(id,key,at,request) VALUES('self','filler-$have',$((now / 1000)),'{\"verb\":\"report\",\"fact\":\"中😀é\"}')"
done
sql "UPDATE history SET request=json_set(request,'$.pad','中😀é') WHERE seq=(SELECT MIN(seq) FROM history);
  UPDATE history SET at=max(at,(SELECT MAX(at) FROM history)-$span)"
sum="SELECT SUM(octet_length(request)+COALESCE(octet_length(brief),0)) FROM history"
short=$((bytes - $(sql "$sum")))
[ "$short" -ge 0 ] || { echo "the answers alone hold $((bytes - short)) bytes, past $bytes" >&2; exit 1; }
sql "UPDATE history SET request=request||printf('%*s',$short,''),at=(SELECT MAX(at) FROM history)-$span WHERE seq=(SELECT MIN(seq) FROM history);
  UPDATE enrollment SET due=NULL,hold=0,chosen=NULL,looked=NULL,wake_kind=NULL,wake_ref=NULL,why='the agent awaits '||awaits WHERE wake_kind='chosen'"
[ -z "$told" ] || sql "INSERT INTO backlog(id,source,question,why,problem,evidence,terms,value,cost,state,seen,told,turn) VALUES('self','runner','q','','runner:growth','2^$told bytes a year','',1,1,'tried',0,0,1)"
shape=$(sql "SELECT json_object('rows',COUNT(*),'bytes',($sum),'seconds',MAX(at)-MIN(at)) FROM history")
rm -f "$db.rex-calls" "$db.tracker"
from=$now sent=$(messages) after=
for h in 0 1 6 12 18 24 48; do
  clock $((from + h * hour))
  due=$(sql "SELECT COALESCE(due,'null') FROM enrollment")
  once
  [ "$got" = delivered ] || continue
  names=$(named)
  case "$(last)" in
    *'Its last optimization took'*) kind=reconsideration ;;
    *'at that rate a year holds'*) kind=growth ;;
    *) kind=other ;;
  esac
  mb=$(last | sed -n 's/.*a year holds about \([0-9]*\) MB.*/\1/p')
  after="$after$("$jq" -nc --arg k "$kind" --arg n "$names" --arg mb "$mb" --argjson due "$due" --argjson from "$from" --argjson h "$h" \
    '{kind:$k,due_h:(if $due==null then null else ($due-$from)/3600000 end),delivered_h:$h}+(if $mb=="" then {} else {mb:($mb|tonumber)} end)+(if $n=="" then {} else {names:($n|split(" ")|map(select(.!="")))} end)')"
  answer "$(said "Verified ${names:-nothing new}")"
  once
done
two_days=$(messages)
for i in 1 2 3; do once; done
restarts=$(($(messages) - two_days))
rex=$(count rex-calls) tracker=$(count tracker) at_install=$(messages)
echo 1.1.0 > "$db.tool-version"
clock $((now + hour))
once
last | grep -q 'tool' && about_tool=true || about_tool=false
answer "$(said "nothing new" | sed 's/1\.0\.0/1.1.0/')"
once
installed=$(($(messages) - at_install))
for i in 1 2 3; do once; done
printf '%s' "$after" | "$jq" -sc --argjson history "$shape" --argjson landed "$landed" --arg told "$told" --argjson batches "$batches" --argjson other "$other" \
  --argjson open "$(sql "SELECT COUNT(*) FROM landings WHERE covered=0")" --argjson sent "$((two_days - sent))" --argjson restarts "$restarts" \
  --argjson installed "$installed" --argjson about "$about_tool" --argjson replayed "$(($(messages) - at_install - installed))" \
  --argjson rex "$rex" --argjson tracker "$tracker" --argjson proposals "$(sql "SELECT COUNT(*) FROM actions WHERE status='planned'")" --argjson models "$(count launches)" --argjson ms "$(($(ms) - start))" \
  '{history:$history,landed:$landed,told_band:$told,batches_before:$batches,other_before:$other,after:.,messages_after:$sent,landings_left_open:$open,restart_messages:$restarts,installation_messages:$installed,installation_named:$about,messages_after_installation:$replayed,rex_calls:$rex,tracker_calls:$tracker,proposals:$proposals,models:$models,wall_ms:$ms}'
