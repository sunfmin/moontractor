#!/bin/sh
# Before and after of the agents Moon Tractor starts (docs/adr/0015), on
# one fixed workload, against the stand-ins: a disposable store, Rex block
# and Codex thread, never a real engine, tracker, owner mandate or setting.
#
#   scripts/launch-bench.sh BINARY STANDINS
#
# BINARY is a moontractor executable; STANDINS the directory of its
# revision's stand-ins (for a binary from before, a tree at its revision:
# `factorium-rex worktree create`). Prints one JSON object: for each step,
# the passes' outcomes, the engines started outside Rex (stablehand runs,
# a `codex exec` outside a reviewer's terminal, `claude`), the reviewers
# started in Rex (`rex run`) and the messages queued to the origin; and the
# wall seconds.
#
# The workload, on a simulated clock. `loose`: a mandate made outside Rex,
# enrolled, given one pass, then disabled. `ship`: a mandate made in the
# block's conversation; its turns are answered there twice with no change,
# which puts it in review; the review is given its passes, then its
# experiment is answered. Then the owner unbinds `ship`, and it is given
# one more pass.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/launch-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
# Each start is counted where it happens: an engine outside Rex in
# $db.engines, a Rex terminal in $db.terminals.
cat > "$work/bin/stablehand" <<EOF
#!/bin/sh
[ "\$1" = run ] && echo "stablehand \$5 \$6" >> "$db.engines"
exec "$standins/stablehand" "\$@"
EOF
cat > "$work/bin/claude" <<EOF
#!/bin/sh
echo claude >> "$db.engines"
exit 9
EOF
cat > "$work/bin/codex" <<EOF
#!/bin/sh
if [ "\$1" = exec ]; then
  case "\${REX_BLOCK:-}" in
    block:review-*) ;;
    *) echo "codex exec" >> "$db.engines" ;;
  esac
fi
exec "$standins/codex" "\$@"
EOF
cat > "$work/bin/rex" <<EOF
#!/bin/sh
case "\$*" in *" run "*|"run "*) echo "rex run" >> "$db.terminals" ;; esac
exec "$standins/rex" "\$@"
EOF
chmod +x "$work/bin/stablehand" "$work/bin/claude" "$work/bin/codex" "$work/bin/rex"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" STABLEHAND_CONFIG_DIR="$db.empty-home" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home" "$@"; }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
count() { if [ -e "$1" ]; then grep -c '' "$1"; else echo 0; fi; }
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0; }
# A report, as the origin answers it and as a headless engine or a
# reviewer would print it.
reply() {
  printf '%s' "$1" > "$db.review-reply"
  printf '%s' "$1" > "$db.plain-reply"
  jq -cn --arg t "$1" '{type:"item.completed",item:{type:"agent_message",text:$t}}' > "$db.reply"
}
# Answer the origin's last message, in its conversation.
answer() {
  last=$(awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a")
  turn=$(printf '%s' "$last" | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  token=$(printf '%s' "$last" | tr ' ' '\n' | awk 'p{print; exit} $0=="--token"{p=1}')
  if [ -n "$token" ]; then
    here mt runner answer ship --turn "$turn" --token "$token" --report "$(cat "$db.plain-reply")" > /dev/null
  else
    here mt runner answer ship --turn "$turn" --report "$(cat "$db.plain-reply")" > /dev/null
  fi
}
trace=
# A pass; a turn delivered to the origin is answered there at once.
pass() {
  got=$(mt runner once --wait --timeout 15 | jq -r .runner)
  trace="$trace $1:$got"
  if [ "$got" = delivered ]; then
    answer
    got=$(mt runner once --wait --timeout 15 | jq -r .runner)
    trace="$trace $1:$got"
  fi
}
step() {
  jq -cn --arg passes "${trace# }" --argjson engines "$(count "$db.engines")" \
    --argjson terminals "$(count "$db.terminals")" --argjson messages "$(messages)" \
    '{passes: $passes, engines: $engines, rex_terminals: $terminals, origin_messages: $messages}'
}
start=$(date +%s)
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.threads"
echo thread-a > "$db.rex-thread.block:a"

# loose: made outside Rex, at the simulated clock's start.
mt runner status > /dev/null
clock 1000000
mt mandate create loose --key open --words Review --outcome Validated --scope Samples \
  --criterion Verify --next Start > /dev/null
mt runner enable loose > /dev/null
reply '{"fact":"looked","next":"look again","status":"waiting"}'
pass 1000
mt runner disable loose > /dev/null
unbound=$(step); trace=

# ship: made in the conversation; two turns with no change.
here mt mandate create ship --key open --words Review --outcome Validated --scope Samples \
  --criterion Verify --next Start > /dev/null
mt runner enable ship > /dev/null
reply '{"fact":"same result","next":"retry","status":"ready","unchanged":true}'
for at in 1100000 1220000; do
  clock "$at"
  pass "$((at / 1000))"
done
stalled=$(step); trace=
# The review, given a pass every 10 s until it is applied; then its
# experiment, answered in the origin.
reply '{"fact":"compared samples","review":"same result twice","hypothesis":"cache masks change","experiment":"cold read","falsifier":"same cold timing","status":"ready","next":"measure"}'
at=1460000
until printf '%s' "$trace" | grep -q ':reviewed'; do
  clock "$at"
  pass "$((at / 1000))"
  at=$((at + 10000))
  [ "$at" -le 1520000 ] || break
done
reply '{"fact":"cold read differs","observation":"cold read 3x slower","next":"measure warm","status":"ready"}'
clock "$at"
pass "$((at / 1000))"
reviewed=$(step); trace=

# The owner unbinds it.
mt runner unbind ship > /dev/null
reply '{"fact":"elsewhere","next":"n","status":"waiting"}'
clock 90000000
pass 90000
unbind=$(step)
jq -n --argjson unbound "$unbound" --argjson stalled "$stalled" --argjson reviewed "$reviewed" \
  --argjson unbind "$unbind" --argjson wall "$(($(date +%s) - start))" \
  '{unbound_first_turn: $unbound, stalled: $stalled, review: $reviewed, after_unbind: $unbind, wall_seconds: $wall}'
