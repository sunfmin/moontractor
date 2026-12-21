#!/bin/sh
# The owner's retry keys beside the runner's own writes (docs/adr/0046), on
# one fixed workload, against the stand-ins: a disposable store, Rex block
# and Codex thread, never a real engine, tracker, owner mandate or setting.
#
#   scripts/keys-bench.sh BINARY STANDINS CASE [MAKER]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. MAKER, a
# moontractor executable, makes the store and the owner's writes, which
# BINARY then upgrades and runs (default BINARY: a fresh store). CASE is the
# owner's writes after the agent's first turn attested check 1 and waited
# for the owner, T being the next turn's number: ordinary (a ready report
# under `fix-1`), one (the same report under `runner-T`), two (one under
# `runner-T+1`, then one under `runner-T`, at successive revisions), stale
# (`fix-1`, then a report at the revision before under `runner-T`), other
# (`fix-1`, and another mandate's report under `runner-T`), finish (`fix-1`,
# then a stale report under `runner-T-finish`).
#
# The workload: an ongoing mandate on two criteria, made in the block's
# conversation; its first turn attests check 1 and waits for the owner; then
# CASE; the next turn delivered answers check 2 and asks to finish; then, on
# a simulated clock of 6 hours, a pass every 5 minutes, each a fresh
# process: a turn delivered before check 2 is kept answers it again, any
# other waits for the owner. Each of the owner's writes is then sent again,
# and once more with another fact. Prints one JSON object: the outcome of
# the first answer to check 2, the writes that keep check 2 and the finish,
# by key and turn, the rounds finished, whether the owner's rows are as
# written, their retries' and conflicts' answers, corrections, rejected
# answers, refusal questions, turns delivered and Rex calls.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
maker=${4:-$1}
work=$(mktemp -d "${TMPDIR:-/tmp}/keys-bench.XXXXXX")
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
# The owner's report on mandate `$1` under key `$2` at revision `$3`, kept
# in `$db.owner` to be sent again.
owner() {
  printf '%s\n' "$1 $2 $3" >> "$db.owner"
  mt mandate report "$1" --key "$2" --revision "$3" --fact manual --next proceed --status ready > /dev/null
}
waits='{"fact":"waits for the owner","next":"ask the owner","status":"waiting","await":"owner"}'
check() { jq -nc --argjson c "$1" '{fact:"check \($c) passes",next:"proceed",status:"ready",check:$c,validation:"test",reference:"check-\($c).log"}'; }
kept2() { sql "SELECT COUNT(*) FROM history WHERE id='self' AND brief IS NOT NULL AND json_extract(request,'\$.check')=2"; }
at=1000000
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
here mt mandate create self --key open --words "Roll out the release" \
  --outcome "The rollout is verified" --scope Samples --criterion "The rollout is verified" \
  --criterion "The cut is installed" --next Start --mode ongoing > /dev/null
clock $at
mt runner enable self > /dev/null
once
answer "$(check 1 | jq -c '. + {status:"waiting",await:"owner",next:"ask the owner"}')"
once
t=$(($(sql "SELECT MAX(turn) FROM attempts") + 1))
r=$(revision)
case $case in
  ordinary) owner self fix-1 "$r" ;;
  one) owner self "runner-$t" "$r" ;;
  two) owner self "runner-$((t + 1))" "$r"; owner self "runner-$t" "$((r + 1))" ;;
  stale) owner self fix-1 "$r"; owner self "runner-$t" "$r" ;;
  other)
    owner self fix-1 "$r"
    mt mandate create other --key open --words "Another" --outcome O --scope S --criterion C --next N > /dev/null
    owner other "runner-$t" "$(revision other)" ;;
  finish) owner self fix-1 "$r"; owner self "runner-$t-finish" "$r" ;;
  *) echo "unknown case $case" >&2; exit 2 ;;
esac
# The owner's rows, as written.
mine() { sql "SELECT seq,id,key,at,request,brief FROM history WHERE id||' '||key IN ($(awk '{printf "%s\x27%s %s\x27", (NR>1?",":""), $1, $2}' "$db.owner")) ORDER BY seq"; }
owned=$(mine)
run=$binary
rm -f "$db.rex-calls"
delivered=0
first=
s=0
while [ "$s" -le 21600 ]; do
  clock $((at + s * 1000))
  once
  if [ "$(outcome)" = delivered ]; then
    delivered=$((delivered + 1))
    if [ "$(kept2)" = 0 ]; then
      answer "$(check 2 | jq -c '. + {finish:true}')"
      once
      first=${first:-$(outcome)}
    else
      answer "$waits"
      once
    fi
  fi
  s=$((s + 300))
done
q() { sql "$1" 2>/dev/null || echo 0; }
has_turn=$(q "SELECT COUNT(*) FROM pragma_table_info('history') WHERE name='turn'")
by() { if [ "$has_turn" = 1 ]; then echo "COALESCE(turn,'owner')"; else echo "'?'"; fi; }
kept=$(q "SELECT group_concat(key||' by '||$(by),', ') FROM history WHERE id='self' AND brief IS NOT NULL AND (json_extract(request,'\$.check')=2 OR json_extract(request,'\$.verb')='finish')")
[ "$(mine)" = "$owned" ] && intact=true || intact=false
owner_rows=$(q "SELECT group_concat(key||' by '||$(by),', ') FROM history WHERE id||' '||key IN ($(awk '{printf "%s\x27%s %s\x27", (NR>1?",":""), $1, $2}' "$db.owner"))")
retries=
conflicts=
while read -r id key rev; do
  a=$(mt mandate report "$id" --key "$key" --revision "$rev" --fact manual --next proceed --status ready 2>&1 | jq -c '{changed,stale,error}' 2>/dev/null || echo '"?"')
  b=$(mt mandate report "$id" --key "$key" --revision "$rev" --fact other --next proceed --status ready 2>&1 | jq -r '.error // "kept"' 2>/dev/null || echo '?')
  retries="${retries:+$retries, }$key $a"
  conflicts="${conflicts:+$conflicts, }$key $b"
done < "$db.owner"
jq -n \
  --arg case "$case" \
  --arg maker "$("$maker" --version)" \
  --arg binary "$("$binary" --version)" \
  --arg first "$first" \
  --arg kept "$kept" \
  --argjson check2 "$(kept2)" \
  --argjson rounds "$(mt mandate show self | jq .mandate.rounds)" \
  --arg owner_rows "$owner_rows" \
  --argjson intact "$intact" \
  --arg retries "$retries" \
  --arg conflicts "$conflicts" \
  --argjson corrections "$(q "SELECT COUNT(*) FROM attempts WHERE id='self' AND phase='correct'")" \
  --argjson rejected "$(q "SELECT COUNT(*) FROM attempts WHERE id='self' AND outcome='rejected'")" \
  --argjson refusal "$(told 'were refused and sent again')" \
  --argjson delivered "$delivered" \
  --argjson rex "$(cat "$db.rex-calls" 2>/dev/null | wc -l | tr -d ' ')" \
  '{case: $case, maker: $maker, binary: $binary, first_answer: $first, check2_kept: $check2, kept: $kept, rounds: $rounds, owner_rows: $owner_rows, owner_rows_intact: $intact, retries: $retries, conflicts: $conflicts, corrections: $corrections, rejected: $rejected, refusal_questions: $refusal, delivered: $delivered, rex_calls: $rex}'
