#!/bin/sh
# Which timing a mandate's elapsed-work questions rest on (docs/adr/0033),
# on one fixed workload, against the stand-ins: a disposable store, Rex
# block and Codex thread, never a real engine, tracker, network, owner
# mandate or setting.
#
#   scripts/timing-bench.sh BINARY STANDINS CASE
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. CASE is the
# timing pair the origin reports on every turn: planned, simulated (7200 to
# 900 s of that kind), lag (62 to 1.5 s of pickup lag), unstated (7200 to
# 900 s, no kind), work (7200 to 900 s of measured work), work-short (1.205
# to 1.248 s of it), or mixed (1.205 to 1.248 s of work first, then 7200 to
# 900 s planned on every turn after). A binary from before reads no kind.
#
# The workload, on a simulated clock of 6 hours, a pass every 5 minutes,
# each a fresh process: an ongoing mandate, proactive, with public research
# and one criterion, made in the block's conversation, follows the stand-in
# issue. Its first turn verifies the criterion by measurement with the pair
# and waits for the installed tool past 1.0.0; the issue then brings the
# same comment twice, and the turn it wakes repeats the report, as does
# every turn after. At 4 hours tool 1.1.0 is installed and the turn told it
# verifies it, the pair repeated. Prints one JSON object: messages typed,
# elapsed-work questions and research questions on measured time told, the
# seconds they named, installations told, answers refused, Rex calls,
# models the runner itself started and the wall milliseconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
work=$(mktemp -d "${TMPDIR:-/tmp}/timing-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/tool" <<'EOF'
#!/bin/sh
echo tool >> "$TRIAL.tool-calls"
echo "tool $(cat "$TRIAL.tool-version")"
EOF
chmod +x "$work/bin/tool"
echo 1.0.0 > "$db.tool-version"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
export HOME="$db.home"
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
pair() { printf '"before":"%s","after":"%s"%s' "$1" "$2" "${3:+,\"timing\":\"$3\"}"; }
case $case in
  planned | simulated) first=$(pair 7200 900 "$case") ;;
  lag) first=$(pair 62 1.5 lag) ;;
  unstated) first=$(pair 7200 900) ;;
  work) first=$(pair 7200 900 work) ;;
  work-short | mixed) first=$(pair 1.205 1.248 work) ;;
  *) echo "timing-bench: unknown case $case" >&2; exit 2 ;;
esac
then=$first
[ "$case" = mixed ] && then=$(pair 7200 900 planned)
report() {
  printf '{"fact":"%s","next":"verify the installed build","status":"waiting","check":1,"validation":"measurement","reference":"scripts/action-bench.sh","quality":"equal",%s%s}' \
    "$1" "$2" "${3:+,\"await\":\"installed:tool>1.0.0\"}"
}
pass() {
  got=$(mt runner once --wait --timeout 30 | jq -r .runner)
  if [ "$got" = delivered ]; then
    if last | grep -q 'This host now has tool 1.1.0'; then
      r=$(report "tool 1.1.0 verified: the cadence holds" "$then")
    else
      r=$(report "the cadence was measured; the fix waits for its release" "$then" await)
    fi
    here mt runner answer cadence --turn "$(turn)" --report "$r" > /dev/null
    mt runner once --wait --timeout 30 > /dev/null
  fi
}
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
issue() {
  printf '{"checkout":"app","number":1,"status":"working","reason":null,"comments":%s,"waits":[]}' "$2" > "$db.issue"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"c%s"}' "$1" > "$db.events"
}
issue 0 '[]'
here mt mandate create cadence --key open --words "Keep the runner's cadence lean" \
  --outcome "A lean cadence" --scope Samples --criterion "Cadence holds" \
  --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable cadence > /dev/null
mt runner explore cadence --policy proactive > /dev/null
mt runner explore cadence --research public > /dev/null 2>&1 || true
mt briefing follow cadence --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
rm -f "$db.rex-calls" "$db.tool-calls"
start=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
mt runner once --wait --timeout 30 > /dev/null
here mt runner answer cadence --turn "$(turn)" \
  --report "$(report "the cadence was measured; the fix waits for its release" "$first" await)" > /dev/null
mt runner once --wait --timeout 30 > /dev/null
comment='[{"by":"owner","text":"the cadence change is in review","at":1}]'
issue 1 "$comment"
mt briefing tick > /dev/null
issue 2 "$comment"
mt briefing tick > /dev/null
s=60
while [ "$s" -le 21600 ]; do
  [ "$s" -eq 14400 ] && echo 1.1.0 > "$db.tool-version"
  clock $((1000000 + s * 1000))
  pass
  if [ "$s" -eq 60 ]; then s=300; else s=$((s + 300)); fi
done
end=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
told() { grep -c "$1" "$db.queued.thread-a" 2>/dev/null || true; }
named() { grep -o "$1" "$db.queued.thread-a" 2>/dev/null | sed 's/.*took \([0-9.]*\) s.*/\1/' | sort -u | paste -sd, - || true; }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
jq -n \
  --arg case "$case" \
  --argjson messages "$(messages)" \
  --argjson cut "$(told 'can that time be cut')" \
  --argjson research "$(told 'how do comparable tools or methods')" \
  --arg seconds "$(named 'measurement took [0-9.]* s')" \
  --argjson installed "$(told 'This host now has tool 1.1.0')" \
  --argjson linked "$(told 'the cadence change is in review')" \
  --argjson refused "$(sqlite3 "$db" "SELECT COUNT(*) FROM attempts WHERE id='cadence' AND outcome='rejected'")" \
  --argjson rex "$(count rex-calls)" \
  --argjson launches "$(count launches)" \
  --argjson ms "$((end - start))" \
  '{case: $case, simulated_seconds: 21600, messages: $messages, elapsed_work_questions: $cut, measured_time_research: $research, seconds_named: $seconds, installations_told: $installed, linked_told: $linked, reports_refused: $refused, rex_calls: $rex, models_started_by_runner: $launches, wall_ms: $ms}'
