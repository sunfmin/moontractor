# What the Rex proofs share (scripts/deliver-rex-proof.sh,
# scripts/review-rex-proof.sh), sourced after `set -eu` with $1 the
# moontractor executable and $proof the proof's name: a work directory
# removed as the proof ends, a disposable Rex server (`proof_serve`), and
# in $work/bin a rex wrapper that
# - answers Codex's program and title (simulated) for the block
#   $work/codex-block names, any block while none is named, showing the
#   thread $work/codex-shows names, while that file exists;
# - names an unknown session in place of each session while $work/refuse
#   exists, as Rex refuses one;
# - fills in the block whoami names, from the server's own inspection of
#   the block REX_BLOCK names: a `rex server run` server names none;
# - sends a call naming no server to the disposable one, as Rex names none
#   to a block's process.
binary=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/$proof.XXXXXX")
# A Unix socket's path is short: its own directory under /tmp.
sock=$(mktemp -d "${TMPDIR:-/tmp}/mtrx.XXXXXX")
server=unix://$sock/s
pid=
cleanup() {
  [ -n "$pid" ] && kill "$pid" 2>/dev/null && wait "$pid" 2>/dev/null
  rm -rf "$work" "$sock"
}
trap cleanup EXIT
db=$work/store.db
mkdir -p "$work/bin" "$work/project" "$work/home" "$work/codex-home"
real_rex=$(command -v rex)
cat > "$work/bin/rex" <<EOF
#!/bin/sh
case "\$*" in
  *" block call -s "*" -b "*" write "*)
    echo "\$2 \$9" >> "$work/deliver-calls"
    if [ -e "$work/lose" ]; then "$real_rex" "\$@" > /dev/null 2>&1; exit 0; fi ;;
  *" block call -s "*" -b "*" program_status {}"|*" block call -s "*" -b "*" title {}")
    if [ -e "$work/codex-shows" ] && { [ ! -e "$work/codex-block" ] || printf '%s' "\$*" | grep -q "\$(cat "$work/codex-block")"; }; then
      case "\$*" in
        *program_status*) echo '{"records":[{"state":"idle","app":"codex","effective_app":"codex","owner":{"pid":100,"name":"codex"}}]}' ;;
        *) printf '{"title":"%s | proof","owner":{"pid":100,"name":"codex"}}\n' "\$(cat "$work/codex-shows")" ;;
      esac
      exit 0
    fi ;;
esac
if [ -e "$work/refuse" ]; then
  n=\$#
  for a in "\$@"; do
    case "\$a" in session:*) a=session:00000000-0000-7000-8000-000000000000 ;; esac
    set -- "\$@" "\$a"
  done
  shift "\$n"
fi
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
chmod +x "$work/bin/rex"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME CLAUDE_CONFIG_DIR
now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
since() { perl -e "printf '%.2f', $(now) - $1"; }
mt() { "$binary" --db "$db" "$@"; }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$1"; }
r() { "$real_rex" -S "$server" --autostart=false "$@"; }

# proof_serve PATH: the disposable server, its blocks' PATH the one given,
# and no environment of this session's, no agent's id among it.
proof_serve() {
  env -i HOME="$work/home" PATH="$1" TERM=xterm-256color LANG=en_US.UTF-8 \
    "$real_rex" server run --listen "$server" --state-dir "$work/state" --restore=false > "$work/server.log" 2>&1 &
  pid=$!
  t=$(now)
  until r whoami --json > /dev/null 2>&1; do
    sleep 0.1
    [ "$(perl -e "print $(now) - $t > 10 ? 1 : 0")" = 0 ] || { echo "rex server did not start" >&2; exit 1; }
  done
}
