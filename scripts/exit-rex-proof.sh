#!/bin/sh
# An agent's exit and a runner's rest (docs/adr/0084), in a real Rex: a
# disposable server with three blocks opened as a person opens one, each its
# login shell, a client run in it by typing its command.
#
#   scripts/exit-rex-proof.sh BINARY
#
# BINARY is a moontractor executable. Real: Rex, its blocks, their shells
# and terminals, `ps`, `lsof`, the runner's process. Simulated: the client,
# a program that keeps the session file Claude Code keeps, and delivery,
# counted and never typed. One client stays idle in front, one is suspended
# behind its shell, one exits. After 75 s the mandates of the first two are
# stopped. Prints one JSON object: each origin's state then, the seconds
# from the exit to its binding's end (null: still bound), the seconds from
# the last stop until the runner's process was gone (null: still there 25 s
# later), its job's status, messages typed, and the rex calls made in the
# 75 s and in 5 s after the end.
set -eu
proof=exit-proof
. "$(dirname "$0")/rex-proof-lib.sh"
mkdir -p "$work/claude/sessions" "$work/count"
cat > "$work/count/rex" <<EOF
#!/bin/sh
echo "\$*" >> "$work/rex-calls"
case "\$*" in
  *" block call -s "*" -b "*" write "*)
    echo "\$9" >> "$work/typed"
    exec perl -MJSON::PP -MEncode -e 'print encode_json({bytes_written => length(encode_utf8(decode_json(\$ARGV[0])->{data}))})' "\${11}" ;;
esac
exec "$work/bin/rex" "\$@"
EOF
cat > "$work/bin/client" <<EOF
#!/bin/sh
printf '{"pid":%s,"sessionId":"%s"}' "\$\$" "\$1" > "$work/claude/sessions/\$\$.json"
echo "\$\$" > "$work/\$1.pid"
exec sleep 600
EOF
chmod +x "$work/count/"* "$work/bin/client"
export PATH="$work/count:/bin:/usr/bin:/usr/sbin"
touch "$work/rex-calls" "$work/typed"
until_file() { n=0; until [ -s "$1" ]; do sleep 0.1; n=$((n + 1)); [ "$n" -lt 150 ] || { echo "no $1" >&2; exit 1; }; done; }
lines() { wc -l < "$1" | tr -d ' '; }
type_into() { r block call -b "$1" write "{\"data\":\"$2\"}" > /dev/null; }
state() { sql "SELECT state||CASE WHEN ended IS NULL THEN '' ELSE ' ended' END FROM origins WHERE id='$1' ORDER BY serial DESC LIMIT 1"; }

proof_serve "$work/bin:/bin:/usr/bin"
for id in idle suspended exited; do
  block=$(r new "$id" --json --cwd "$work/project" | grep -o 'block:[^"]*' | head -1)
  printf '%s' "$block" > "$work/$id.block"
  sleep 1
  type_into "$block" "$work/bin/client $id\\r"
  until_file "$work/$id.pid"
  as() { (cd "$work/project" && env REX_BLOCK="$block" CLAUDE_CODE_SESSION_ID="$id" CLAUDE_CONFIG_DIR="$work/claude" "$binary" --db "$db" "$@"); }
  as mandate create "$id" --key open --words Follow --outcome Followed --scope Samples --criterion Verify --next Start > /dev/null
  as runner enable "$id" > /dev/null
  n=0
  until [ -n "$(sql "SELECT 1 FROM attempts WHERE id='$id' AND outcome='delivered'")" ]; do
    sleep 0.1; n=$((n + 1)); [ "$n" -lt 200 ] || { echo "no turn for $id" >&2; exit 1; }
  done
  as runner answer "$id" --turn "$(sql "SELECT MAX(turn) FROM attempts WHERE id='$id'")" \
    --report '{"fact":"read it","next":"wait","status":"waiting"}' > /dev/null
done
job=$(sql "SELECT MAX(id) FROM jobs WHERE status='running'")
runner=$(sql "SELECT runner FROM jobs WHERE id=$job")
: > "$work/rex-calls"
type_into "$(cat "$work/suspended.block")" '\u001a'
type_into "$(cat "$work/exited.block")" '\u0003'
gone=$(now)
exited_s=null
while [ "$(perl -e "print $(now) - $gone < 75 ? 1 : 0")" = 1 ]; do
  if [ "$exited_s" = null ] && [ -n "$(sql "SELECT 1 FROM origins WHERE id='exited' AND ended IS NOT NULL")" ]; then exited_s=$(since "$gone"); fi
  sleep 0.2
done
watch_calls=$(lines "$work/rex-calls")
states=$(for id in idle suspended exited; do printf '"%s":"%s",' "$id" "$(state "$id")"; done)
for id in idle suspended; do
  mt mandate stop "$id" --key end --revision 2 > /dev/null
done
t=$(now)
ended_s=null
while [ "$(perl -e "print $(now) - $t < 25 ? 1 : 0")" = 1 ]; do
  if ! kill -0 "$runner" 2>/dev/null; then ended_s=$(since "$t"); break; fi
  sleep 0.1
done
status=$(sql "SELECT status FROM jobs WHERE id=$job")
: > "$work/rex-calls"
sleep 5
printf '{"origins":{%s},"exit_to_parked_s":%s,"stop_to_gone_s":%s,"job":"%s","typed":%s,"rex_calls_75s":%s,"rex_calls_after":%s}\n' \
  "${states%,}" "$exited_s" "$ended_s" "$status" "$(lines "$work/typed")" "$watch_calls" "$(lines "$work/rex-calls")"
if [ "$ended_s" = null ]; then mt runner stop > /dev/null; fi
for id in idle suspended; do kill "$(cat "$work/$id.pid")" 2>/dev/null || true; done
