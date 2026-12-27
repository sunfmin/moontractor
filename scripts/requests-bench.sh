#!/bin/sh
# Before and after of keeping what people wrote until a report settles it
# (docs/adr/0060), on one fixed workload, against the stand-ins: a
# disposable store, Rex block and Codex thread, never a real engine,
# tracker, owner mandate or setting.
#
#   scripts/requests-bench.sh BINARY STANDINS CASE [HANDLED [mixed]]
#
# BINARY is a moontractor executable; STANDINS the directory of the
# stand-ins; CASE `five` or `seven`, the issues that get a 550-character
# request, or `short`, seven with a short one. Or one request, on issue 1,
# ending in what to do, by how its evidence line takes it: `whole` (20
# characters), `quoted` (300: cut in the message alone), `fit` (it just fills
# the line), `over` (one more), `long` (1223) or `mark` (its author wrote the
# cut mark). HANDLED is then what its answer says it handled: `none` (no
# list), `empty`, `one` (issue 1) or `all`; `mixed` adds a short request on
# issue 2. Prints one JSON object: the
# issues open after the first answer, read with no tracker, the length of
# their words, whether issue 1's is exactly what was written, those the installation's message names, what is open after it
# handled them, messages, Rex and tracker calls, engines started and wall ms.
#
# The workload: a mandate follows a goal of seven working issues, 6 and 7
# with an owner's long comment from before, and waits for tool 1.2. The
# owner asks; the turn is answered, naming nothing handled; 3 quiet passes;
# the tool is installed, and that turn's answer handles all; 3 quiet passes.
# Each command is its own process.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
work=$(mktemp -d "${TMPDIR:-/tmp}/requests-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
printf '#!/bin/sh\necho "tool $(cat "%s.tool-version")"\n' "$db" > "$work/bin/tool"
chmod +x "$work/bin/tool"
export PATH="$work/bin:$standins/../replay:$standins:$standins/../tripwires:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" "$@"; }
now() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
asks() { printf '{"by":"owner","text":"%s %s","at":1}\n' "$2" "$(printf "%$3s" '' | tr ' ' r)" >> "$db.fixes.$1.comments"; }
last_message() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
pass() {
  got=$(mt runner once --wait --timeout 30 | jq -r .runner)
  [ "$got" = delivered ] || return 0
  turn=$(last_message | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  here mt runner answer ship --turn "$turn" --report "$1" > /dev/null
  mt runner once --wait --timeout 30 > /dev/null
}
open() { PATH=/bin:/usr/bin mt runner requests ship 2>/dev/null | jq -c "${1:-[.requests[].issue]}" 2>/dev/null || echo null; }
waits='"fact":"tool 1.1 lacks the fix","next":"verify once 1.2 is installed","status":"waiting"'
start=$(now)
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
echo 1.1.0 > "$db.tool-version"
rows=
for n in 1 2 3 4 5 6 7; do
  echo "Work $n" > "$db.fixes.$n.title"
  echo working > "$db.fixes.$n.status"
  [ "$n" -lt 6 ] || asks "$n" "OLD0$n" 550
  rows="$rows${rows:+,}{\"issue\":\"fixes#$n\",\"at\":\"working\"}"
done
printf '{"goal":7,"of":7,"name":"migration","state":"open","stuck":[],"under_way":[%s]}' "$rows" > "$db.goal"
here mt mandate create ship --key open --words Review --outcome "Release verified" --scope Samples \
  --criterion "tool verified" --next Start > /dev/null
"$(dirname "$0")/enroll.sh" "$binary" "$db" ship
mt briefing follow ship --source goal:7 --revision 1 > /dev/null
mt briefing tick > /dev/null
pass "{$waits,\"await\":\"installed:tool>=1.2\"}"
size=550
handled=
wrote=
ending() { printf "%$(($1 - ${#2}))s%s" '' "$2" | tr ' ' r; }
line=$((600 - $(printf 'ship fixes#%s working — #1 owner: ' 1 | jq -Rs length)))
case $case in
  five | seven) ;;
  short) size=20 ;;
  whole) wrote=$(ending 20 ACT1) ;;
  quoted) wrote=$(ending 300 ACT1) ;;
  fit) wrote=$(ending "$line" ACT1) ;;
  over) wrote=$(ending $((line + 1)) ACT1) ;;
  long) wrote=$(ending 1223 ACT1) ;;
  mark) wrote='ACT1…[cut]' ;;
  *) echo "no such case: $case" >&2; exit 2 ;;
esac
if [ -n "$wrote" ]; then
  case ${4:-none} in
    none) ;;
    empty) handled=',"handled":[]' ;;
    one) handled=',"handled":["fixes#1"]' ;;
    all) handled=',"handled":["fixes#1","fixes#2"]' ;;
    *) echo "no such report: $4" >&2; exit 2 ;;
  esac
  printf '{"by":"owner","text":"%s","at":1}\n' "$wrote" >> "$db.fixes.1.comments"
  [ "${5:-}" != mixed ] || asks 2 REQ02 20
else
  for n in 1 2 3 4 5 6 7; do
    if [ "$n" -lt 6 ] || [ "$case" != five ]; then asks "$n" "REQ0$n" "$size"; fi
  done
fi
printf '{"changes":[{"kind":"issue","checkout":"fixes","number":1}],"cursor":"r1"}' > "$db.events"
answer="{$waits,\"await\":\"installed:tool>=1.2\"$handled}"
pass "$answer"
left=$(open)
words=$(open '[.requests[].text|length]')
exact=$(open '[.requests[]|select(.issue=="fixes#1").text]' | jq -c --arg wrote "$wrote" 'if . == null or . == [] then null else . == [$wrote] end')
pass "$answer"; pass "$answer"; pass "$answer"
quiet=$(grep -c '^-- queued --$' "$db.queued.thread-a")
echo 1.2.0 > "$db.tool-version"
answer="{$waits,\"await\":\"linked\",\"handled\":[\"fixes#1\",\"fixes#2\",\"fixes#6\",\"fixes#7\"]}"
pass "$answer"
named=$(last_message | grep -o 'open on [^;]*'  | grep -o 'fixes#[0-9]' | sort -u | jq -Rnc '[inputs]')
pass "$answer"; pass "$answer"; pass "$answer"
end=$(now)
lines() { cat "$@" 2>/dev/null | wc -l | tr -d ' '; }
shift 2
jq -nc --arg case "$*" --argjson exact "$exact" --argjson open_after_answer "$left" --argjson characters "$words" \
  --argjson installation_names "$named" --argjson open_after_handled "$(open)" \
  --argjson before_installation "$quiet" --argjson messages "$(grep -c '^-- queued --$' "$db.queued.thread-a")" \
  --argjson told_installed "$(grep -c 'This host now has tool' "$db.queued.thread-a" || true)" \
  --argjson rex "$(lines "$db.rex-calls")" --argjson tracker "$(lines "$db.tracker")" \
  --argjson engines "$(lines "$db.reviewers" "$db.launches")" --argjson ms "$((end - start))" '$ARGS.named'
