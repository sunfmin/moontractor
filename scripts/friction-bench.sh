#!/bin/sh
# Recurring handoff friction (docs/adr/0039), on one fixed workload, against
# the stand-ins: a disposable store, Rex block and Codex thread, never a
# real engine, tracker, owner mandate or setting.
#
#   scripts/friction-bench.sh BINARY STANDINS CASE [SIZE]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. CASE is
# the owner's part: recovered (two handoffs lost, each found in runner
# status and given up with runner resolve), corrected (two of the agent's
# accepted waits reported by hand as ready with the next step), isolated
# (one such correction), steered (two new directions), refused (the agent
# hands itself two turns, each answer refused once, then sent valid; the
# owner does nothing), off (corrected, with exploration evidence-only).
# SIZE is small (default) or large: 50
# unrelated mandates' 20000 history rows and 5000 turns, and 2000 stale
# retries of this one's, in the store first.
#
# The workload: an ongoing mandate, proactive unless off, with one
# criterion, made in the block's conversation; its first turn waits for
# the owner; then CASE; then, on a simulated clock of 24 hours, a pass every
# 5 minutes, each a fresh process, every turn answered with the last report
# again, unchanged. Three status reads close it. Prints one JSON object:
# the owner's steps, messages typed, friction and refusal questions told,
# other chosen questions, answers refused, Rex calls, models the runner
# itself started, whether the status reads wrote anything, the store's
# growth and the wall milliseconds of the 24 hours.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
size=${4:-small}
work=$(mktemp -d "${TMPDIR:-/tmp}/friction-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
export PATH="$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
export HOME="$db.home"
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$1"; }
clock() { sql "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
told() { grep -c "$1" "$db.queued.thread-a" 2>/dev/null || true; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
revision() { mt mandate show self | jq -r .mandate.revision; }
wait_report() { jq -nc --arg f "$1" --arg n "$2" '{fact:$f,next:$n,status:"waiting",await:"owner"}'; }
report=$(wait_report "rollout verification waits" "verify the rollout")
answer() { here mt runner answer self --turn "$(turn)" --report "$1" > /dev/null 2>&1 || true; }
once() { got=$(mt runner once --wait --timeout 30); }
outcome() { printf '%s' "$got" | jq -r .runner; }
# A pass; a turn delivered is answered with the last report, unchanged.
pass() {
  once
  if [ "$(outcome)" = delivered ]; then
    answer "$(printf '%s' "$report" | jq -c '. + {unchanged: true}')"
    once
  fi
}
steps=0
at=1000000
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
here mt mandate create self --key open --words "Roll out the release" \
  --outcome "The rollout is verified" --scope Samples --criterion "The rollout is verified" \
  --next Start --mode ongoing > /dev/null
if [ "$size" = large ]; then
  sql "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<20000) INSERT INTO history(id,key,at,request,brief) SELECT 'other-'||(i%50),'k'||i,i,'{\"verb\":\"report\"}','{\"revision\":1}' FROM n;
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<5000) INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome) SELECT 100000+i,'other-'||(i%50),1,'j',1,'explore',0,0,60000,CASE WHEN i%3=0 THEN 'resolved' ELSE 'progress' END FROM n;
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<2000) INSERT INTO history(id,key,at,request,brief) SELECT 'self','retry-'||i,1,'{\"verb\":\"report\"}',NULL FROM n;"
fi
clock $at
mt runner enable self > /dev/null
if [ "$case" = off ]; then
  mt runner explore self --policy evidence > /dev/null
fi
# A handoff lost after its effect, found in status and given up: 2 steps.
if [ "$case" = recovered ]; then
  for i in 1 2; do
    touch "$db.deliver-silent"
    once
    lost=$(printf '%s' "$got" | jq -r .turn)
    rm -f "$db.deliver-silent"
    at=$((at + 1800000))
    clock $at
    mt runner status > /dev/null
    mt runner resolve "$lost" > /dev/null
    steps=$((steps + 2))
  done
fi
once
if [ "$case" = refused ]; then
  answer "$(printf '%s' "$report" | jq -c '.status = "ready" | del(.await)')"
else
  answer "$report"
fi
once
fixes=0
case $case in
  corrected|off|refused) fixes=2 ;;
  isolated) fixes=1 ;;
  steered)
    for i in 1 2; do
      mt mandate steer self --key "steer-$i" --revision "$(revision)" --words "Roll out release $i" \
        --outcome "The rollout is verified" --scope Samples --criterion "The rollout is verified" \
        --next "verify release $i" > /dev/null
      steps=$((steps + 1))
      report=$(wait_report "release $i waits for its cut" "wait for release $i, then verify")
      pass
    done ;;
esac
# corrected: the owner hands the work back by hand, ready, right after the
# agent's accepted wait. refused: the agent hands itself the next turn,
# whose first answer is refused and sent again valid; the owner does nothing.
i=0
while [ "$i" -lt "$fixes" ]; do
  i=$((i + 1))
  if [ "$case" = refused ]; then
    once
    answer '{"fact":"bad","next":"n","status":"bogus"}'
    once
  else
    mt mandate report self --key "fix-$i" --revision "$(revision)" --fact "the cut is out: verify it" \
      --next "verify the rollout" --status ready > /dev/null
    steps=$((steps + 1))
  fi
  report=$(wait_report "cut $i is not out yet" "wait for cut $i, then verify")
  if [ "$case" = refused ] && [ "$i" -lt "$fixes" ]; then
    once
    answer "$(printf '%s' "$report" | jq -c '.status = "ready" | del(.await)')"
    once
  else
    pass
  fi
done
rm -f "$db.rex-calls" "$db.launches"
before=$(($(stat -f %z "$db") + $(stat -f %z "$db-wal" 2>/dev/null || echo 0)))
start=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
s=300
while [ "$s" -le 86400 ]; do
  clock $((at + s * 1000))
  pass
  s=$((s + 300))
done
end=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
after=$(($(stat -f %z "$db") + $(stat -f %z "$db-wal" 2>/dev/null || echo 0)))
dumped=$(sqlite3 "$db" .dump | cksum)
for _ in 1 2 3; do mt runner status > /dev/null; done
[ "$(sqlite3 "$db" .dump | cksum)" = "$dumped" ] && status_writes=false || status_writes=true
q() { sqlite3 "$db" "$1" 2>/dev/null || echo 0; }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
jq -n \
  --arg case "$case" \
  --arg size "$size" \
  --argjson steps "$steps" \
  --argjson messages "$(told '^-- queued --$')" \
  --argjson friction "$(told 'its handoff by hand')" \
  --argjson refusal "$(told 'were refused and sent again')" \
  --argjson chosen "$(told "a question from this mandate's own evidence")" \
  --argjson refused "$(q "SELECT COUNT(*) FROM attempts WHERE id='self' AND outcome='rejected'")" \
  --argjson rex "$(count rex-calls)" \
  --argjson launches "$(count launches)" \
  --argjson status_writes "$status_writes" \
  --argjson growth "$((after - before))" \
  --argjson ms "$((end - start))" \
  '{case: $case, size: $size, simulated_seconds: 86400, owner_steps: $steps, messages: $messages, friction_questions: $friction, refusal_questions: $refusal, chosen_questions: $chosen, reports_refused: $refused, rex_calls: $rex, models_started_by_runner: $launches, status_reads_wrote: $status_writes, store_growth_bytes: $growth, wall_ms: $ms}'
