#!/bin/sh
# Architecture leads on their way to the origin (docs/adr/0071), on one fixed
# workload, against the stand-ins: a disposable store, Rex block and Codex
# thread, never a real engine, tracker, owner mandate or setting.
#
#   scripts/architecture-bench.sh BINARY STANDINS CASE
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. The first
# report leaves one lead of kind architecture about an export's rounding
# rule. CASE: step (ordinary; that report's ready next step works on its
# problem), idle (ordinary; it waits for a tool), high (as idle, of high
# benefit), busy (as high, the block at other work until 5:00), repeat (as
# high, and every later answer gives the lead again, its evidence reworded),
# fresh (as high, and the answer to it gives new evidence once), bare (as
# high, with no evidence and no check), mixed (as high, beside an ordinary
# question of another kind) or none (no lead at all).
#
# The workload, on a simulated clock of 12 hours, a pass every 10 minutes,
# each a process of its own, so every one is a restart: an ongoing mandate,
# evidence-only so that nothing else is asked, waits for the tool past 1.0.0,
# installed at 9:00 while its block is free. Prints one JSON object: messages
# typed; those that name the rule; which message first asked the other
# question and which first named the rule alone; how often the tool's arrival
# was told; models the runner itself started; Rex and tracker calls and the
# tool's version probes; and the passes' wall and CPU milliseconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
work=$(mktemp -d "${TMPDIR:-/tmp}/architecture-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
printf '#!/bin/sh\necho x >> "$TRIAL.probes"\necho "tool $(cat "$TRIAL.tool-version")"\n' > "$work/bin/tool"
# The tracker stand-in, each of its calls counted.
printf '#!/bin/sh\necho x >> "$TRIAL.tracker-calls"\nexec "%s/factorium" "$@"\n' "$standins" > "$work/bin/factorium"
chmod +x "$work/bin/tool" "$work/bin/factorium"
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
# Which message first matches $1, or null.
first() { awk -v p="$1" 'BEGIN{RS="\n?-- queued --\n"} $0 ~ p && !f {f=NR} END{print f ? f : "null"}' "$db.queued.thread-a"; }
lead=$(jq -nc --arg case "$case" '
  {question:"give the export rounding rule one home",kind:"architecture",problem:"rounding rule",
   why:"a new currency is three edits",value:(if $case=="step" or $case=="idle" then "ordinary" else "high" end),cost:"low"}
  + (if $case=="bare" then {} else
     {evidence:"csv, json and pdf each round half up; adding JPY edits all three",verify:"add a currency in one place"} end)')
other='{"question":"whether a cold start is slow","value":"ordinary","cost":"high"}'
wait='{"fact":"nothing wasted","next":"verify on the new tool","status":"waiting","unchanged":true,"await":"installed:tool>1.0.0"}'
over='{"fact":"verified on the new tool","next":"watch","status":"waiting","await":"owner"}'
answers=0
report() {
  case $case/$answers in
    none/1) printf '%s' "$wait" ;;
    step/1) jq -nc --argjson l "$lead" '{fact:"JPY totals are off",next:"add JPY to the rounding rule",status:"ready",leads:[$l]}' ;;
    mixed/1) printf '%s' "$wait" | jq -c --argjson l "$lead" --argjson o "$other" '. + {leads:[$l,$o]}' ;;
    */1) printf '%s' "$wait" | jq -c --argjson l "$lead" '. + {leads:[$l]}' ;;
    repeat/*) printf '%s' "$wait" | jq -c --argjson l "$lead" '. + {leads:[$l + {evidence:"adding JPY edits all three: csv, json and pdf each round half up"}]}' ;;
    fresh/2) printf '%s' "$wait" | jq -c --argjson l "$lead" '. + {leads:[$l + {evidence:"invoice 12 was off by one yen in the pdf"}]}' ;;
    *) printf '%s' "$wait" ;;
  esac
}
pass() {
  got=$(mt runner once --wait --timeout 30)
  case $got in *'"delivered"'*) ;; *) return 0 ;; esac
  answers=$((answers + 1))
  here runner answer app --turn "$(printf '%s' "$got" | jq -r .turn)" --report "$(report)" > /dev/null
  mt runner once --wait --timeout 30 > /dev/null
}
here mandate create app --key open --words "Look after the export" --outcome "The export is trusted" \
  --scope export --criterion "People trust the export" --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable app > /dev/null
mt runner explore app --policy evidence > /dev/null
start=$(now)
times > "$work/times.0"
s=0
while [ "$s" -le 43200 ]; do
  clock $((1000000 + s * 1000))
  if [ "$case" = busy ] && [ "$s" -ge 600 ] && [ "$s" -lt 18000 ]; then
    echo working > "$db.rex-state.block:a"
  else
    echo idle > "$db.rex-state.block:a"
  fi
  # Come, the tool is awaited no more: every later answer waits for the owner.
  [ "$s" -lt 32400 ] || { echo 1.1.0 > "$db.tool-version"; wait=$over; }
  pass
  s=$((s + 600))
done
times > "$work/times.1"
end=$(now)
# The children's user and system time, ms: the second line of `times`.
cpu() { sed -n 2p "$1" | tr 'ms' '  ' | awk '{printf "%d", ($1*60+$2+$3*60+$4)*1000}'; }
jq -nc --arg case "$case" --argjson messages "$(told '^-- queued --$')" \
  --argjson rule "$(told 'export rounding rule one home')" \
  --argjson other "$(first 'cold start is slow')" --argjson alone "$(first 'lead you named.*export rounding rule')" \
  --argjson came "$(told 'This host now has tool')" --argjson launches "$(count launches)" \
  --argjson rex "$(count rex-calls)" --argjson tracker "$(count tracker-calls)" --argjson probes "$(count probes)" \
  --argjson ms "$((end - start))" --argjson cpu "$(($(cpu "$work/times.1") - $(cpu "$work/times.0")))" \
  '{case: $case, messages: $messages, naming_the_rule: $rule, other_first_at: $other, rule_alone_first_at: $alone, installation_told: $came, models_started_by_runner: $launches, rex_calls: $rex, tracker_calls: $tracker, probes: $probes, wall_ms: $ms, cpu_ms: $cpu}'
