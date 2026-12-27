#!/bin/sh
# The follow-up an origin leaves beside a waiting check (docs/adr/0037), on
# one fixed workload against the stand-ins: a disposable store, Rex block
# and Codex thread, never a real engine, tracker, owner mandate or setting.
#
#   scripts/followup-bench.sh BINARY STANDINS ANSWERS [POLICY]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# codex and adjacent ../replay fixtures of this revision. ANSWERS is
# none or lead: the scripted origin's second report leaves no follow-up,
# as the origin observed in 0.1.37 did, or one high, low-cost lead resting
# on its own measurement. These are scripted answers, no agent's. POLICY
# (default evidence) is set with `runner explore --policy`.
#
# The workload, on a simulated clock, every pass a fresh process: an
# ongoing mandate made in the block's conversation follows the stand-in
# issue; its first turn waits for tool>1.0.0 (1.0.0 is installed). At 10
# minutes the owner comments that the improvement landed on main, not yet
# cut; the origin measures main: a faster cold start, but 14 fallback
# model calls per start where 1.0.0 made none, and waits again. A pass
# every 15 minutes runs whatever is due, each answered unchanged, waiting.
# At 20 hours tool 1.1.0 is installed; the origin verifies its criterion
# and waits for a regression; passes go on to 24 hours. Prints one JSON
# object: messages typed and their bytes, the bytes of the turns'
# details, how many messages pointed to a follow-up, leads queued,
# investigations of the lead, how often the install was told, Rex calls
# and the wall milliseconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
answers=$3
policy=${4:-evidence}
work=$(mktemp -d "${TMPDIR:-/tmp}/followup-bench.XXXXXX")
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
wait='"next":"verify the cache once tool 1.1.0 is installed","status":"waiting","await":"installed:tool>1.0.0"'
first="{\"fact\":\"tool 1.0.0 lacks the cache\",$wait}"
lead='{"question":"why a cold start on main makes 14 fallback model calls where 1.0.0 made none","why":"each is a model call on every start, which the faster start hides","evidence":"this turn'"'"'s trace of a cold start on main: 14 fallback calls, 0 on 1.0.0","value":"high","cost":"low","problem":"fallback calls"}'
case $answers in
none) leads= ;;
lead) leads=",\"leads\":[$lead]" ;;
*) echo "ANSWERS is none or lead" >&2; exit 2 ;;
esac
measured="{\"fact\":\"built main: a cold start fell from 3.1 s to 1.2 s, and its trace shows 14 fallback model calls per start where 1.0.0 made none\",$wait$leads}"
nothing="{\"fact\":\"the cache key omits the model name\",$wait,\"unchanged\":true}"
verified='{"fact":"tool 1.1.0 installed: a cold start takes 1.2 s","next":"watch for a regression","status":"waiting","check":1,"validation":"measurement","reference":"cold start"}'
# A pass; a turn it delivers is answered with $1, applied by the next.
pass() {
  got=$(mt runner once --wait --timeout 30 | jq -r .runner)
  if [ "$got" = delivered ]; then
    answer "$1"
    mt runner once --wait --timeout 30 > /dev/null
  fi
}
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
echo 1.0.0 > "$db.tool-version"
issue 0 '[]'
here mt mandate create self --key open --words "Validate the cache" \
  --outcome "The cache validated on the installed build" --scope Samples \
  --criterion "a cold start under 2 s on the installed build" \
  --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt runner explore self --policy "$policy" > /dev/null
mt briefing follow self --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
start=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
pass "$first"
issue 1 '[{"by":"owner","text":"The cache landed on main; 1.1.0 is not cut yet","at":1}]'
clock 1600000
mt briefing tick > /dev/null
pass "$measured"
s=1800
while [ "$s" -le 86400 ]; do
  [ "$s" -ne 72000 ] || echo 1.1.0 > "$db.tool-version"
  clock $((1000000 + s * 1000))
  mt briefing tick > /dev/null
  if [ "$s" -ge 72000 ]; then pass "$verified"; else pass "$nothing"; fi
  s=$((s + 900))
done
end=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
# FOLLOWUP_BENCH_TRANSCRIPT, when set, keeps the messages queued.
[ -z "${FOLLOWUP_BENCH_TRANSCRIPT:-}" ] || cp "$db.queued.thread-a" "$FOLLOWUP_BENCH_TRANSCRIPT"
says() { grep -c "$1" "$db.queued.thread-a" || true; }
jq -n \
  --arg answers "$answers" \
  --arg policy "$policy" \
  --argjson messages "$(messages)" \
  --argjson bytes "$(LC_ALL=C awk 'BEGIN{RS="\n-- queued --\n"} {n+=length($0)} END{print n+0}' "$db.queued.thread-a")" \
  --argjson asked "$(says 'leave it as a lead; the details say how')" \
  --argjson details "$(sqlite3 "$db" "SELECT COALESCE(SUM(LENGTH(CAST(context AS BLOB))),0) FROM attempts WHERE id='self'")" \
  --argjson queued "$(sqlite3 "$db" "SELECT COUNT(*) FROM backlog WHERE id='self'")" \
  --argjson investigations "$(says 'the lead you named')" \
  --argjson install "$(says 'This host now has tool 1.1.0')" \
  --argjson rex "$(wc -l < "$db.rex-calls" | tr -d ' ')" \
  --argjson ms "$((end - start))" \
  '{answers: $answers, policy: $policy, messages: $messages, message_bytes: $bytes, details_bytes: $details, pointed_to_follow_up: $asked, leads_queued: $queued, lead_investigations: $investigations, install_told: $install, rex_calls: $rex, wall_ms: $ms}'
