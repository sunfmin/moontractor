#!/bin/sh
# Before and after of quiet wakes and short origin updates (docs/adr/0014),
# on one fixed workload, against the stand-ins: a disposable store, a
# disposable Rex block and Codex thread, never a real engine, tracker,
# owner mandate or setting.
#
#   scripts/quiet-bench.sh BINARY STANDINS
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex, stablehand and factorium stand-ins (for a binary from before,
# `git show <rev>:tests/standins/<name>` of its revision). Prints one JSON
# object: messages typed to the origin and their bytes, the first and the
# largest resumed one, engine starts, factorium calls and the bytes they
# answered, Rex calls, the passes' trace, the outcome and the wall seconds.
#
# The workload, on a simulated clock: a mandate made in the block's
# conversation follows the issue, in the project of a checkout of 30 issues
# (a build from before is granted it). Its
# first turn finds the release missing and waits for it (await
# installed:tool>=1.2, which a binary from before ignores). Then noise:
# passes each minute to 6 min, factorium's review-growth comment, a
# worker's progress note, the echo of a write of ours, status churn
# (working, landing, working) and two days of nothing. Then a real blocker
# (the issue waits on its blocker): the agent asks to file its repair. Then the
# release: tool 1.2 installed and the issue landed; the agent verifies.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/quiet-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
# Each factorium call is counted, with the bytes it answered.
cat > "$work/bin/factorium" <<EOF
#!/bin/sh
out=\$("$standins/factorium" "\$@") && code=0 || code=\$?
printf '%s\n' "\$out" | wc -c | tr -d ' ' >> "$db.fetched"
printf '%s\n' "\$out"
exit \$code
EOF
cat > "$work/bin/stablehand" <<EOF
#!/bin/sh
echo "\$1" >> "$db.procs"
exec "$standins/stablehand" "\$@"
EOF
cat > "$work/bin/tool" <<EOF
#!/bin/sh
echo "tool \$(cat "$db.tool-version")"
EOF
chmod +x "$work/bin/factorium" "$work/bin/stablehand" "$work/bin/tool"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" STABLEHAND_CONFIG_DIR="$db.empty-home" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
one=1 two=2
mt() { "$binary" --db "$db" "$@"; }
grants() { "$binary" runner --help | grep 'runner grant' > /dev/null; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" "$@"; }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
# the issue: its status, comments (a JSON array), waits and reason, at event $1.
issue() {
  printf '{"checkout":"app","number":1,"status":"%s","reason":%s,"comments":%s,"waits":%s}' \
    "$2" "${5:-null}" "$3" "$4" > "$db.issue"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"c%s"}' "$1" > "$db.events"
}
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0; }
# The last message, its turn and, from a binary that names one, its token.
answer() {
  last=$(awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a")
  turn=$(printf '%s' "$last" | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  token=$(printf '%s' "$last" | tr ' ' '\n' | awk 'p{print; exit} $0=="--token"{p=1}')
  if [ -n "$token" ]; then
    here mt runner answer ship --turn "$turn" --token "$token" --report "$1" > /dev/null
  else
    here mt runner answer ship --turn "$turn" --report "$1" > /dev/null
  fi
}
# A pass; a turn it delivers the agent answers with $reply at once, and
# the next pass applies it, as the conversation would.
trace=
pass() {
  got=$(mt runner once --wait --timeout 15 | jq -r .runner)
  trace="$trace $1:$got"
  if [ "$got" = delivered ]; then
    answer "$reply"
    got=$(mt runner once --wait --timeout 15 | jq -r .runner)
    trace="$trace $1:$got"
  fi
}
start=$(date +%s)
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
echo 1.1.0 > "$db.tool-version"
# The origin's directory, this repository, is the checkout `fixes`.
jq -n --arg path "$(git rev-parse --path-format=absolute --git-common-dir | sed 's|/\.git$||')" '[{name:"fixes",path:$path}]' > "$db.checkouts"
i=1
while [ "$i" -le 30 ]; do
  printf 'Earlier work number %s' "$i" > "$db.fixes.$i.title"
  echo closed > "$db.fixes.$i.status"
  echo seeded > "$db.fixes.$i.body"
  i=$((i + 1))
done
issue 0 working '[]' '[]'
here mt mandate create ship --key open --words Review --outcome "Release verified" --scope Samples \
  --criterion "tool 1.2 passes the replay" --next Start > /dev/null
clock 1000000
mt runner enable ship > /dev/null
mt briefing follow ship --source "app#$one" --revision 1 > /dev/null
mt briefing tick > /dev/null
# A build from before needs a grant to file; this one knows the project.
if grants; then mt runner grant ship --checkout fixes --revision 1 > /dev/null; fi
reply='{"fact":"tool 1.1.0 is installed and lacks the fix","next":"verify once 1.2 is installed","status":"waiting","await":"installed:tool>=1.2"}'
pass 0
reply='{"fact":"nothing new: still waiting for 1.2","next":"verify once 1.2 is installed","status":"waiting","await":"installed:tool>=1.2","unchanged":true}'
f='{"by":"factorium","text":"review-growth: 16.2 lines over the allowance","at":1}'
w='{"by":"worker w1","text":"Reproduced; working on it","at":2}'
e='{"by":"owner","text":"Evidence from the moontractor runner, moontractor-action: 1","at":3}'
for s in 60 120 180 240 300 360; do
  clock $((1000000 + s * 1000))
  case $s in
    120) issue 1 working "[$f]" '[]' ;;
    180) issue 2 working "[$f,$w]" '[]' ;;
    240) issue 3 working "[$f,$w,$e]" '[]' ;;
    300) issue 4 landing "[$f,$w,$e]" '[]' ;;
    360) issue 5 working "[$f,$w,$e]" '[]' ;;
  esac
  pass "$s"
done
noise=$(messages)
clock $((1000000 + 2 * 86400000))
pass 172800
issue 6 ready "[$f,$w,$e]" '[{"on":"api#'"$two"'","why":"declared","met":null}]'
clock $((1000000 + 2 * 86400000 + 60000))
reply='{"fact":"the issue now waits on its blocker, which ships the fix","next":"verify once 1.2 is installed","status":"waiting","await":"installed:tool>=1.2","tracker":"open","tracker_title":"Ship the cursor fix in tool 1.2","tracker_seen":"tool --version printed tool 1.1.0; the issue waits on its blocker","tracker_do":"release tool 1.2 with the fix","tracker_check":"tool --version prints 1.2 and the replay passes","tracker_why":"the mandate verifies only on 1.2"}'
pass 172860
reply='{"fact":"nothing new: still waiting for 1.2","next":"verify once 1.2 is installed","status":"waiting","await":"installed:tool>=1.2","unchanged":true}'
clock $((1000000 + 2 * 86400000 + 120000))
pass 172920
echo 1.2.0 > "$db.tool-version"
issue 7 closed "[$f,$w,$e]" '[{"on":"api#'"$two"'","why":"declared","met":"landed"}]' '"landed as abc"'
clock $((1000000 + 2 * 86400000 + 180000))
reply='{"fact":"tool 1.2.0 installed; the replay passes","next":"done","status":"ready","check":1,"validation":"test","reference":"replay","finish":true}'
pass 172980
clock $((1000000 + 2 * 86400000 + 240000))
pass 173040
end=$(date +%s)
# Text repeated across messages: each line or sentence (split at a
# full stop) seen in an earlier message, the turn's locator apart.
repeated=$(LC_ALL=C awk 'BEGIN{RS="\n-- queued --\n"} NF{n=split($0,l,/\n|\. |。/); delete here; for(i=1;i<=n;i++){s=l[i]; if(s==""||s~/--turn/||(s in here)) continue; here[s]=1; if(s in seen) r+=length(s); seen[s]=1}} END{print r+0}' "$db.queued.thread-a")
# QUIET_BENCH_TRANSCRIPT, when set, keeps the messages queued.
[ -z "${QUIET_BENCH_TRANSCRIPT:-}" ] || cp "$db.queued.thread-a" "$QUIET_BENCH_TRANSCRIPT"
sizes=$(LC_ALL=C awk 'BEGIN{RS="\n-- queued --\n"} NF{print length($0)}' "$db.queued.thread-a")
outcome=$(mt mandate show ship | jq -c '.mandate | {status, rounds}')
jq -n \
  --argjson messages "$(messages)" \
  --argjson during_noise "$((noise - 1))" \
  --argjson bytes "$(printf '%s\n' "$sizes" | paste -sd+ - | bc)" \
  --argjson first "$(printf '%s\n' "$sizes" | sed -n 1p)" \
  --argjson largest_resumed "$(printf '%s\n' "$sizes" | sed 1d | sort -n | tail -1)" \
  --argjson engines "$(grep -c '^run$' "$db.procs" 2>/dev/null || echo 0)" \
  --argjson factorium_calls "$(wc -l < "$db.fetched" | tr -d ' ')" \
  --argjson fetched_bytes "$(paste -sd+ "$db.fetched" | bc)" \
  --argjson repeated_bytes "$repeated" \
  --argjson rex_calls "$(wc -l < "$db.rex-calls" | tr -d ' ')" \
  --argjson filed "$(ls "$db".fixes.*.title | wc -l | tr -d ' ')" \
  --argjson outcome "$outcome" \
  --argjson seconds "$((end - start))" \
  --arg trace "${trace# }" \
  '{passes: $trace, messages: $messages, messages_during_noise: $during_noise, message_bytes: $bytes, first_bytes: $first, largest_resumed_bytes: $largest_resumed, engine_starts: $engines, factorium_calls: $factorium_calls, fetched_bytes: $fetched_bytes, rex_calls: $rex_calls, repeated_bytes: $repeated_bytes, tracker_issues: $filed, outcome: $outcome, wall_seconds: $seconds}'
