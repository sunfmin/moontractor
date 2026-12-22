#!/bin/sh
# A slowdown told of, then recovered (docs/adr/0077), or completed by the
# delivery of a question about its calls (docs/adr/0079), or slow calls of two
# sizes of answer (docs/adr/0080), against the stand-ins:
# a disposable store, Rex block and Codex thread, never a real engine,
# tracker, owner mandate or setting.
#
#   scripts/recover-bench.sh BINARY STANDINS CALLS
#
# BINARY is a moontractor executable; STANDINS the directory of this
# revision's stand-ins. CALLS is a word of 0, 1 and 2, a pass each: 1 is a
# pass whose Rex calls take 0.65 s more, 2 one whose first does alone, so a
# delivery's own check is fast. PAD=1 pads the watch's answer into the size
# class of a delivery's check, so both are samples of one condition.
# SIZES="A B" pads that answer to A bytes, and to B in a pass written a (as 0)
# or b (as 1). A u in CALLS is no pass: from it on the executable is NEXT, an
# upgrade.
#
# The workload, on a simulated clock, a pass each STEP s (600), each its own
# process: an ongoing proactive mandate waits for a tool past 1.0.0, which
# comes after CALLS, for two more passes. Every turn is answered unchanged, the
# next pass applying it. Prints one JSON object: the pass each message was
# typed at, by what it asks; the Rex calls, tool probes and models started;
# the slowest operation's samples kept; and the seconds elapsed.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
calls=$3
work=$(mktemp -d "${TMPDIR:-/tmp}/recover-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
echo 1.0.0 > "$db.tool"
cat > "$work/bin/tool" <<'TOOL'
#!/bin/sh
echo tool >> "$TRIAL.tool-calls"
echo "tool $(cat "$TRIAL.tool")"
TOOL
chmod +x "$work/bin/tool"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" "$@"; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
lines() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
# The watch's answer is of $1 bytes from here.
sized() { printf '100%*s' "$(($1 - 97))" '' > "$db.rex-titled.block:a"; }
nothing='{"fact":"nothing new: the check still waits","next":"run the check once it can","status":"waiting","unchanged":true,"await":"installed:tool>1.0.0"}'
told=
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$((1000000 + $1 * ${STEP:-600} * 1000)))"; }
# Pass $1, at its simulated time, its answer given.
pass() {
  clock "$1"
  got=$(mt runner once --wait --timeout 30 | jq -r .runner)
  [ "$got" = delivered ] || return 0
  m=$(last)
  case $m in
    *'a lead the runner measured'*) what=alert ;;
    *'takes a median'*) what=ordinary$(printf '%s\n' "$m" | sed -n 's/.*takes a median.* \([0-9]*\) to \([0-9]*\) bytes.*/:\1-\2B/p') ;;
    *'tool 1.1.0'*) what=installed ;;
    *) what=other ;;
  esac
  told="$told $1:$what"
  turn=$(printf '%s\n' "$m" | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  here mt runner answer self --turn "$turn" --report "$nothing" > /dev/null
}
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
[ -z "${PAD:-}" ] || printf '100%33s' '' > "$db.rex-titled.block:a"
here mt mandate create self --key open --words "Validate the release" \
  --outcome Validated --scope Samples --criterion "The check passes" \
  --next Start --mode ongoing > /dev/null
start=$(date +%s)
clock 0
mt runner enable self > /dev/null
mt runner explore self --policy proactive > /dev/null
pass 0
rm -f "$db.rex-calls" "$db.tool-calls"
n=1
rest=$calls
while [ -n "$rest" ]; do
  rm -f "$db.rex-after-do"
  case $rest in u*) binary=$NEXT; rest=${rest#?}; continue ;; esac
  if [ -n "${SIZES:-}" ]; then
    case $rest in [ab]*) sized "${SIZES#* }" ;; *) sized "${SIZES% *}" ;; esac
  fi
  case $rest in [12b]*) echo 0.65 > "$db.rex-slow" ;; *) rm -f "$db.rex-slow" ;; esac
  case $rest in 2*) echo 'rm -f "$TRIAL.rex-slow"' > "$db.rex-after-do" ;; esac
  rest=${rest#?}
  pass "$n"
  n=$((n + 1))
done
rm -f "$db.rex-slow"
waits=$(sqlite3 "$db" "SELECT awaits FROM enrollment WHERE id='self'")
echo 1.1.0 > "$db.tool"
pass "$n"
# An answer the last pass applied held the installation until the next.
pass $((n + 1))
kept=$(sqlite3 -json "$db" "SELECT key,json(samples) samples,episodes,json(observed) observed FROM signals WHERE kind='latency' AND key LIKE 'rex do%' ORDER BY episodes DESC,key")
jq -nc --arg calls "$calls" --arg told "${told# }" --arg waits "$waits" --argjson rex "$(lines rex-calls)" \
  --argjson tool "$(lines tool-calls)" --argjson models "$(lines reviewers)" \
  --argjson kept "${kept:-[]}" --argjson s "$(($(date +%s) - start))" \
  '{calls: $calls, told: $told, awaited_before_last: $waits, rex_calls: $rex, tool_probes: $tool, models: $models, seconds: $s, kept: ($kept | map(.samples |= fromjson))}'
