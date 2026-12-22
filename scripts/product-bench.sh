#!/bin/sh
# A need of the people who use a product, among engineering leads that never
# run out (docs/adr/0056), against the stand-ins: a disposable store, two
# Rex blocks and Codex threads, never a real engine, tracker, owner mandate
# or setting.
#
#   scripts/product-bench.sh BINARY STANDINS CASE
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. CASE is
# need (the first report also names a need that came up twice) or none.
#
# The workload, on a simulated clock of 12 hours, a pass every 5 minutes,
# each a process of its own: two unrelated ongoing mandates, enabled with no
# flag. `app` waits for a tool past 1.0.0, installed at 8:00; each of its
# answers finds a new problem and leaves a new engineering lead of high
# benefit. `lib` has its evidence and waits for its owner. Prints one JSON
# object: messages typed to each; of app's, those asking of the need and
# which one was first; how long after the installation its wait was told;
# Rex calls; models the runner itself started; the store's growth; and the
# passes' wall and CPU milliseconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
work=$(mktemp -d "${TMPDIR:-/tmp}/product-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
printf '#!/bin/sh\necho "tool $(cat "$TRIAL.tool-version")"\n' > "$work/bin/tool"
chmod +x "$work/bin/tool"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC HOME="$db.home"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
echo 1.0.0 > "$db.tool-version"
mt() { "$binary" --db "$db" "$@"; }
# In the conversation of mandate $1.
here() { (export REX_BLOCK="block:$1" CODEX_THREAD_ID="thread-$1" CODEX_HOME="$db.codex-home"; shift; "$@"); }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
now() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
size() { echo $(($(stat -f %z "$db") + $(stat -f %z "$db-wal" 2>/dev/null || echo 0))); }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
told() { grep -c "$2" "$db.queued.thread-$1" 2>/dev/null || true; }
need='{"question":"How do people see that handed-off work is still followed?","kind":"product","why":"the owner stops to ask","decides":"what a waiting mandate shows","evidence":"the owner asked twice","times":2,"criterion":1,"value":"ordinary","cost":"medium"}'
n=0
report() {
  if [ "$1" = lib ]; then
    echo '{"fact":"verified","next":"wait for the owner","status":"waiting","await":"owner","check":1,"validation":"test","reference":"lib.log"}'
    return
  fi
  n=$((n + 1))
  jq -nc --argjson n "$n" --argjson need "$([ "$case/$n" = need/1 ] && echo "[$need]" || echo '[]')" \
    '{fact:"module \($n) measured",next:"verify on the new tool",status:"waiting",await:"installed:tool>1.0.0",problem:"internal \($n)",
      leads:([{question:"whether module \($n) rereads cache \($n)",value:"high",cost:"low"}] + $need)}'
}
waited=null
pass() {
  got=$(mt runner once --wait --timeout 30)
  case $got in *'"delivered"'*) ;; *) return 0 ;; esac
  id=$(printf '%s' "$got" | jq -r .id)
  if [ "$waited" = null ] && [ "$(told "$id" 'This host now has tool')" != 0 ]; then
    waited=$(($1 - 28800))
  fi
  # Not in a command substitution, which would lose the count of answers.
  report "$id" > "$work/report"
  here "$id" mt runner answer "$id" --turn "$(printf '%s' "$got" | jq -r .turn)" --report "$(cat "$work/report")" > /dev/null
  mt runner once --wait --timeout 30 > /dev/null
}
for id in app lib; do
  echo "block:$id" >> "$db.rex-blocks"
  echo "thread-$id" > "$db.rex-thread.block:$id"
  here "$id" mt mandate create "$id" --key open --words "Look after $id" --outcome "$id is trusted" \
    --scope "$id" --criterion "People trust $id" --next Start --mode ongoing > /dev/null
  clock 1000000
  mt runner enable "$id" > /dev/null
done
before=$(size)
start=$(now)
times > "$work/times.0"
s=0
while [ "$s" -le 43200 ]; do
  clock $((1000000 + s * 1000))
  [ "$s" -lt 28800 ] || echo 1.1.0 > "$db.tool-version"
  pass "$s"
  s=$((s + 300))
done
times > "$work/times.1"
end=$(now)
# The children's user and system time, ms: the second line of `times`.
cpu() { sed -n 2p "$1" | tr 'ms' '  ' | awk '{printf "%d", ($1*60+$2+$3*60+$4)*1000}'; }
first=$(awk 'BEGIN{RS="\n?-- queued --\n"} /still followed/ && !f {f=NR} END{print f ? f : "null"}' "$db.queued.thread-app")
jq -n --arg case "$case" \
  --argjson app "$(told app '^-- queued --$')" --argjson lib "$(told lib '^-- queued --$')" \
  --argjson need "$(told app 'still followed')" --argjson first "$first" --argjson waited "$waited" \
  --argjson rex "$(count rex-calls)" --argjson launches "$(count launches)" \
  --argjson growth "$(($(size) - before))" --argjson ms "$((end - start))" \
  --argjson cpu "$(($(cpu "$work/times.1") - $(cpu "$work/times.0")))" \
  '{case: $case, simulated_seconds: 43200, messages: {app: $app, lib: $lib}, need_questions: $need, first_need_message: $first, wait_told_after_s: $waited, rex_calls: $rex, models_started_by_runner: $launches, store_growth_bytes: $growth, wall_ms: $ms, cpu_ms: $cpu}'
