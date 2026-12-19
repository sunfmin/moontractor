#!/bin/sh
# Before and after of waking on action (docs/adr/0025), on one fixed
# workload, against the stand-ins: a disposable store, a disposable Rex
# block and Codex thread, never a real engine, tracker, owner mandate or
# setting.
#
#   scripts/action-bench.sh BINARY STANDINS
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins (for a binary from before,
# `git show <rev>:tests/standins/<name>` of its revision). Prints one JSON
# object: messages typed to the origin, those during the routine, their
# bytes, factorium, Rex and `tool --version` calls, whether each message
# that should tell something did, the passes' trace, the outcome and the
# wall seconds.
#
# The workload, on a simulated clock, a pass a minute: a mandate made in
# the block's conversation follows the issue; its first turn finds the
# release missing and waits for it (await installed:tool>=1.2). Then the
# issue's routine life, a step a pass: ready, working, a worker's decision
# with the watch's note claiming the release, landing, landed, the watch's
# note that it waits for the cut. Then the owner's new requirement, mixed
# with a routine note: the agent answers it and waits again. Then tool 1.2
# is installed: the agent verifies.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/action-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
# Each factorium and tool call is counted, with the bytes factorium answered:
# those captured, counted under the C locale, and the newline printed after.
cat > "$work/bin/factorium" <<EOF
#!/bin/sh
out=\$("$standins/factorium" "\$@") && code=0 || code=\$?
LC_ALL=C
echo \$((\${#out} + 1)) >> "$db.fetched"
printf '%s\n' "\$out"
exit \$code
EOF
cat > "$work/bin/tool" <<EOF
#!/bin/sh
echo tool >> "$db.tool-calls"
echo "tool \$(cat "$db.tool-version")"
EOF
chmod +x "$work/bin/factorium" "$work/bin/tool"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" "$@"; }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
# the issue: its status, comments (a JSON array) and reason, at event $1.
issue() {
  printf '{"checkout":"app","number":1,"status":"%s","reason":%s,"comments":%s,"waits":[]}' \
    "$2" "${4:-null}" "$3" > "$db.issue"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"c%s"}' "$1" > "$db.events"
}
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0; }
last_message() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
answer() {
  last=$(last_message)
  turn=$(printf '%s' "$last" | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  here mt runner answer ship --turn "$turn" --report "$1" > /dev/null
}
# A pass; a turn it delivers the agent answers with $reply at once, and
# the next pass applies it. What each delivered message says is kept.
trace=
told=
pass() {
  got=$(mt runner once --wait --timeout 15 | jq -r .runner)
  trace="$trace $1:$got"
  if [ "$got" = delivered ]; then
    told="$told
$1 $(last_message | tr '\n' ' ')"
    answer "$reply"
    got=$(mt runner once --wait --timeout 15 | jq -r .runner)
    trace="$trace $1:$got"
  fi
}
start=$(date +%s)
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
echo 1.1.0 > "$db.tool-version"
issue 0 ready '[]'
here mt mandate create ship --key open --words Review --outcome "Release verified" --scope Samples \
  --criterion "tool 1.2 passes the replay" --next Start > /dev/null
clock 1000000
mt runner enable ship > /dev/null
mt briefing follow ship --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
wait='"status":"waiting","await":"installed:tool>=1.2"'
reply='{"fact":"tool 1.1.0 is installed and lacks the fix","next":"verify once 1.2 is installed",'"$wait"'}'
pass 0
reply='{"fact":"nothing new: still waiting for 1.2","next":"verify once 1.2 is installed",'"$wait"',"unchanged":true}'
d='{"by":"worker w1","text":"Decided (worker, for Felix): keep the old cursor format","decided":"D1","at":1}'
w='{"by":"watch","text":"w1 is on track; tool 1.2 is released","at":2}'
c='{"by":"watch","text":"waits for the cut of app","at":3}'
landed='"landed as abc"'
s=60
step() {
  issue "$@"
  clock $((1000000 + s * 1000))
  pass "$s"
  s=$((s + 60))
}
step 1 working '[]'
step 2 working "[$d,$w]"
step 3 landing "[$d,$w]"
step 4 closed "[$d,$w]" "$landed"
step 5 closed "[$d,$w,$c]" "$landed"
routine=$(messages)
o='{"by":"owner","text":"also check the Windows build before you close it","at":4}'
n='{"by":"watch","text":"nothing new","at":5}'
reply='{"fact":"the Windows build is part of the check now","next":"verify on Linux and Windows once 1.2 is installed",'"$wait"'}'
step 6 closed "[$d,$w,$c,$o,$n]" "$landed"
echo 1.2.0 > "$db.tool-version"
clock $((1000000 + s * 1000))
reply='{"fact":"tool 1.2.0 installed; the replay passes on Linux and Windows","next":"done","status":"ready","check":1,"validation":"test","reference":"replay","finish":true}'
pass "$s"
s=$((s + 60))
clock $((1000000 + s * 1000))
pass "$s"
end=$(date +%s)
# ACTION_BENCH_TRANSCRIPT, when set, keeps the messages queued.
[ -z "${ACTION_BENCH_TRANSCRIPT:-}" ] || cp "$db.queued.thread-a" "$ACTION_BENCH_TRANSCRIPT"
sizes=$(LC_ALL=C awk 'BEGIN{RS="\n-- queued --\n"} NF{print length($0)}' "$db.queued.thread-a")
says() { printf '%s\n' "$told" | grep "^$1 " | grep -c "$2" || true; }
outcome=$(mt mandate show ship | jq -c '.mandate | {status, rounds}')
jq -n \
  --argjson messages "$(messages)" \
  --argjson during_routine "$((routine - 1))" \
  --argjson bytes "$(printf '%s\n' "$sizes" | paste -sd+ - | bc)" \
  --argjson factorium_calls "$(wc -l < "$db.fetched" | tr -d ' ')" \
  --argjson fetched_bytes "$(paste -sd+ "$db.fetched" | bc)" \
  --argjson rex_calls "$(wc -l < "$db.rex-calls" | tr -d ' ')" \
  --argjson tool_calls "$(wc -l < "$db.tool-calls" | tr -d ' ')" \
  --argjson requirement_told "$(says 360 'Windows build')" \
  --argjson install_told "$(says 420 '1.2.0')" \
  --argjson stale_in_install "$(says 420 'cursor format')" \
  --argjson outcome "$outcome" \
  --argjson seconds "$((end - start))" \
  --arg trace "${trace# }" \
  '{passes: $trace, messages: $messages, messages_during_routine: $during_routine, message_bytes: $bytes, factorium_calls: $factorium_calls, fetched_bytes: $fetched_bytes, rex_calls: $rex_calls, tool_calls: $tool_calls, requirement_told: $requirement_told, install_told: $install_told, stale_comment_in_install: $stale_in_install, outcome: $outcome, wall_seconds: $seconds}'
