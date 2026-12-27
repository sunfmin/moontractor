#!/bin/sh
# What a tracker read in part costs a reconsideration not typed yet
# (docs/adr/0064), against the stand-ins: a disposable store, Rex block,
# Codex thread and tracker, never a real engine, tracker or mandate.
#
#   scripts/unread-bench.sh BINARY STANDINS CASE [ANSWER]
#
# The followed goal holds two issues of the stand-in checkout. At day 4 the first lands. CASE says
# when `goal show` starts failing: before the question is chosen, or after,
# the busy block having put it off 5 min. Both have landed when it answers
# again, 10 min after the landing. A pass a minute, each a process, for 20
# simulated minutes, then each half hour to 15 h, past the slowest pace. A
# question's answer confirms the changes it names (ANSWER confirmed, the
# default) or names nothing (silent). Prints one
# JSON object: the questions, the changes each names, the second of the
# first, the turns, BINARY's calls, models and ms since the landing.
set -eu
binary=$1 standins=$(cd "$2" && pwd) case=$3 says=${4:-confirmed}
work=$(mktemp -d "${TMPDIR:-/tmp}/unread-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
jq=$(command -v jq)
export PATH="$standins/../replay:$standins:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC HOME="$db.home"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
once() { got=$(mt runner once --wait --timeout 30 | "$jq" -r .runner); }
answer() { here mt runner answer self --turn "$(turn)" --report "$1" > /dev/null; }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
ms() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
quiet='{"fact":"nothing new","next":"run the check once it can","status":"waiting","unchanged":true,"await":"installed:tool>1.0.0"}'
# Event $1: the issues numbered $2 are closed, the others under way.
shows() {
  rows='[]'
  for i in 100 101; do
    f=$db.fixes.$i status=working
    echo Work > "$f.title"
    case " $2 " in *" $i "*) status=closed; echo "landed as ${i}abcd333333333333333333333333333333333" > "$f.reason" ;; esac
    echo "$status" > "$f.status"
    rows=$(echo "$rows" | "$jq" -c --argjson n "$i" --arg s "$status" '.+[{n:$n,s:$s}]')
  done
  echo "$rows" | "$jq" -c '{goal:7,of:length,name:"batch",state:"open",stuck:[],under_way:map(select(.s!="closed")|{issue:"fixes#\(.n)",at:"working"}),done:map(select(.s=="closed")|{issue:"fixes#\(.n)",finished:true})}' > "$db.goal"
  echo "$rows" | "$jq" -c --arg c "c$1" '{changes:([{kind:"goal",data:{goal:7}}]+map({kind:"issue",checkout:"fixes",number:.n})),cursor:$c}' > "$db.events"
}
pass() {
  once
  [ "$got" = delivered ] || return 0
  if last | grep -q 'Its last optimization took'; then
    named=$(last | grep -o 'fixes#[0-9]* (' | tr -d ' (' | sort -u | paste -sd' ' -)
    echo "$1 $named" >> "$work/asked"
    [ "$says" = confirmed ] || named=nothing
    answer "$(echo "$quiet" | "$jq" -c --arg f "verified $named" '.fact=$f')"
  else
    answer "$quiet"
  fi
  once
}
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
shows 0 ""
here mt mandate create self --key open --words "Batch the reads" --outcome "The batch is faster" \
  --scope Samples --criterion "The batch is faster" --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source goal:7 --revision 1 > /dev/null
mt briefing tick > /dev/null
once
answer "$(echo "$quiet" | "$jq" -c '.+{fact:"batched the reads",check:1,validation:"measurement",reference:"fixes bench",before:"2.0",after:"1.4",timing:"work",quality:"equal",unchanged:false}')"
once
# Its ordinary questions are told first.
for quarter in 1 2 3 4 5 6 7 8; do clock $((1000000 + quarter * 900000)); pass 0; done
rm -f "$db.rex-calls" "$db.tracker" "$work/asked"
sent=$(grep -c '^-- queued --$' "$db.queued.thread-a")
day=$((1000000 + 4 * 86400000))
start=$(ms)
clock "$day"
shows 1 100
if [ "$case" = before ]; then
  mt briefing tick > /dev/null
else
  echo working > "$db.rex-state.block:a"
  once
  echo idle > "$db.rex-state.block:a"
fi
rm "$db.goal"
minute=1
while [ "$minute" -le 900 ]; do
  [ "$minute" != 10 ] || shows 2 "100 101"
  clock $((day + minute * 60000))
  pass $((minute * 60))
  if [ "$minute" -lt 20 ]; then minute=$((minute + 1)); else minute=$((minute + 30)); fi
done
took=$(($(ms) - start))
"$jq" -Rn -c --arg case "$case" --arg says "$says" --argjson ms "$took" \
  --argjson turns "$(($(grep -c '^-- queued --$' "$db.queued.thread-a") - sent))" \
  --argjson rex "$(count rex-calls)" --argjson tracker "$(count tracker)" --argjson models "$(count launches)" \
  '[inputs] as $asked|{case:$case,answer:$says,questions:($asked|length),asked:$asked,turns:$turns,rex_calls:$rex,tracker_calls:$tracker,models:$models,ms:$ms}' < "$work/asked"
