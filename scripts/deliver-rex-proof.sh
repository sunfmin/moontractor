#!/bin/sh
# One Rex delivery for every engine (docs/adr/0018), in a real Rex: a
# disposable Rex server, and in it one existing block per engine, opened as
# a person opens one (`rex new`), whose labelled receiver
# (scripts/deliver-receiver.pl), in front, creates the mandate as a client
# runs a tool: never a real agent, account, owner session, setting or
# tracker.
#
#   scripts/deliver-rex-proof.sh BINARY
#
# BINARY is a moontractor executable. Real: Rex, factorium-rex (its
# `terminal deliver` types every message), `lsof`, the process groups and
# the identity files Claude Code and agy keep (in homes of the proof's own).
# Simulated: Codex's title and foreground program, answered by a rex
# wrapper as Codex sets them (measured in docs/adr/0013); the agent, the
# receiver that answers a turn when told; and that a disposable server's
# whoami names no block, filled in by the wrapper from REX_BLOCK. A
# factorium-rex wrapper counts calls and, when told, loses a reply after
# its effect. Tripwires named codex, claude, agy and stablehand count any
# start of an engine.
#
# For each engine: bind at create, idle, busy, a draft left in the input,
# a conversation switched in the block, an outage, a lost reply, a delayed,
# a repeated and a cross-engine answer, two mandates in one conversation,
# a fresh runner process every pass, and closure. Then the negative
# control: a block whose foreground is a shell, its environment naming a
# conversation. Prints one JSON object, by engine, of the bytes and Enters
# each block received, seconds, sessions, calls, launches and applied
# answers, and exits nonzero unless each held.
set -eu
binary=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/deliver-proof.XXXXXX")
sock=$(mktemp -d /tmp/mtrx.XXXXXX)
server=unix://$sock/s
pid=
cleanup() {
  [ -n "$pid" ] && kill "$pid" 2>/dev/null && wait "$pid" 2>/dev/null
  rm -rf "$work" "$sock"
}
trap cleanup EXIT
db=$work/store.db
mkdir -p "$work/bin" "$work/project" "$work/home"
real_rex=$(command -v rex)
real_frex=$(command -v factorium-rex)
cat > "$work/bin/rex" <<EOF
#!/bin/sh
# Codex's program and title, for the block $work/codex-block names: the
# thread $work/codex-shows names (simulated).
case "\$*" in
  *" block call -s "*" -b "*" program_status {}"|*" block call -s "*" -b "*" title {}")
    for b in "\$@"; do :; done
    if [ -e "$work/codex-block" ] && printf '%s' "\$*" | grep -q "\$(cat "$work/codex-block")"; then
      case "\$*" in
        *program_status*) echo '{"records":[{"state":"idle","app":"codex","effective_app":"codex","owner":{"pid":100,"name":"codex"}}]}' ;;
        *) printf '{"title":"%s | proof","owner":{"pid":100,"name":"codex"}}\n' "\$(cat "$work/codex-shows")" ;;
      esac
      exit 0
    fi ;;
esac
case "\${REX_BLOCK:+in} \$* " in
  "in "*" whoami --json "*)
    who=\$("$real_rex" -S "$server" --autostart=false whoami --json) || exit \$?
    at=\$("$real_rex" -S "$server" --autostart=false block inspect "\$REX_BLOCK" --json) || exit \$?
    sid=\$(printf '%s' "\$at" | sed -n 's/^  "session_id": "\\([^"]*\\)".*/\\1/p')
    printf '%s' "\$who" | sed '\$d'
    printf ',"session_id":"%s","block_id":"%s"}\n' "\$sid" "\$REX_BLOCK"
    exit 0 ;;
esac
case " \$* " in
  *" -S "*) exec "$real_rex" "\$@" ;;
  *) exec "$real_rex" -S "$server" "\$@" ;;
esac
EOF
cat > "$work/bin/factorium-rex" <<EOF
#!/bin/sh
echo "\${FACTORIUM_REX_SERVER:-} \$4" >> "$work/deliver-calls"
if [ -e "$work/lose" ]; then "$real_frex" "\$@" > /dev/null 2>&1; exit 0; fi
exec "$real_frex" "\$@"
EOF
for engine in codex claude agy stablehand; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/launches"\nexit 9\n' "$engine" "$work" > "$work/bin/$engine"
done
chmod +x "$work/bin/"*
path="$work/bin:/bin:/usr/bin:/usr/sbin"
export PATH="$path" TRIAL="$db"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME CLAUDE_CONFIG_DIR FACTORIUM_REX_SERVER
now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
since() { perl -e "printf '%.2f', $(now) - $1"; }
mt() { "$binary" --db "$db" "$@"; }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$1"; }
r() { "$real_rex" -S "$server" --autostart=false "$@"; }
until_file() { n=0; until [ -s "$1" ]; do sleep 0.1; n=$((n + 1)); [ "$n" -lt 150 ] || { echo "no $1" >&2; exit 1; }; done; }
# A fresh runner process for each pass: what a restart is.
pass() { mt runner once --wait --timeout 60 | tr -d '\n'; }
# The pid of a block's foreground process, as Rex names it.
front() {
  n=0
  until f=$(r block call -b "$1" process '{}' 2>/dev/null | sed -n 's/.*"foreground":{"pid":\([0-9]*\).*/\1/p') && [ -n "$f" ]; do
    sleep 0.1; n=$((n + 1)); [ "$n" -lt 50 ] || { echo "no foreground in $1" >&2; exit 1; }
  done
  echo "$f"
}
due() { sql "UPDATE enrollment SET due=0,why=NULL WHERE id='$1'"; }

# The server: no environment of this session's, no agent's id among it.
env -i HOME="$work/home" PATH="$path" TERM=xterm-256color LANG=en_US.UTF-8 \
  "$real_rex" server run --listen "$server" --state-dir "$work/state" --restore=false > "$work/server.log" 2>&1 &
pid=$!
t=$(now)
until r whoami --json > /dev/null 2>&1; do
  sleep 0.1
  [ "$(perl -e "print $(now) - $t > 10 ? 1 : 0")" = 0 ] || { echo "rex server did not start" >&2; exit 1; }
done
sessions_at_start=$(r session ls --json | grep -c '"session_id"' || true)

var() { case "$1" in codex) echo CODEX_THREAD_ID ;; claude-code) echo CLAUDE_CODE_SESSION_ID ;; agy) echo ANTIGRAVITY_CONVERSATION_ID ;; esac; }
home() { case "$1" in codex) echo "$work/codex-home" ;; claude-code) echo "$work/claude" ;; agy) echo "$work/home/.gemini/antigravity-cli" ;; esac; }
mkdir -p "$work/codex-home" "$work/claude" "$work/home/.gemini/antigravity-cli"
report='{"fact":"read the delivered update","next":"take the next step","status":"ready"}'

# The payload of each bracketed paste in a receiver's bytes, and the
# Enters after: "<bytes> <enters>" per delivery, a line each.
pastes() { perl -0777 -ne 'while (/\e\[200~(.*?)\e\[201~(\r*)/sg) { print length($1), " ", length($2), "\n" }' "$1"; }

results=
ok=true
for engine in codex claude-code agy; do
  id=proof-$(printf '%s' "$engine" | tr -d -)
  conv=$engine-conversation-1
  out=$work/$engine.bytes
  : > "$out"
  cat > "$work/$engine.sh" <<EOF
#!/bin/sh
export PATH="$path"
export CREATE='"$binary" --db "$db" mandate create $id --key open --words Deliver --outcome Delivered --scope Samples --criterion Verify --next Start > "$work/$engine.created"'
exec perl "$repo/scripts/deliver-receiver.pl" $engine "\$$(var "$engine")" "$out" "$(home "$engine")"
EOF
  chmod +x "$work/$engine.sh"
  [ "$engine" = codex ] && printf '%s' "$conv" > "$work/codex-shows"
  created=$(r new "receiver $engine" --json --shell=none --cwd "$work/project" \
    --env "PATH=$path" --env "TRIAL=$db" --env "HOME=$work/home" --env "MT=$binary" --env "DB=$db" \
    --env "CODEX_HOME=$work/codex-home" --env "CLAUDE_CONFIG_DIR=$work/claude" \
    --env "$(var "$engine")=$conv" -- "$work/$engine.sh")
  block=$(printf '%s' "$created" | grep -o 'block:[^"]*' | head -1)
  [ "$engine" = codex ] && printf '%s' "$block" > "$work/codex-block"
  until_file "$work/$engine.created"
  bound=$(tr -d '\n' < "$work/$engine.created" | grep -o '"origin":{[^}]*}' | sed 's/^"origin"://' || true)
  mt runner enable "$id" > /dev/null
  calls() { grep -c " $block\$" "$work/deliver-calls" 2>/dev/null || true; }
  answer() { printf '%s' "$report" > "$out.answer"; n=0; until [ ! -e "$out.answer" ]; do sleep 0.1; n=$((n+1)); [ $n -lt 100 ] || break; done; }
  # Idle.
  t=$(now); idle=$(pass); idle_s=$(since "$t")
  sleep 0.5
  # A delayed answer: another runner pass first, then the answer, applied
  # once; repeated, and from another engine in the same block, refused.
  waited=$(pass)
  answer
  applied1=$(pass)
  repeat=$(cd "$work" && env REX_BLOCK="$block" "$(var "$engine")=$conv" "$binary" --db "$db" runner answer "$id" --turn "$(sql "SELECT MAX(turn) FROM attempts WHERE id='$id'")" --report "$report" > /dev/null 2>&1 && echo 0 || echo $?)
  other=CODEX_THREAD_ID; [ "$engine" = codex ] && other=CLAUDE_CODE_SESSION_ID
  cross=$(cd "$work" && env REX_BLOCK="$block" "$other=$conv" "$binary" --db "$db" runner answer "$id" --turn "$(sql "SELECT MAX(turn) FROM attempts WHERE id='$id'")" --report "$report" > /dev/null 2>&1 && echo 0 || echo $?)
  # Busy, with a draft left in its input: typed after the draft, once.
  touch "$out.busy"
  r block call -b "$block" write '{"data":"draft left by the person"}' > /dev/null
  due "$id"; t=$(now); busy=$(pass); busy_s=$(since "$t")
  rm -f "$out.busy"
  sleep 0.5
  answer; applied2=$(pass)
  # A conversation switched in the block: deferred, nothing typed.
  printf '%s' "$engine-conversation-2" > "$out.switch"
  if [ "$engine" = codex ]; then cp "$out.switch" "$work/codex-shows"; else kill -USR1 "$(front "$block")"; fi
  sleep 0.3
  before=$(calls)
  due "$id"; t=$(now); switched=$(pass); switched_s=$(since "$t")
  switched_calls=$(( $(calls) - before ))
  printf '%s' "$conv" > "$out.switch"
  if [ "$engine" = codex ]; then cp "$out.switch" "$work/codex-shows"; else kill -USR1 "$(front "$block")"; fi
  sleep 0.3
  # An outage: the server unreachable, deferred, nothing typed, not closed.
  mv "$sock/s" "$sock/away"
  before=$(calls)
  due "$id"; t=$(now); outage=$(pass); outage_s=$(since "$t")
  outage_calls=$(( $(calls) - before ))
  mv "$sock/away" "$sock/s"
  # A reply lost after its effect: uncertain, never typed again.
  touch "$work/lose"
  due "$id"; lost=$(pass)
  rm "$work/lose"
  due "$id"; after_lost=$(pass)
  turn=$(sql "SELECT MAX(turn) FROM attempts WHERE id='$id' AND outcome='uncertain'")
  mt runner resolve "$turn" > /dev/null
  # Two mandates in one conversation: one turn at a time.
  (cd "$work" && env REX_BLOCK="$block" "$(var "$engine")=$conv" CODEX_HOME="$work/codex-home" CLAUDE_CONFIG_DIR="$work/claude" HOME="$work/home" \
    "$binary" --db "$db" mandate create "$id-2" --key open --words Second --outcome Delivered --scope Samples --criterion Verify --next Start > /dev/null)
  mt runner enable "$id-2" > /dev/null
  due "$id"; due "$id-2"
  first=$(pass)
  second=$(pass)
  sleep 0.5
  answer; applied3=$(pass)
  due "$id"; due "$id-2"
  third=$(pass)
  sleep 0.5
  answer; applied4=$(pass)
  # Closed: stopped, nothing typed.
  r block close "$block" > /dev/null
  before=$(calls)
  due "$id"; due "$id-2"
  t=$(now); closed=$(pass); closed_s=$(since "$t")
  closed_calls=$(( $(calls) - before ))
  status=$(mt mandate show "$id" | grep -o '"status":"[a-z]*"' | head -1)
  status2=$(mt mandate show "$id-2" | grep -o '"status":"[a-z]*"' | head -1)
  sizes=$(sql "SELECT prompt_bytes FROM attempts a WHERE id IN ('$id','$id-2') AND outcome IN ('applied','answered','delivered','uncertain','resolved','progress') OR (id IN ('$id','$id-2') AND origin IS NOT NULL AND token IS NOT NULL) ORDER BY turn" | tr '\n' ' ')
  received=$(pastes "$out" | tr '\n' ',')
  enters=$(perl -0777 -ne 'print scalar(() = /\r/g)' "$out")
  drafted=$(grep -c "draft left by the person" "$out" || true)
  applied=$(cat "$out.answers" 2>/dev/null | grep -c '^0 ' || true)
  each=true
  printf '%s' "$bound" | grep -q '"state":"bound"' || each=false
  printf '%s' "$idle" | grep -q '"transport":"queued"' || each=false
  printf '%s' "$waited" | grep -q '"runner":"idle"' || each=false
  [ "$repeat" != 0 ] && [ "$cross" != 0 ] || each=false
  printf '%s' "$busy" | grep -q '"runner":"delivered"' || each=false
  printf '%s' "$switched" | grep -q '"runner":"deferred"' && [ "$switched_calls" = 0 ] || each=false
  printf '%s' "$outage" | grep -q '"runner":"deferred"' && [ "$outage_calls" = 0 ] || each=false
  printf '%s' "$lost" | grep -q '"runner":"uncertain"' || each=false
  printf '%s' "$after_lost" | grep -q '"runner":"idle"' || each=false
  printf '%s' "$first" | grep -q '"runner":"delivered"' || each=false
  printf '%s' "$second" | grep -q '"runner":"idle"' || each=false
  printf '%s' "$third" | grep -q '"runner":"delivered"' || each=false
  [ "$closed_calls" = 0 ] && [ "$status" = '"status":"stopped"' ] || each=false
  # Five deliveries typed (idle, busy, lost, two mandates): each paste once,
  # one Enter after it, no other Enter; four answers applied.
  [ "$(pastes "$out" | grep -c ' 1$')" = 5 ] && [ "$(pastes "$out" | wc -l | tr -d ' ')" = 5 ] && [ "$enters" = 5 ] || each=false
  [ "$applied" = 4 ] && [ "$drafted" = 1 ] || each=false
  [ "$each" = true ] || ok=false
  results="$results${results:+,}
 \"$engine\":{\"ok\":$each,\"block\":\"$block\",\"origin\":$bound,
  \"idle\":$idle,\"idle_seconds\":$idle_s,\"busy\":$busy,\"busy_seconds\":$busy_s,
  \"draft_left_then_typed_after_it\":$drafted,\"delayed_pass\":$waited,
  \"repeated_answer_exit\":$repeat,\"cross_engine_answer_exit\":$cross,
  \"switched\":$switched,\"switched_seconds\":$switched_s,\"switched_calls\":$switched_calls,
  \"outage\":$outage,\"outage_seconds\":$outage_s,\"outage_calls\":$outage_calls,
  \"lost_reply\":$lost,\"after_lost\":$after_lost,
  \"two_mandates\":[$first,$second,$third],
  \"closed\":$closed,\"closed_seconds\":$closed_s,\"closed_calls\":$closed_calls,\"mandate_after_close\":{$status},\"second_after_close\":{$status2},
  \"pastes_bytes_enters\":\"$received\",\"message_bytes\":\"$sizes\",\"enters\":$enters,\"answers_applied\":$applied,
  \"factorium_rex_calls\":$(calls)}"
done

# The negative control: a shell in front, its environment naming a Claude
# Code conversation; a real Claude Code record of that session exists, of a
# process outside the block. Bound unshown, deferred, nothing typed.
printf '{"pid":%s,"sessionId":"control-session","kind":"interactive"}' "$$" > "$work/claude/sessions/$$.json"
created=$(r new "shell control" --json --cwd "$work/project" --env "PATH=$path" --env "HOME=$work/home")
cblock=$(printf '%s' "$created" | grep -o 'block:[^"]*' | head -1)
sleep 1
r block call -b "$cblock" write "{\"data\":\"PATH=$path CLAUDE_CODE_SESSION_ID=control-session CLAUDE_CONFIG_DIR=$work/claude TRIAL=$db $binary --db $db mandate create proof-control --key open --words Control --outcome Delivered --scope Samples --criterion Verify --next Start > $work/control.created\\r\"}" > /dev/null
until_file "$work/control.created"
cbound=$(tr -d '\n' < "$work/control.created" | grep -o '"origin":{[^}]*}' | sed 's/^"origin"://' || true)
mt runner enable proof-control > /dev/null
before=$(grep -c " $cblock\$" "$work/deliver-calls" || true)
t=$(now); control=$(pass); control_s=$(since "$t")
control_calls=$(( $(grep -c " $cblock\$" "$work/deliver-calls" || true) - before ))
foreground=$(r block call -b "$cblock" process '{}' | sed -n 's/.*"foreground":{"pid":[0-9]*,[^}]*"name":"\([^"]*\)".*/\1/p')
printf '%s' "$cbound" | grep -q '"shown":false' || ok=false
printf '%s' "$control" | grep -q '"runner":"deferred"' && [ "$control_calls" = 0 ] || ok=false

sessions_at_end=$(r session ls --json | grep -c '"session_id"' || true)
launches=$(cat "$work/launches" 2>/dev/null | wc -l | tr -d ' ')
[ "$launches" = 0 ] || ok=false
servers=$(sort -u "$work/deliver-calls" | cut -d' ' -f1 | sort -u | tr '\n' ' ')
[ "$servers" = "$server " ] || ok=false
cat <<EOF
{"ok":$ok,"rex":"$("$real_rex" version 2>/dev/null | head -1)","factorium_rex":"$("$real_frex" --version 2>/dev/null)","server":"$server",
 "engines":{$results},
 "negative_control":{"foreground":"$foreground","origin":$cbound,"pass":$control,"seconds":$control_s,"factorium_rex_calls":$control_calls},
 "servers_named_to_factorium_rex":"$servers","rex_sessions":{"at_start":$sessions_at_start,"at_end":$sessions_at_end,"made_by_the_proof":4},
 "engines_started":$launches}
EOF
$ok
