#!/bin/sh
# Before and after of keeping linked evidence to whole lines
# (docs/adr/0058), on one fixed workload, against the stand-ins: a
# disposable store, Rex block and Codex thread, never a real engine,
# tracker, owner mandate or setting.
#
#   scripts/room-bench.sh BINARY STANDINS AT [UPGRADED]
#
# BINARY is a moontractor executable; STANDINS the directory of the
# stand-ins; AT where the 3600 characters end in the last line, counted from
# its start; UPGRADED, when given, the executable that takes the store over
# once the room has run out. Prints one JSON object: messages typed, those
# naming the unchanged issue, those telling its change, Rex and tracker
# calls, engines started and wall seconds.
#
# The workload: a mandate follows a goal of an open issue and six finished
# ones. An owner's long comment on the open one moves the last's line across
# the room; three short ones move it back; then the last issue gets an
# owner's comment, and 3 more passes follow. Each pass is its own process.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
at=$3
work=$(mktemp -d "${TMPDIR:-/tmp}/room-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
tripwires=$standins/../tripwires
export PATH="$standins/../replay:$standins:$tripwires:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" "$@"; }
run_of() { printf "%$1s" '' | tr ' ' "$2"; }
said() { printf '{"by":"owner","text":"%s","at":1}' "$1"; }
app() {
  printf '{"checkout":"app","number":1,"status":"working","reason":null,"comments":[%s],"waits":[]}' "$2" > "$db.issue"
  event "$1" app 1
}
event() {
  printf '{"changes":[{"kind":"issue","checkout":"%s","number":%s}],"cursor":"c%s"}' "$2" "$3" "$1" > "$db.events"
}
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || true; }
last_message() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
pass() {
  got=$(mt runner once --wait --timeout 30 | jq -r .runner)
  [ "$got" = delivered ] || return 0
  turn=$(last_message | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  here mt runner answer ship --turn "$turn" --report \
    '{"fact":"the app issue is open","next":"verify once it lands","status":"waiting","await":"linked"}' > /dev/null
  mt runner once --wait --timeout 30 > /dev/null
}
start=$(date +%s)
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
done=
for n in 1 2 3 4 5 6; do
  f=$db.fixes.$n
  echo "Work $n" > "$f.title"
  echo closed > "$f.status"
  echo "landed as bdee9d6" > "$f.reason"
  if [ "$n" = 6 ]; then said '已验收，没有问题'; else said "$(run_of 530 x)"; fi > "$f.comments"
  done="$done${done:+,}{\"issue\":\"fixes#$n\",\"finished\":true}"
done
printf '{"goal":7,"of":7,"name":"migration","state":"open","stuck":[],"under_way":[{"issue":"app#1","at":"working"}],"done":[%s]}' "$done" > "$db.goal"
app 0 ''
here mt mandate create ship --key open --words Review --outcome "Release verified" --scope Samples \
  --criterion "the app issue landed" --next Start > /dev/null
"$(dirname "$0")/enroll.sh" "$binary" "$db" ship
mt briefing follow ship --source goal:7 --revision 1 > /dev/null
mt briefing tick > /dev/null
pass
# 3016 characters precede the last line, and 13 more the comment's text.
long=$(run_of $((3600 - at - 3016 - 13)) y)
app 1 "$(said "$long")"
pass
cut=$(sqlite3 "$db" "SELECT length(evidence) FROM following")
ends=$(sqlite3 "$db" "SELECT substr(evidence,-24) FROM following" | tail -n 1)
[ -z "${4:-}" ] || binary=$4
app 2 "$(said "$long"),$(said a),$(said b),$(said c)"
pass
unchanged=$(grep -c 'fixes#' "$db.queued.thread-a" || true)
printf '\n%s' "$(said 'please reopen')" >> "$db.fixes.6.comments"
event 3 fixes 6
for _ in 1 2 3 4; do pass; done
jq -n \
  --argjson at "$at" --arg ends "$ends" --argjson evidence "$cut" \
  --argjson messages "$(messages)" --argjson false_news "$unchanged" \
  --argjson change_told "$(grep -c 'please reopen' "$db.queued.thread-a" || true)" \
  --argjson rex "$(wc -l < "$db.rex-calls" | tr -d ' ')" \
  --argjson tracker "$(wc -l < "$db.tracker" | tr -d ' ')" \
  --argjson engines "$(cat "$db.reviewers" "$db.launches" 2>/dev/null | wc -l | tr -d ' ')" \
  --argjson seconds "$(($(date +%s) - start))" \
  '$ARGS.named' | jq -c .
