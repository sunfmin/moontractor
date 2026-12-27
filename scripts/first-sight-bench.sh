#!/bin/sh
# What a topic read with no action kept wakes (docs/adr/0028), on fixed
# workloads, against the stand-ins: a disposable store, Rex block and Codex
# thread, never a real engine, tracker, owner mandate or setting.
#
#   scripts/first-sight-bench.sh BINARY STANDINS [BEFORE]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# codex and adjacent ../replay fixtures. With BEFORE, a moontractor
# 0.1.20 executable, each store is made and read by BEFORE up to the step
# under test, and BINARY opens it there: an upgraded store. Prints one JSON
# object: each case's messages typed to the origin at the step, at its
# replay and at the installation, whether its evidence kept the topic, the
# tracker, Rex and `tool --version` calls and the wall seconds.
#
# A goal case: a mandate follows goal 7 of the api issue (working, the owner's
# split note on it) and awaits tool 1.2 with 1.1 installed; at 60 s the app issue
# joins the goal as the case has it; at 120 s all is read again (a
# process of its own, as every pass); at 180 s tool 1.2 is installed.
# An issue case: the mandate follows the app issue, which shows a wait on the api issue
# and the owner's note, then changes as the case has it at 120 s. The
# sequence: a goal's quiet new member, then a wait added to it, a routine
# note, the owner's request, the installation.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
before=${3:-$binary}
work=$(mktemp -d "${TMPDIR:-/tmp}/first-sight-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
api="api#2" app="app#1"
on_api="[\"$api\"]" on_cut="[\"$api@cut\"]" on_both="[\"$api\",\"fixes#1\"]"
note="{\"by\":\"owner\",\"text\":\"split from $api: the schema half goes first\",\"at\":1}"
decision='{"by":"worker w1","text":"Decided (worker, for Felix): keep the old cursor format","decided":"D1","at":2}'
routine='{"by":"watch","text":"w1 is on track","at":3}'
word='{"by":"owner","text":"also check the Windows build","at":4}'
wait='"status":"waiting","await":"installed:tool>=1.2"'
waiting='{"fact":"seen","next":"verify once 1.2 is installed",'"$wait"'}'
installed='{"fact":"tool 1.2.0 installed; the replay passes","next":"done","status":"ready","check":1,"validation":"test","reference":"replay","finish":true}'
# A store of its own for case $1, in $db, with its counters.
fresh() {
  db=$work/$1/store.db
  mkdir -p "$work/$1/bin"
  cat > "$work/$1/bin/replay-tracker" <<EOF
#!/bin/sh
echo call >> "$db.fetched"
exec "$standins/../replay/replay-tracker" "\$@"
EOF
  cat > "$work/$1/bin/tool" <<EOF
#!/bin/sh
echo tool >> "$db.tool-calls"
echo "tool \$(cat "$db.tool-version")"
EOF
  chmod +x "$work/$1/bin/replay-tracker" "$work/$1/bin/tool"
  PATH="$work/$1/bin:$standins/../replay:$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC
  export PATH TRIAL TZ MOONTRACTOR_REPLAY=tracker
  unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
  echo block:a > "$db.rex-blocks"
  echo thread-a > "$db.rex-thread.block:a"
  echo 1.1.0 > "$db.tool-version"
  echo ready > "$db.fixes.1.status"
  echo "Outside work" > "$db.fixes.1.title"
  bin=$before
}
mt() { "$bin" --db "$db" "$@"; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" "$@"; }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$((1000000 + $1 * 1000)))"; }
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0; }
last_message() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
# A pass; a turn it delivers is answered with $1 at once, applied by the next.
pass() {
  if [ "$(mt runner once --wait --timeout 15 | jq -r .runner)" = delivered ]; then
    turn=$(last_message | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
    here mt runner answer ship --turn "$turn" --report "$1" > /dev/null
    mt runner once --wait --timeout 15 > /dev/null
  fi
}
# Event $1: goal 7's members, each `issue:group`.
goal() {
  n=$1
  shift
  members=$(for m in "$@"; do
    case ${m#*:} in
      (under_way) printf '{"group":"under_way","row":{"issue":"%s","at":"working"}}\n' "${m%%:*}" ;;
      (done) printf '{"group":"done","row":{"issue":"%s","finished":false}}\n' "${m%%:*}" ;;
      (*) printf '{"group":"%s","row":{"issue":"%s","why":"declared"}}\n' "${m#*:}" "${m%%:*}" ;;
    esac
  done | jq -sc .)
  jq -nc --argjson m "$members" --argjson stuck "${stuck:-[]}" \
    '{goal: 7, of: ($m | length), name: "migration", state: "open", stuck: $stuck}
     + ($m | group_by(.group) | map({key: .[0].group, value: map(.row)}) | from_entries)' > "$db.goal"
  printf '{"changes":[{"kind":"goal","data":{"goal":7}},{"kind":"issue","checkout":"app","number":1},{"kind":"issue","checkout":"api","number":2}],"cursor":"e%s"}' "$n" > "$db.events"
}
# App#1: status $1, comments $2, unmet waits $3 (a JSON array of names), reason $4.
app() {
  jq -nc --arg s "$1" --argjson c "$2" --argjson w "$3" --argjson r "${4:-null}" \
    '{checkout: "app", number: 1, status: $s, reason: $r, comments: $c,
      waits: ($w | map({on: ., why: "declared", met: null}))}' > "$db.issue"
}
api() { printf '{"checkout":"api","number":2,"status":"working","reason":null,"comments":[%s],"waits":[]}' "$note" > "$db.api"; }
# A mandate made in block:a's conversation, following $1, waiting for tool 1.2.
mandate() {
  here mt mandate create ship --key open --words Review --outcome "Release verified" --scope Samples \
    --criterion "tool 1.2 passes the replay" --next Start > /dev/null
  clock 0
  mt runner enable ship > /dev/null
  mt briefing follow ship --source "$1" --revision 1 > /dev/null
  mt briefing tick > /dev/null
  pass "$waiting"
}
# The case's messages at the step (from $m0), at the replay and at the installation.
finish() {
  at_step=$(($(messages) - m0))
  clock 120
  mt briefing tick > /dev/null
  pass "$waiting"
  replay=$(($(messages) - m0 - at_step))
  kept=$(mt briefing show ship | grep -c "$app" || true)
  echo 1.2.0 > "$db.tool-version"
  clock 180
  m1=$(messages)
  pass "$installed"
  install=$(($(messages) - m1))
  printf '{"case":"%s","at_step":%s,"replay":%s,"install":%s,"evidence_kept":%s}\n' "$1" "$at_step" "$replay" "$install" "$([ "$kept" -gt 0 ] && echo true || echo false)"
}
# Store $1, its mandate following goal 7 of the api issue alone, opened
# by BINARY from here on.
goal_store() {
  fresh "$1"
  api
  app ready '[]' '[]'
  goal 0 "$api:under_way"
  mandate goal:7
  bin=$binary
  m0=$(messages)
}
# Goal case $1: the app issue joins in group $2 with status $3, comments $4, waits $5.
goal_case() {
  goal_store "$1"
  clock 60
  app "$3" "$4" "$5" "$([ "$3" = closed ] && echo '"superseded"' || echo null)"
  goal 1 "$api:under_way" "$app:$2"
  pass "$waiting"
  stuck=
  finish "$1"
}
# Issue case $1: the app issue then shows comments $2 and waits $3.
issue_case() {
  fresh "$1"
  app ready '[]' '[]'
  mandate "$app"
  clock 60
  app working "[$note]" "$on_api"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"i1"}' > "$db.events"
  pass "$waiting"
  bin=$binary
  m0=$(messages)
  clock 90
  app working "$2" "$3"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"i2"}' > "$db.events"
  pass "$waiting"
  finish "$1"
}
start=$(date +%s)
results=$(
  goal_case plain waiting ready '[]' '[]'
  goal_case member_wait waiting ready '[]' "$on_api"
  goal_case member_cut waiting ready '[]' "$on_cut"
  goal_case known_note waiting ready "[$note]" '[]'
  goal_case wait_and_note waiting ready "[$note]" "$on_api"
  goal_case outside_wait waiting ready '[]' '["fixes#1"]'
  goal_case unheard_word waiting ready "[$note,$word]" "$on_api"
  goal_case ask asks waiting_for_human "[$note]" "$on_api"
  stuck="[{\"issue\":\"$app\",\"why\":\"waits for a cut app does not make\"}]" goal_case stuck waiting ready "[$note]" "$on_api"
  goal_case closed_unfinished done closed "[$note]" '[]'
  issue_case decision_beside_wait "[$note,$decision]" "$on_api"
  issue_case wait_met_beside_note "[$note]" '[]'
  issue_case new_wait "[$note]" "$on_both"
  issue_case new_word "[$note,$word]" "$on_api"
)
# The sequence, across restarts: every pass a process of its own.
goal_store sequence
step() {
  clock "$1"
  app ready "$2" "$3"
  goal "$1" "$api:under_way" "$app:waiting"
  m=$(messages)
  pass "$waiting"
  seq="$seq $4:$(($(messages) - m))"
}
seq=
step 60 "[$note]" "$on_api" member
step 120 "[$note]" "$on_both" new_wait
step 180 "[$note,$routine]" "$on_both" routine
step 240 "[$note,$routine,$word]" "$on_both" word
clock 300
mt briefing tick > /dev/null
m=$(messages)
pass "$waiting"
seq="$seq replay:$(($(messages) - m))"
echo 1.2.0 > "$db.tool-version"
clock 360
m=$(messages)
pass "$installed"
seq="$seq install:$(($(messages) - m))"
end=$(date +%s)
count() { cat "$work"/*/store.db."$1" 2>/dev/null | wc -l | tr -d ' '; }
jq -n \
  --argjson cases "$(printf '%s\n' "$results" | jq -s .)" \
  --arg sequence "${seq# }" \
  --argjson tracker_calls "$(count fetched)" \
  --argjson rex_calls "$(count rex-calls)" \
  --argjson tool_calls "$(count tool-calls)" \
  --argjson seconds "$((end - start))" \
  '{cases: $cases, sequence: $sequence, tracker_calls: $tracker_calls, rex_calls: $rex_calls, tool_calls: $tool_calls, wall_seconds: $seconds}'
