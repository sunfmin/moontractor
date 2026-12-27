#!/bin/sh
# What starting to follow comes to, before and after (docs/adr/0082), on the
# wall clock against the stand-ins: a disposable store, Rex block and
# conversation, never a real engine, crew or mandate.
#
#   scripts/startup-bench.sh BINARY STANDINS CASE
#
# BINARY is a moontractor executable. CASE is what is run, each command as
# its own process:
#   bare    outside Rex, no Ringmaster, nothing on PATH: create, follow, enable
#   short   in Rex: create, follow a crew, enable; no `runner start`
#   crew    short, then `runner start` when enable left no watcher, the turn
#           answered as it comes, waiting for the crew
#   second  crew, in a store another mandate's watcher already runs on
# Prints one JSON object: whether enable said the follow is confirmed (null:
# it says nothing), what it says is lacking, the seconds enable took, the
# seconds from create until the report was applied, then the Ringmaster and Rex
# calls, messages typed, reports applied, turns beyond the first, and
# whether the last command gave the person's confirmation.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
source="crew:Test crew"
work=$(mktemp -d "${TMPDIR:-/tmp}/startup-bench.XXXXXX")
db=$work/store.db
mt() { "$binary" --db "$db" "$@"; }
trap 'mt runner stop > /dev/null 2>&1 || true; rm -rf "$work"' EXIT
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID
export TRIAL="$db" TZ=UTC CODEX_HOME="$db.codex-home" HOME="$work" PATH=/usr/bin:/bin
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
since() { perl -MTime::HiRes=time -e 'printf "%.2f", time - $ARGV[0]' "$1"; }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$@"; }
lines() { if [ -e "$1" ]; then wc -l < "$1" | tr -d ' '; else echo 0; fi; }
# Until the query $1 answers something, at most 20 s.
settled() { n=0; while [ -z "$(sql "$1")" ] && [ "$n" -lt 400 ]; do sleep 0.05; n=$((n + 1)); done; }
follow() {
  mt mandate create "$1" --key t1 --words 'Please track this' --outcome 'The sample is verified' \
    --scope Isolated --criterion 'A receipt' --next 'Check first handoff' > /dev/null
  mt briefing follow "$1" --revision 1 --source "$2" > /dev/null
}
# Mandate $1 watched, its turn answered as it comes, and applied.
answer() {
  [ -n "$(sql "SELECT 1 FROM jobs WHERE status='running'")" ] || mt runner start > /dev/null
  settled "SELECT 1 FROM attempts WHERE id='$1' AND outcome='delivered'"
  turn=$(sql "SELECT MAX(turn) FROM attempts WHERE id='$1'")
  mt runner answer "$1" --turn "$turn" \
    --report '{"fact":"read the sample","next":"verify it","status":"waiting","await":"linked"}'
  settled "SELECT 1 FROM attempts WHERE turn=$turn AND ended IS NOT NULL"
}
if [ "$case" != bare ]; then
  export PATH="$standins:/usr/bin:/bin" REX_BLOCK=block:a CODEX_THREAD_ID=thread-a
  printf 'block:a\nblock:b\n' > "$db.rex-blocks"
  echo thread-a > "$db.rex-thread.block:a"
  echo thread-b > "$db.rex-thread.block:b"
  echo '{"changes":[],"cursor":"start"}' > "$db.fence"
  echo '{"changes":[],"cursor":"next"}' > "$db.changes"
  echo '{"crew":"Test crew","workers":[{"crew":"Test crew","worker":"1","name":"sample","state":"working","result":null}]}' > "$db.crew"
fi
if [ "$case" = second ]; then
  follow first "$source"
  mt runner enable first > /dev/null
  answer first > /dev/null
  export REX_BLOCK=block:b CODEX_THREAD_ID=thread-b
  rm -f "$db.ringmaster-calls" "$db.rex-calls" "$db.deliver-calls"
fi
began=$(now)
follow trial "$source"
t=$(now)
enabled=$(mt runner enable trial)
enable_s=$(since "$t")
applied_s=null
last='{}'
case "$case" in
  crew | issue | second)
    last=$(answer trial)
    applied_s=$(since "$began") ;;
  # Time enough for five looks of a watcher, if there were one.
  short) sleep 10 ;;
esac
printf '%s' "$enabled" | jq -c --arg case "$case" --argjson enable_s "$enable_s" --argjson applied_s "$applied_s" \
  --argjson last "$(printf '%s' "$last" | head -1 | jq -c .)" \
  --argjson ringmaster "$(lines "$db.ringmaster-calls")" --argjson rex "$(lines "$db.rex-calls")" \
  --argjson messages "$(lines "$db.deliver-calls")" \
  --argjson applied "$(sql "SELECT COUNT(*) FROM attempts WHERE id='trial' AND detail IS NOT NULL AND ended IS NOT NULL")" \
  '{case: $case, enable_says_confirmed: .startup.confirmed, lacking: .startup.step, enable_s: $enable_s,
    applied_s: $applied_s, ringmaster_calls: $ringmaster, rex_calls: $rex, messages: $messages, answers_applied: $applied,
    extra_turns: ([$messages - 1, 0] | max), told: ($last.startup.tell != null)}'
