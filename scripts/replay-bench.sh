#!/bin/sh
# Replayed observations (docs/adr/0030) on one fixed workload, against the
# stand-ins: a disposable store, Rex block and Codex thread, never a real
# engine, tracker, owner mandate or setting.
#
#   scripts/replay-bench.sh BINARY STANDINS POLICY
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# codex and adjacent ../replay fixtures of this revision. POLICY is
# evidence or proactive, set with `runner explore --policy`.
#
# The workload, on a simulated clock, every pass a fresh process: an
# ongoing mandate made in the block's conversation follows the stand-in
# issue; its first turn waits for tool>=1.2 (1.1.0 is installed) and names
# one high, low-cost lead on problem "cold start" resting on evidence A.
# Every 12 simulated hours the owner comments on the issue, which wakes the
# mandate, and the agent answers that turn with the next batch of the same
# lead: B, A, B, [A,B], [B,A], [A,B], then the truly new C among old ones,
# [A,C,B], then [C,A,B]. 6 hours and a minute after each, past the slowed
# wait of speculative work, a pass runs whatever investigation is due,
# answered unchanged; two more such passes drain the queue. Then tool 1.2.0
# is installed and the agent verifies. Prints one JSON object: messages
# typed, investigations of the lead and the evidence each was told on,
# other explorations, how often the install was told, Rex, tracker and
# tool calls, the backlog's rows kept and the wall milliseconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
policy=$3
work=$(mktemp -d "${TMPDIR:-/tmp}/replay-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/tool" <<EOF
#!/bin/sh
echo tool >> "$db.tool-calls"
echo "tool \$(cat "$db.tool-version")"
EOF
chmod +x "$work/bin/tool"
export PATH="$work/bin:$standins/../replay:$standins:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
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
lead() {
  printf '{"question":"whether the cold start reads the whole history","problem":"cold start","value":"high","cost":"low","evidence":"%s"}' "$1"
}
A=$(lead "a trace shows 3 s in history reads")
B=$(lead "a profile shows 40 MB read at start")
C=$(lead "a user report of a 9 s start")
wait='"status":"waiting","await":"installed:tool>=1.2"'
report() { printf '{"fact":"nothing new: tool 1.1.0 lacks the fix","next":"verify once 1.2 is installed",%s,"unchanged":true,"leads":[%s]}' "$wait" "$1"; }
nothing=$(report "")
# A pass; a turn it delivers is answered with $1, applied by the next.
trace=
told=
pass() {
  got=$(mt runner once --wait --timeout 30 | jq -r .runner)
  trace="$trace $2:$got"
  if [ "$got" = delivered ]; then
    told="$told
$2 $(last | tr '\n' ' ')"
    answer "$1"
    got=$(mt runner once --wait --timeout 30 | jq -r .runner)
    trace="$trace $2:$got"
  fi
}
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
echo 1.1.0 > "$db.tool-version"
issue 0 '[]'
here mt mandate create self --key open --words "Validate the release across clients" \
  --outcome "Validated across clients" --scope Samples --criterion "tool 1.2 passes the replay" \
  --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt runner explore self --policy "$policy" > /dev/null
mt briefing follow self --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
start=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
pass "$(report "$A")" 0
comments=
n=0
six=21600
step() {
  s=$1
  clock $((1000000 + s * 1000))
  mt briefing tick > /dev/null
  pass "$2" "$s"
}
for batch in "$B" "$A" "$B" "$A,$B" "$B,$A" "$A,$B" "$A,$C,$B" "$C,$A,$B"; do
  n=$((n + 1))
  comments="${comments:+$comments,}{\"by\":\"owner\",\"text\":\"note $n: keep going\",\"at\":$n}"
  issue "$n" "[$comments]"
  step $((2 * n * six)) "$(report "$batch")"
  step $(((2 * n + 1) * six + 60)) "$nothing"
done
step $(((2 * n + 2) * six + 60)) "$nothing"
step $(((2 * n + 3) * six + 60)) "$nothing"
echo 1.2.0 > "$db.tool-version"
step $(((2 * n + 4) * six + 60)) '{"fact":"tool 1.2.0 installed; the replay passes","next":"done","status":"ready","check":1,"validation":"test","reference":"replay","finish":true}'
end=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
# REPLAY_BENCH_TRANSCRIPT, when set, keeps the messages queued.
[ -z "${REPLAY_BENCH_TRANSCRIPT:-}" ] || cp "$db.queued.thread-a" "$REPLAY_BENCH_TRANSCRIPT"
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
says() { printf '%s\n' "$told" | grep -c "$1" || true; }
# The evidence each told question was told on, by its letter, in order.
evidence=$(sqlite3 "$db" "SELECT evidence FROM backlog WHERE id='self' AND state='tried' ORDER BY serial" |
  sed -e 's/.*3 s in history.*/A/' -e 's/.*40 MB.*/B/' -e 's/.*9 s start.*/C/' | paste -sd, -)
jq -n \
  --arg policy "$policy" \
  --argjson messages "$(messages)" \
  --argjson investigations "$(says 'the lead you named')" \
  --arg told_on "$evidence" \
  --argjson chosen "$(says "a question from this mandate's own evidence")" \
  --argjson install "$(says '1\.2\.0')" \
  --argjson rex "$(count rex-calls)" \
  --argjson tracker "$(count tracker)" \
  --argjson tool "$(count tool-calls)" \
  --argjson kept "$(sqlite3 "$db" "SELECT COUNT(*) FROM backlog WHERE id='self'")" \
  --argjson ms "$((end - start))" \
  --arg trace "${trace# }" \
  '{policy: $policy, messages: $messages, lead_investigations: $investigations, told_on: $told_on, chosen_questions: $chosen, install_told: $install, rex_calls: $rex, tracker_calls: $tracker, tool_calls: $tool, backlog_rows_kept: $kept, wall_ms: $ms, passes: $trace}'
