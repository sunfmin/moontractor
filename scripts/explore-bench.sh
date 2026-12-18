#!/bin/sh
# Before and after of exploring while a check waits (docs/adr/0020), on one
# fixed workload, against the stand-ins: a disposable store, a disposable
# Rex block and Codex thread, never a real engine, tracker, owner mandate or
# setting.
#
#   scripts/explore-bench.sh BINARY STANDINS
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins (for a binary from before,
# `git show <rev>:tests/standins/<name>` of its revision). Prints one JSON
# object: messages typed to the origin and their bytes, reviews and their
# prompt bytes, model and process starts, when the first turn after the
# wait came, the latency of the late evidence, the evidence and problems
# kept, the passes' trace and the wall seconds.
#
# The workload, on a simulated clock of 4 hours, a pass every 5 minutes: an
# ongoing mandate made in the block's conversation follows the issue, and
# is opted in (`runner explore`, which a binary from before refuses). Its
# first turn finds client B missing and waits for the issue (await linked).
# Each later turn the agent answers in order: a finding (slow status), its
# fix verified (criterion 2), an exploration that finds nothing, two failed
# attempts at one problem (a lost handoff), the experiment of a review that
# changes nothing, then nothing. At 3 hours a comment says client B is
# installed; the turn that sees it passes the cross-client check
# (criterion 1).
set -eu
binary=$1
standins=$(cd "$2" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/explore-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
export PATH="$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC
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
nothing='{"fact":"disk I/O of a status read: nothing wasted","next":"run the cross-client check once client B is here","status":"waiting","unchanged":true}'
# The agent's report for the n-th turn delivered, or for the turn that sees
# client B.
report() {
  if last | grep -q "client B is installed" && [ -z "${checked:-}" ]; then
    checked=1
    echo '{"fact":"the cross-client check passes on clients A and B","check":1,"validation":"test","reference":"cross-client run","next":"watch for a regression","status":"waiting"}'
    return
  fi
  case $1 in
    1) echo '{"fact":"client B is not on this host","next":"run the cross-client check once client B is here","status":"waiting","await":"linked"}' ;;
    2) echo '{"fact":"status reads the whole history: 3.1 s","problem":"slow status","next":"reproduce it on a copy of the store","status":"ready"}' ;;
    3) echo '{"fact":"reproduced, fixed, installed: status takes 0.2 s","problem":"slow status","resolved":true,"check":2,"validation":"measurement","reference":"status bench","next":"run the cross-client check once client B is here","status":"waiting"}' ;;
    4) echo "$nothing" ;;
    5|6) echo '{"fact":"a handoff of a closed block is lost","problem":"lost handoff","failed":"the retry lost it again","next":"try another way","status":"ready"}' ;;
    7) echo '{"fact":"cold read","observation":"the same loss","problem":"lost handoff","failed":"no change","next":"run the cross-client check once client B is here","status":"waiting"}' ;;
    *) echo "$nothing" ;;
  esac
}
printf '%s' '{"fact":"compared the handoffs","review":"two retries lost it","hypothesis":"the block closes before the write","experiment":"cold read","falsifier":"the same loss","status":"ready","next":"run it"}' > "$db.review-reply"
trace=
delivered=0
pass() {
  got=$(mt runner once --wait --timeout 15 | jq -r .runner)
  trace="$trace $1:$got"
  if [ "$got" = delivered ]; then
    delivered=$((delivered + 1))
    [ -n "${first_after:-}" ] || [ "$delivered" -ne 2 ] || first_after=$1
    if last | grep -q "client B is installed" && [ -z "${latency:-}" ]; then latency=$(($1 - 10800)); fi
    answer "$(report "$delivered")"
    got=$(mt runner once --wait --timeout 15 | jq -r .runner)
    trace="$trace $1:$got"
  fi
  # A review's answer is applied by the pass after it starts.
  if [ "$got" = reviewing ]; then
    got=$(mt runner once --wait --timeout 15 | jq -r .runner)
    trace="$trace $1:$got"
  fi
}
start=$(date +%s)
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
pass 0
opted=false
if mt runner explore self > /dev/null 2>&1; then opted=true; fi
s=300
while [ "$s" -le 14400 ]; do
  clock $((1000000 + s * 1000))
  [ "$s" -ne 10800 ] || issue 1 '[{"by":"owner","text":"client B is installed","at":1}]'
  pass "$s"
  s=$((s + 300))
done
end=$(date +%s)
# EXPLORE_BENCH_TRANSCRIPT, when set, keeps the messages queued.
[ -z "${EXPLORE_BENCH_TRANSCRIPT:-}" ] || cp "$db.queued.thread-a" "$EXPLORE_BENCH_TRANSCRIPT"
sizes=$(LC_ALL=C awk 'BEGIN{RS="\n-- queued --\n"} NF{print length($0)}' "$db.queued.thread-a")
count() { cat "$db.$2" 2>/dev/null | wc "$1" | tr -d ' '; }
review_bytes=$(count -c review-prompts)
reviews=$(count -l reviewers)
launches=$(count -l launches)
outcome=$(mt mandate show self | jq -c '.mandate | {status, rounds, evidence: [.evidence[].check]}')
problems=$(mt runner status | jq -c '[.plans[] | select(.brief.id=="self") | .problems // [] | .[] | {problem, status, failures, review_waits_for_new_evidence}]')
awaits=$(mt runner status | jq -c '[.plans[] | select(.brief.id=="self") | .awaits]')
jq -n \
  --argjson opted "$opted" \
  --argjson messages "$(messages)" \
  --argjson bytes "$(printf '%s\n' "$sizes" | paste -sd+ - | bc)" \
  --argjson reviews "${reviews:-0}" \
  --argjson review_bytes "${review_bytes:-0}" \
  --argjson launches "${launches:-0}" \
  --argjson first_after "${first_after:-null}" \
  --argjson latency "${latency:-null}" \
  --argjson outcome "$outcome" \
  --argjson problems "$problems" \
  --argjson awaits "$awaits" \
  --argjson seconds "$((end - start))" \
  --arg trace "${trace# }" \
  '{simulated_seconds: 14400, opted_in: $opted, messages: $messages, message_bytes: $bytes, reviews: $reviews, review_prompt_bytes: $review_bytes, model_starts: ($messages + $reviews), other_engine_starts: $launches, first_turn_after_wait_s: $first_after, late_evidence_latency_s: $latency, outcome: $outcome, problems: $problems, awaits: $awaits, wall_seconds: $seconds, passes: $trace}'
