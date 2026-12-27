#!/bin/sh
# Measured leads (docs/adr/0026) on one fixed workload, against the
# stand-ins: a disposable store, Rex block and Codex thread, never a real
# engine, tracker, owner mandate or setting.
#
#   scripts/signal-bench.sh BINARY STANDINS SCENARIO [HISTORY]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# codex and adjacent ../replay fixtures of this revision (a binary
# from before ignores what it does not read). SCENARIO is one of:
#   healthy  nothing goes wrong
#   slow     Rex's `block inspect` takes 0.6 s from 1:00 to 1:30, recovers,
#            and again from 2:30 to 3:00
#   stalled  a person comments on the followed issue every 5 minutes from
#            1:00 to 1:15; each turn it wakes moves nothing
#   mixed    both at once, from 1:00
#   fallback Rex has no `do` from 1:00: each watch pass's `rex do` fails
#            before the calls it falls back to (docs/adr/0040)
#   growing  the followed issue's answer grows by 400 bytes a pass from
#            1:00, in a part that is not material: the same read costs more
# HISTORY, when given, first adds that many finished attempts of 30 other
# mandates to the store: retained history.
#
# The workload, on a simulated clock of 4 hours, a pass every 5 minutes: an
# ongoing mandate made in the block's conversation follows the stand-in issue and
# explores (`runner explore`). Its first turn waits for the installed tool
# past 1.0.0, which never comes, or, in stalled and mixed, for the issue
# (await linked). Every turn delivered is answered unchanged. Prints one
# JSON object: messages typed and how many were measured leads, the Rex,
# tracker and tool calls, the store's growth in bytes, the conditions
# kept, the passes' trace and the wall seconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
scenario=$3
history=${4:-0}
work=$(mktemp -d "${TMPDIR:-/tmp}/signal-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/tool" <<'EOF'
#!/bin/sh
echo tool >> "$TRIAL.tool-calls"
echo "tool 1.0.0"
EOF
chmod +x "$work/bin/tool"
export PATH="$work/bin:$standins/../replay:$standins:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" "$@"; }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
issue() {
  printf '{"checkout":"app","number":1,"status":"working","reason":null,"comments":%s,"waits":[]}' "$2" > "$db.issue"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"c%s"}' "$1" > "$db.events"
}
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
answer() {
  turn=$(last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  here mt runner answer self --turn "$turn" --report "$1" > /dev/null
}
case $scenario in
  stalled | mixed) await=linked ;;
  *) await='installed:tool>1.0.0' ;;
esac
nothing='{"fact":"nothing new: the check still waits","next":"run the check once it can","status":"waiting","unchanged":true,"await":"'$await'"}'
trace=
once() {
  got=$(mt runner once --wait --timeout 30 | jq -r .runner)
  trace="$trace $1:$got"
}
pass() {
  once "$1"
  if [ "$got" = delivered ]; then
    answer "$nothing"
    once "$1"
  fi
}
size() { echo $(($(stat -f %z "$db") + $(stat -f %z "$db-wal" 2>/dev/null || echo 0))); }
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
issue 0 '[]'
here mt mandate create self --key open --words "Validate the release across clients" \
  --outcome "Validated across clients" --scope Samples --criterion "Cross-client check" \
  --criterion Performance --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
mt runner explore self > /dev/null
pass 0
if [ "$history" -gt 0 ]; then
  sqlite3 "$db" "WITH RECURSIVE n(k) AS (SELECT 1 UNION ALL SELECT k+1 FROM n WHERE k<$history)
    INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,retry)
    SELECT 100000+k, printf('m%02d',(k-1)%30), 1, 'j'||k, 1, 'act', 1000*k, 1000*k+5, 1000*k+900, 'unchanged', 0 FROM n;"
fi
rm -f "$db.rex-calls" "$db.tracker" "$db.tool-calls"
before=$(size)
start=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
s=300
while [ "$s" -le 14400 ]; do
  clock $((1000000 + s * 1000))
  rm -f "$db.rex-slow" "$db.rex-do"
  if [ "$scenario" = fallback ] && [ "$s" -ge 3600 ]; then
    echo fail > "$db.rex-do"
  fi
  if [ "$scenario" = growing ] && [ "$s" -ge 3600 ]; then
    log=$(awk -v n=$(( (s - 3300) / 300 * 400 )) 'BEGIN{while(i++<n)printf "x"}')
    printf '{"checkout":"app","number":1,"status":"working","reason":null,"comments":[],"waits":[],"log":"%s"}' "$log" > "$db.issue"
  fi
  case $scenario in slow | mixed)
    if { [ "$s" -ge 3600 ] && [ "$s" -le 5400 ]; } ||
      { [ "$scenario" = slow ] && [ "$s" -ge 9000 ] && [ "$s" -le 10800 ]; }; then
      echo 0.6 > "$db.rex-slow"
    fi ;;
  esac
  case $scenario in stalled | mixed)
    if [ "$s" -ge 3600 ] && [ "$s" -le 4500 ]; then
      issue "$s" '[{"by":"owner","text":"any news at '"$s"'?","at":1}]'
      mt briefing tick > /dev/null
    fi ;;
  esac
  pass "$s"
  s=$((s + 300))
done
end=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
after=$(size)
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
leads=$(grep -c 'a lead the runner measured\|运行器测到一条线索' "$db.queued.thread-a" 2>/dev/null || true)
signals=$(sqlite3 "$db" "SELECT COUNT(*) FROM signals" 2>/dev/null || echo null)
episodes=$(sqlite3 "$db" "SELECT COALESCE(SUM(episodes),0) FROM signals" 2>/dev/null || echo null)
jq -n \
  --arg scenario "$scenario" \
  --argjson history "$history" \
  --argjson messages "$(messages)" \
  --argjson leads "${leads:-0}" \
  --argjson rex "$(count rex-calls)" \
  --argjson tracker "$(count tracker)" \
  --argjson tool "$(count tool-calls)" \
  --argjson growth "$((after - before))" \
  --argjson signals "$signals" \
  --argjson episodes "$episodes" \
  --argjson ms "$((end - start))" \
  --arg trace "${trace# }" \
  '{scenario: $scenario, retained_attempts: $history, simulated_seconds: 14400, messages: $messages, measured_leads: $leads, rex_calls: $rex, tracker_calls: $tracker, tool_probes: $tool, store_growth_bytes: $growth, conditions: $signals, episodes: $episodes, wall_ms: $ms, passes: $trace}'
