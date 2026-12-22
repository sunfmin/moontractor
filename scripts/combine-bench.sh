#!/bin/sh
# Related leads on their way to the origin (docs/adr/0057), on one fixed
# workload, against the stand-ins: a disposable store, Rex block and Codex
# thread, never a real engine, tracker, owner mandate or setting.
#
#   scripts/combine-bench.sh BINARY STANDINS CASE [NAMED]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. The first
# report leaves three leads of ordinary benefit, each a question on evidence
# of its own, all about one problem, which each names when NAMED is yes (the
# default); no leaves the name out, as agents did before. CASE: step (that
# report's ready next step works on the problem), idle (it waits for a tool),
# busy (as idle, the block at other work throughout), part (as idle; the
# first answer to more than one question settles the first alone, and at 6:00
# the owner's word brings new evidence for the last) or apart (as step,
# each lead about a problem of its own, unrelated to the step).
#
# The workload, on a simulated clock of 12 hours, a pass every 10 minutes,
# each a process of its own: an ongoing mandate, evidence-only, waits for the
# tool past 1.0.0, installed at 9:00 while its block is free. Prints one JSON
# object: messages typed; of them, explorations; how many of the three
# questions were ever typed; how often the tool's arrival was told; answers
# (each one turn of the origin's own model); models the runner itself
# started; Rex calls; and the passes' wall and CPU milliseconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
named=${4:-yes}
work=$(mktemp -d "${TMPDIR:-/tmp}/combine-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
printf '#!/bin/sh\necho "tool $(cat "$TRIAL.tool-version")"\n' > "$work/bin/tool"
chmod +x "$work/bin/tool"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC HOME="$db.home"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
echo 1.0.0 > "$db.tool-version"
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
mt() { "$binary" --db "$db" "$@"; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" mt "$@"; }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
now() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
told() { grep -cE "$1" "$db.queued.thread-a" 2>/dev/null || true; }
leads=$(jq -nc --arg case "$case" --arg named "$named" '
  [["whether status reads the whole history","a trace shows 40 MB read","history reads"],
   ["does the config parser run for every plan","a profile shows 312 parses","config parses"],
   ["is the socket reopened between calls","lsof shows 9 sockets a call","socket churn"]]
  | map({question:.[0],why:"people wait for it",evidence:.[1],value:"ordinary",cost:"low"}
    + (if $case=="apart" then {problem:.[2]} elif $named=="yes" then {problem:"slow status"} else {} end))')
wait='{"fact":"nothing wasted","next":"verify on the new tool","status":"waiting","unchanged":true,"await":"installed:tool>1.0.0"}'
over='{"fact":"verified on the new tool","next":"watch","status":"waiting","await":"owner"}'
settled=no
renewed=no
answers=0
# The report of turn $1, at second $2 of the workload.
report() {
  if [ "$answers" = 1 ]; then
    case $case in
      step | apart)
        jq -nc --argjson l "$leads" '{fact:"a status read takes 3.1 s",problem:"slow status",next:"reproduce the slow status on a copy",status:"ready",leads:$l}' ;;
      *) printf '%s' "$wait" | jq -c --argjson l "$leads" '. + {leads:$l}' ;;
    esac
    return
  fi
  if [ "$case" = part ] && [ "$settled" = no ]; then
    settled=yes
    first=$(here runner turn app --turn "$1" | jq '.together.questions[0].number // empty')
    [ -z "$first" ] || {
      printf '%s' "$wait" | jq -c --argjson n "$first" '. + {answered:[{number:$n,fact:"bounded: 0.4 s"}]}'
      return
    }
  fi
  if [ "$case" = part ] && [ "$renewed" = no ] && [ "$2" -ge 21600 ]; then
    renewed=yes
    printf '%s' "$wait" | jq -c --argjson l "$leads" '. + {leads:[$l[2] + {evidence:"a new trace: 900 sockets"}]}'
    return
  fi
  printf '%s\n' "$wait"
}
pass() {
  got=$(mt runner once --wait --timeout 30)
  case $got in *'"delivered"'*) ;; *) return 0 ;; esac
  answers=$((answers + 1))
  turn=$(printf '%s' "$got" | jq -r .turn)
  # Not in a command substitution, which would lose what it settled.
  report "$turn" "$1" > "$work/report"
  here runner answer app --turn "$turn" --report "$(cat "$work/report")" > /dev/null
  mt runner once --wait --timeout 30 > /dev/null
}
here mandate create app --key open --words "Look after app" --outcome "app is trusted" \
  --scope app --criterion "People trust app" --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable app > /dev/null
mt runner explore app --policy evidence > /dev/null
start=$(now)
times > "$work/times.0"
s=0
while [ "$s" -le 43200 ]; do
  clock $((1000000 + s * 1000))
  [ "$s" -lt 600 ] || [ "$case" != busy ] || echo working > "$db.rex-state.block:a"
  # Come, the tool is awaited no more: every later answer waits for the owner.
  [ "$s" -lt 32400 ] || { echo 1.1.0 > "$db.tool-version"; wait=$over; }
  # The owner asks for a look at 6:00: a turn of its own, in every build.
  [ "$case/$s" != part/21600 ] || mt runner explore app > /dev/null
  pass "$s"
  s=$((s + 600))
done
times > "$work/times.1"
end=$(now)
cpu() { sed -n 2p "$1" | tr 'ms' '  ' | awk '{printf "%d", ($1*60+$2+$3*60+$4)*1000}'; }
typed=0
for q in "status reads the whole history" "config parser run for every plan" "socket reopened between calls"; do
  [ "$(told "$q")" = 0 ] || typed=$((typed + 1))
done
jq -nc --arg case "$case" --arg named "$named" --argjson messages "$(told '^-- queued --$')" \
  --argjson explorations "$(told 'Nothing else is ready|lead you named|another direction')" --argjson typed "$typed" \
  --argjson came "$(told 'This host now has tool')" --argjson answers "$answers" \
  --argjson launches "$(count launches)" --argjson rex "$(count rex-calls)" --argjson ms "$((end - start))" \
  --argjson cpu "$(($(cpu "$work/times.1") - $(cpu "$work/times.0")))" \
  '{case: $case, named: $named, messages: $messages, explorations: $explorations, questions_typed: $typed, installation_told: $came, answers: $answers, models_started_by_runner: $launches, rex_calls: $rex, wall_ms: $ms, cpu_ms: $cpu}'
