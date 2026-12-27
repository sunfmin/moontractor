#!/bin/sh
# A landing a report verified by seven digits, and another commit sharing
# them that lands beside that report, taken across an upgrade
# (docs/adr/0054), against the stand-ins: a disposable store, Rex block,
# Codex thread and tracker, never a real engine, tracker or mandate.
#
#   scripts/coverage-bench.sh OLD NEW STANDINS REPORT LANDING [VIA [SAYS [SECOND [THEN]]]]
#
# OLD, NEW and VIA are moontractor executables: OLD keeps the store, each of
# VIA (split at commas, `-` for none) opens and judges it before NEW does. At a whole second of
# day 4 the first issue lands; its question is answered SAYS (default "Verified
# abcdef1") by a turn applied REPORT ms later, by hand (no turn) when REPORT
# ends in `m`; the second lands LANDING ms after that second, after the report
# when the two are equal. SECOND is the second issue and its commit's first
# eight digits (default "fixes 2 abcdef14"; "app 1 123456ab" is another
# checkout's of the first one's number, docs/adr/0062). THEN, "MS:TEXT", is a
# later turn's report of it, applied MS after that second. At day 7 the third lands under NEW; at day 8 the tool
# awaited is installed. Prints one JSON object: what each question NEW told
# listed, the messages it typed for the installation and for the passes after
# it, whether history stayed as it was, and NEW's calls and wall time.
set -eu
old=$1 new=$2 standins=$(cd "$3" && pwd) report=${4%m} landing=$5
via=${6:--} says=${7:-Verified abcdef1} second_as=${8:-fixes 2 abcdef14} then=${9:-}
manual=; [ "$4" = "$report" ] || manual=1
work=$(mktemp -d "${TMPDIR:-/tmp}/coverage-bench.XXXXXX")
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
# The issues of goal 7 at event $1, the first $2 of them landed.
issues() {
  i=0
  rows='[]'
  for landed in "fixes 1 abcdef12" "$second_as" "fixes 3 96ed321c"; do
    i=$((i + 1))
    digits=${landed##* } number=${landed% *} status=working reason=
    checkout=${number% *} number=${number#* }
    [ "$i" -gt "$2" ] || { status=closed; reason="landed as ${digits}33333333333333333333333333333333"; }
    if [ "$checkout" = app ]; then
      jq -nc --arg s "$status" --arg r "$reason" '{checkout:"app",number:1,status:$s,reason:(if $r=="" then null else $r end),comments:[],waits:[]}' > "$db.issue"
    else
      f=$db.fixes.$number
      echo "Work $i" > "$f.title"
      echo "$status" > "$f.status"
      [ -z "$reason" ] || printf '%s' "$reason" > "$f.reason"
    fi
    rows=$(jq -nc --argjson rows "$rows" --arg i "$checkout#$number" --argjson f "$([ "$status" = closed ] && echo true || echo false)" '$rows+[{issue:$i,at:"working",finished:$f}]')
  done
  jq -nc --argjson rows "$rows" '$rows
    | {goal:7,of:3,name:"batch",state:"open",stuck:[],under_way:map(select(.finished|not)|del(.finished)),done:map(select(.finished)|del(.at))}' > "$db.goal"
  jq -nc --arg c "c$1" --argjson rows "$rows" '{changes:([{kind:"goal",data:{goal:7}}]+($rows|map(.issue|split("#")|{kind:"issue",checkout:.[0],number:(.[1]|tonumber)}))),cursor:$c}' > "$db.events"
}
said() { jq -nc --arg f "$1" --arg a "${2:-installed:tool>1.0.0}" '{fact:$f,next:"run the check once it can",status:"waiting",unchanged:true,await:$a}'; }
# Hourly passes from $1 for three hours, each question answered $2 and what
# it listed kept.
asked='[]'
passes() {
  at=$1
  while [ "$at" -le $(($1 + 3 * 3600000)) ]; do
    clock "$at"
    once
    if [ "$got" = delivered ]; then
      asked=$(last | grep -o 'since then .* landed' | head -1 | grep -oE '(fixes|app)#[0-9]' | jq -Rnc --argjson a "$asked" '$a+[[inputs]]')
      answer "$2"
      once
    fi
    at=$((at + 3600000))
  done
}
echo 1.0.0 > "$db.tool-version"
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
issues 0 0
here mt mandate create self --key open --words "Batch the reads" --outcome "The batch is faster" \
  --scope Samples --criterion "The batch is faster" --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source goal:7 --revision 1 > /dev/null
mt briefing tick > /dev/null
once
answer "$(said "batched the reads" | jq -c '.+{check:1,validation:"measurement",reference:"app fixes bench",before:"2.0",after:"1.4",timing:"work",quality:"equal",unchanged:false}')"
once
passes 4600000 "$(said "nothing new")"
second=$((1000000 + 4 * 86400000))
clock "$second"
issues 1 1
once
[ "$got" = delivered ] || { echo "fixes#1 was not asked about: $got" >&2; exit 1; }
reported() {
  clock $((second + report))
  if [ -n "$manual" ]; then
    answer "$(said "nothing new")"
    once
    mt mandate report self --key by-hand --revision "$(sql "SELECT json_extract(brief,'\$.revision') FROM history WHERE brief IS NOT NULL ORDER BY seq DESC LIMIT 1")" \
      --fact "$says" --next "run the check once it can" --status waiting > /dev/null
  else
    # Awaiting what it follows, the next landing wakes THEN's turn at once.
    if [ -n "$then" ]; then answer "$(said "$says" linked)"; else answer "$(said "$says")"; fi
    once
  fi
}
[ "$landing" -lt "$report" ] || reported
clock $((second + landing))
issues 2 2
mt briefing tick > /dev/null
[ "$landing" -ge "$report" ] || reported
if [ -n "$then" ]; then
  once
  [ "$got" = delivered ] || { echo "no turn for $then: $got" >&2; exit 1; }
  clock $((second + ${then%%:*}))
  answer "$(said "${then#*:}")"
  once
fi
ended=$(sql "SELECT json_group_array(ended-$second) FROM attempts WHERE ended BETWEEN $second AND $second+2000")
kept=$(sql "SELECT json_group_array(covered) FROM landings ORDER BY topic")
judged=$(jq -nc --argjson c "$kept" '[$c]')
passed=0
for binary in $([ "$via" = - ] || echo "$via" | tr , ' '); do
  passed=$((passed + 5 * 60000))
  clock $((second + passed))
  once
  judged=$(jq -nc --argjson j "$judged" --argjson c "$(sql "SELECT json_group_array(covered) FROM landings ORDER BY topic")" '$j+[$c]')
done
history=$(sql "SELECT * FROM history ORDER BY seq")
newest=$(sql "SELECT MAX(seq) FROM history")
binary=$new
asked='[]'
rm -f "$db.rex-calls" "$db.tracker"
start=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
passes $((second + 86400000)) "$(said "nothing new")"
issues 3 3
passes $((second + 3 * 86400000)) "$(said "nothing new")"
before=$(messages)
echo 1.1.0 > "$db.tool-version"
clock $((second + 4 * 86400000))
once
answer "$(said "nothing new" "installed:tool>1.1.0")"
once
installed=$(($(messages) - before))
for i in 1 2 3; do once; done
after=$(($(messages) - before - installed))
end=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
same=false
[ "$(sql "SELECT * FROM history WHERE seq<=$newest ORDER BY seq")" = "$history" ] && same=true
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
jq -nc --argjson ended "$ended" --argjson judged "$judged" --argjson asked "$asked" \
  --argjson covered "$(sql "SELECT json_group_array(covered) FROM landings ORDER BY topic")" \
  --argjson installed "$installed" --argjson after "$after" --argjson same "$same" \
  --argjson rex "$(count rex-calls)" --argjson tracker "$(count tracker)" \
  --argjson models "$(count launches)" --argjson ms "$((end - start))" \
  '{ended_ms: $ended, covered_before_new: $judged, covered: $covered, asked: $asked, installation_messages: $installed, messages_after_restarts: $after, history_kept: $same, rex_calls: $rex, tracker_calls: $tracker, models: $models, wall_ms: $ms}'
