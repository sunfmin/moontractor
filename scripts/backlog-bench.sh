#!/bin/sh
# The investigation backlog (docs/adr/0027) on one fixed workload, against
# the stand-ins: a disposable store, Rex block and Codex thread, never a
# real engine, tracker, owner mandate or setting.
#
#   scripts/backlog-bench.sh BINARY STANDINS SCENARIO POLICY [HISTORY]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# codex and adjacent ../replay fixtures of this revision. SCENARIO is
# healthy (nothing goes wrong) or slow (Rex's `block inspect` takes 0.6 s
# from 1:00 to 1:30). POLICY is proactive, evidence or off, set with
# `runner explore --policy` after the first turn; a binary without it (one
# from before) gets `runner explore` for proactive and evidence, `--off`
# for off. HISTORY, when given, first adds that many finished attempts of 30
# other mandates, and 100 told questions to each of their backlogs: retained
# history. CLIENT, in the environment, names the origin's client: codex
# (the default), claude-code or agy.
#
# The workload, on a simulated clock of 12 hours, a pass every 5 minutes: an
# ongoing mandate with four criteria, made in the block's conversation,
# follows the stand-in issue; its first turn waits for the installed tool
# past 1.0.0, which never comes, and names no lead. Every turn delivered is
# answered unchanged. Prints one JSON object: messages typed, and of them
# measured leads, questions the runner chose and generic explorations; the
# answers received; Rex, tracker and tool calls; models the runner itself
# started (none: each message is one turn of the origin's own model); the
# store's growth in bytes; the passes' trace and the wall milliseconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
scenario=$3
policy=$4
history=${5:-0}
work=$(mktemp -d "${TMPDIR:-/tmp}/backlog-bench.XXXXXX")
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
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
# The origin's client, as the stand-ins show it: codex (the default),
# claude-code or agy, each by its own signal of the conversation shown.
client=${CLIENT:-codex}
export HOME="$db.home" CLAUDE_CONFIG_DIR="$db.claude"
case $client in
  claude-code)
    idvar=CLAUDE_CODE_SESSION_ID
    mkdir -p "$db.claude/sessions"
    printf '{"pid":"100","sessionId":"thread-a","kind":"interactive"}' > "$db.claude/sessions/100.json"
    printf 'p100\nfcwd\nn/\n' > "$db.lsof.100" ;;
  agy)
    idvar=ANTIGRAVITY_CONVERSATION_ID
    printf 'p100\nfcwd\nn/\nf12\nn%s.home/.gemini/antigravity-cli/conversations/thread-a.db\n' "$db" > "$db.lsof.100" ;;
  *) idvar=CODEX_THREAD_ID ;;
esac
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a "$idvar=thread-a" CODEX_HOME="$db.codex-home"; "$@"); }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
issue() {
  printf '{"checkout":"app","number":1,"status":"working","reason":null,"comments":%s,"waits":[]}' "$2" > "$db.issue"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"c%s"}' "$1" > "$db.events"
}
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
answers=0
answer() {
  turn=$(last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  here mt runner answer self --turn "$turn" --report "$1" > /dev/null
  answers=$((answers + 1))
}
await='installed:tool>1.0.0'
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
  --criterion Performance --criterion "Cold start" --criterion "Upgrade path" --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
pass 0
if mt runner --help 2>/dev/null | grep -q -- '--policy'; then
  mt runner explore self --policy "$policy" > /dev/null
elif [ "$policy" = off ]; then
  mt runner explore self --off > /dev/null
else
  mt runner explore self > /dev/null
fi
if [ "$history" -gt 0 ]; then
  sqlite3 "$db" "WITH RECURSIVE n(k) AS (SELECT 1 UNION ALL SELECT k+1 FROM n WHERE k<$history)
    INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,retry)
    SELECT 100000+k, printf('m%02d',(k-1)%30), 1, 'j'||k, 1, 'act', 1000*k, 1000*k+5, 1000*k+900, 'unchanged', 0 FROM n;"
  sqlite3 "$db" "WITH RECURSIVE n(k) AS (SELECT 1 UNION ALL SELECT k+1 FROM n WHERE k<3000)
    INSERT INTO backlog(id,source,question,why,evidence,terms,value,cost,state,seen,told,turn)
    SELECT printf('m%02d',(k-1)%30), 'agent', 'question '||k||' of an older mandate', '', '', k||' mandate older question', 1, 1, 'tried', 1000*k, 1000*k, 100000+k FROM n;" 2>/dev/null || true
fi
rm -f "$db.rex-calls" "$db.tracker" "$db.tool-calls"
before=$(size)
start=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
s=300
while [ "$s" -le 43200 ]; do
  clock $((1000000 + s * 1000))
  rm -f "$db.rex-slow"
  if [ "$scenario" = slow ] && [ "$s" -ge 3600 ] && [ "$s" -le 5400 ]; then
    echo 0.6 > "$db.rex-slow"
  fi
  pass "$s"
  s=$((s + 300))
done
end=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
after=$(size)
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
told() { grep -c "$1" "$db.queued.thread-a" 2>/dev/null || true; }
leads=$(told 'a lead the runner measured\|运行器测到一条线索')
chosen=$(told "a question from this mandate's own evidence\|从这个任务自己的证据里挑出一个问题")
generic=$(told 'another direction within the scope\|在任务范围内换个方向')
launches=$(count launches)
jq -n \
  --arg scenario "$scenario" \
  --arg policy "$policy" \
  --arg client "$client" \
  --argjson history "$history" \
  --argjson messages "$(messages)" \
  --argjson leads "${leads:-0}" \
  --argjson chosen "${chosen:-0}" \
  --argjson generic "${generic:-0}" \
  --argjson answers "$answers" \
  --argjson rex "$(count rex-calls)" \
  --argjson tracker "$(count tracker)" \
  --argjson tool "$(count tool-calls)" \
  --argjson launches "$launches" \
  --argjson growth "$((after - before))" \
  --argjson ms "$((end - start))" \
  --arg trace "${trace# }" \
  '{scenario: $scenario, policy: $policy, client: $client, retained_attempts: $history, simulated_seconds: 43200, messages: $messages, measured_leads: $leads, chosen_questions: $chosen, generic_explorations: $generic, answers_received: $answers, rex_calls: $rex, tracker_calls: $tracker, tool_probes: $tool, models_started_by_runner: $launches, store_growth_bytes: $growth, wall_ms: $ms, passes: $trace}'
