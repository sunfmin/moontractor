#!/bin/sh
# Who wrote each history row after an upgrade (docs/adr/0047, 0049), on one fixed
# workload, against the stand-ins: a disposable store, Rex block and Codex
# thread, never a real engine, tracker, owner mandate or setting.
#
#   scripts/provenance-bench.sh BINARY STANDINS CASE UPGRADE [MAKER [MIDDLE]]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. MAKER, a
# moontractor executable (default BINARY), makes the store and runs it up
# to UPGRADE; MIDDLE, when given, then applies the next turn and runs three
# passes, and BINARY the rest. MIDDLE may name several, `A:B`, each in turn
# running three passes (B a store A opened). UPGRADE is where BINARY (or MIDDLE) takes
# over: fresh (never: MAKER is BINARY), before (the owner's writes made,
# the next turn not delivered), delivered (delivered, not answered),
# answered (answered, not applied), applied (applied).
#
# The workload: a proactive ongoing mandate on two criteria, made in the
# block's conversation; its first turn attests check 1 and waits for the
# owner; the owner withdraws check 1 (the agent's: a correction). Then
# CASE, T being the next turn's number: runner (the owner attests check 2
# under `runner-T`, ready, then withdraws it, and sends a stale report
# under `runner-T-finish`), finish (the same attestation under
# `runner-1-finish`, turn 1 having finished nothing), owner (the same under
# `owner-2`), agent (no attestation of the owner's: turn T attests check 2
# itself, waiting, and the owner withdraws it: a second correction), same
# (the owner attests check 2 under `runner-T` and withdraws it in the
# second turn T is delivered in, 200 and 300 ms into it, delivered at 400,
# applied at 800, turn T attesting check 2 with the owner's fact, its
# reference `result-T`), same-ref (same, the owner's reference also
# `result-T`). In
# every case another mandate's report is kept under `runner-T`. Turn T
# answers that it waits for the owner (with check 2 in agent), and then, on
# a simulated clock, nine passes 5 minutes apart and three more, each a
# fresh process, every turn delivered answered unchanged. Prints one JSON
# object: each history row's key and turn (`owner` for none), whether the
# mandate waits for the owner, turn T's answer kept how many times,
# friction questions after the nine passes and after the three more,
# turns delivered and Rex calls in the twelve, and the milliseconds of
# BINARY's first command, which migrates the store.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
upgrade=$4
maker=${5:-$1}
middle=${6:-}
[ "$upgrade" = fresh ] && maker=$binary
work=$(mktemp -d "${TMPDIR:-/tmp}/provenance-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
export PATH="$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
export HOME="$db.home"
run=$maker
mt() { "$run" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$1"; }
clock() { sql "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
told() { grep -c "$1" "$db.queued.thread-a" 2>/dev/null || true; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
revision() { mt mandate show "${1:-self}" | jq -r .mandate.revision; }
answer() { here mt runner answer self --turn "$(turn)" --report "$1" > /dev/null 2>&1 || true; }
once() { got=$(mt runner once --wait --timeout 30); }
outcome() { printf '%s' "$got" | jq -r .runner; }
# The owner's report under key `$1`, ready, with options `$2…`.
by_hand() {
  k=$1; shift
  mt mandate report self --key "$k" --revision "$(revision)" --fact "the cut is out: verify it" \
    --next "verify the rollout" --status ready "$@" > /dev/null
}
# BINARY (or MIDDLE first) takes over here when UPGRADE is `$1`; the first
# command BINARY runs is timed.
switch() {
  [ "$upgrade" = "$1" ] || return 0
  if [ -n "$middle" ]; then
    run=${middle%%:*}
  else
    run=$binary
    timed
  fi
}
migrate_ms=
timed() {
  t0=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
  mt mandate show self > /dev/null
  migrate_ms=$(($(perl -MTime::HiRes=time -e 'printf "%d", time*1000') - t0))
}
waits='{"fact":"waits for the owner","next":"ask the owner","status":"waiting","await":"owner"}'
attesting() { printf '%s' "$1" | jq -c --argjson c "$2" '. + {check:$c,validation:"test",reference:"check-\($c).log"}'; }
delivered=0
# A pass; a turn delivered is answered with `$waits`, unchanged.
pass() {
  once
  if [ "$(outcome)" = delivered ]; then
    delivered=$((delivered + 1))
    answer "$(printf '%s' "$waits" | jq -c '. + {unchanged: true}')"
    once
  fi
}
at=1000000
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
here mt mandate create self --key open --words "Roll out the release" \
  --outcome "The rollout is verified" --scope Samples --criterion "The rollout is verified" \
  --criterion "The cut is installed" --next Start --mode ongoing > /dev/null
mt mandate create other --key open --words "Another" --outcome O --scope S --criterion C --next N > /dev/null
clock $at
mt runner enable self > /dev/null
once
answer "$(attesting "$waits" 1)"
once
by_hand fix-1 --withdraw 1 --failed "check 1 passed on a stale build"
t=$(($(sql "SELECT MAX(turn) FROM attempts") + 1))
case $case in
  runner|finish|owner)
    case $case in
      runner) k="runner-$t" ;;
      finish) k=runner-1-finish ;;
      owner) k=owner-2 ;;
    esac
    by_hand "$k" --check 2 --validation test --reference check-2.txt
    by_hand own-2 --withdraw 2 --failed "my check 2 read the wrong log"
    if [ "$case" = runner ]; then
      mt mandate report self --key "runner-$t-finish" --revision 1 --fact stale --next n --status ready > /dev/null
    fi ;;
  agent|same|same-ref) ;;
  *) echo "unknown case $case" >&2; exit 2 ;;
esac
[ "$case" = same ] || [ "$case" = same-ref ] ||
  mt mandate report other --key "runner-$t" --revision "$(revision other)" --fact manual --next n --status ready > /dev/null
switch before
s=0
if [ "$case" = same ] || [ "$case" = same-ref ]; then
  [ "$case" = same ] && ref=check-2.txt || ref="result-$t"
  s=300
  clock $((at + s * 1000 + 200))
  by_hand "runner-$t" --check 2 --validation test --reference "$ref"
  clock $((at + s * 1000 + 300))
  by_hand own-2 --withdraw 2 --failed "my check 2 read the wrong log"
  mt mandate report other --key "runner-$t" --revision "$(revision other)" --fact manual --next n --status ready > /dev/null
  clock $((at + s * 1000 + 400))
  once
  [ "$(outcome)" = delivered ] || { echo "turn $t was not delivered at once: $got" >&2; exit 1; }
else
  while :; do
    s=$((s + 300))
    [ "$s" -le 3600 ] || { echo "turn $t was never delivered" >&2; exit 1; }
    clock $((at + s * 1000))
    once
    [ "$(outcome)" != delivered ] || break
  done
fi
switch delivered
case $case in
  agent) answer "$(attesting "$waits" 2)" ;;
  same|same-ref) answer "$(printf '%s' "$waits" | jq -c --arg r "result-$t" '. + {fact:"the cut is out: verify it",check:2,validation:"test",reference:$r}')" ;;
  *) answer "$waits" ;;
esac
switch answered
[ "$case" != same ] && [ "$case" != same-ref ] || clock $((at + s * 1000 + 800))
once
switch applied
if [ "$case" = agent ]; then
  by_hand fix-2 --withdraw 2 --failed "check 2 passed on a stale build"
fi
rm -f "$db.rex-calls"
delivered=0
i=0
while [ "$i" -lt 12 ]; do
  i=$((i + 1))
  if [ -n "$middle" ] && [ $((i % 3)) = 1 ] && [ "$i" -gt 1 ]; then
    case $middle in
      *:*)
        middle=${middle#*:}
        run=${middle%%:*} ;;
      *)
        middle=
        upgraded=$(told 'its handoff by hand')
        run=$binary
        timed ;;
    esac
  fi
  s=$((s + 300))
  clock $((at + s * 1000))
  pass
  [ "$i" != 9 ] || nine=$(told 'its handoff by hand')
done
[ -n "$migrate_ms" ] || timed
q() { sql "$1" 2>/dev/null || echo 0; }
jq -n \
  --arg case "$case" \
  --arg upgrade "$upgrade" \
  --arg maker "$("$maker" --version)" \
  --arg middle "$([ -z "$middle" ] || "$middle" --version)" \
  --arg binary "$("$binary" --version)" \
  --arg turns "$(q "SELECT group_concat(id||' '||key||' '||COALESCE(turn,'owner'),', ') FROM (SELECT * FROM history WHERE key LIKE 'runner-%' OR key LIKE 'owner-%' OR key LIKE 'own-%' OR key LIKE 'fix-%' ORDER BY seq)")" \
  --arg waiting "$(mt mandate show self | jq -r '.mandate.status')" \
  --argjson answer_kept "$(q "SELECT COUNT(*) FROM history WHERE id='self' AND json_extract(request,'\$.fact')='waits for the owner' AND key IN ('runner-$t','runner-$t.2')")" \
  --argjson friction_at_upgrade "${upgraded:-0}" \
  --argjson friction9 "${nine:-0}" \
  --argjson friction12 "$(told 'its handoff by hand')" \
  --arg named "$(grep -oE 'turns [0-9]+(, [0-9]+)* and [0-9]+' "$db.queued.thread-a" 2>/dev/null | head -1)" \
  --argjson delivered "$delivered" \
  --argjson rex "$(cat "$db.rex-calls" 2>/dev/null | wc -l | tr -d ' ')" \
  --argjson migrate_ms "$migrate_ms" \
  '{case: $case, upgrade: $upgrade, maker: $maker, middle: $middle, binary: $binary, turn: '"$t"', turns: $turns, status: $waiting, answer_kept: $answer_kept, friction_at_upgrade: $friction_at_upgrade, friction_after_9: $friction9, friction_after_12: $friction12, friction_named: $named, delivered: $delivered, rex_calls: $rex, migrate_ms: $migrate_ms}'
