#!/bin/sh
# An independent review in a real Rex (docs/adr/0015): a disposable Rex
# server, session and origin block, the reviewer a stand-in of Codex, never a
# real engine, tracker, owner mandate or setting.
#
#   scripts/review-rex-proof.sh BINARY
#
# BINARY is a moontractor executable. The mandate is created inside the
# origin block, so `rex whoami` confirms it there; the origin's Codex is
# the one thing stood in for: its block runs a receiver
# (scripts/deliver-receiver.pl) that keeps what is typed into it, and its
# program and title are answered as Codex's (a `rex` wrapper, which also
# sends a call naming no server to the disposable one, as Rex names none to
# a block). What reaches the origin is typed by the real factorium-rex. A
# server of `rex server run` tells whoami no block's location: the wrapper
# fills it in from that server's `block inspect` of the block Rex named. Every other Rex call is the
# real one: `run`, `block ls`, `block inspect`, `block close`, `whoami`.
# The mandate is put in its review phase by SQL (two stalls, as the runner
# would). First the control: Rex refuses the launch (its session made
# unknown), and no reviewer starts. Then the review: one terminal, labelled,
# in the origin's session, that takes no focus, runs the reviewer stand-in,
# and is found by its label while it runs; its answer is applied once and
# reaches the origin once. Prints one JSON object of what it saw, the
# seconds of each step, and exits nonzero unless each held.
set -eu
binary=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/review-proof.XXXXXX")
# A Unix socket's path is short: its own directory under /tmp.
sock=$(mktemp -d /tmp/mtrx.XXXXXX)
server=unix://$sock/s
pid=
cleanup() {
  [ -n "$pid" ] && kill "$pid" 2>/dev/null && wait "$pid" 2>/dev/null
  rm -rf "$work" "$sock"
}
trap cleanup EXIT
db=$work/store.db
mkdir "$work/bin" "$work/project" "$work/codex-home"
real_rex=$(command -v rex)
real_frex=$(command -v factorium-rex)
# Rex, but for the origin block's program and title: those of a Codex
# showing thread-proof. A session made unknown while $work/refuse exists.
cat > "$work/bin/rex" <<EOF
#!/bin/sh
case "\$*" in
  *" block call -s "*" program_status {}")
    echo '{"records":[{"state":"idle","app":"codex","effective_app":"codex","owner":{"pid":100,"name":"codex"}}]}'; exit 0 ;;
  *" block call -s "*" title {}")
    echo '{"title":"thread-proof | proof","owner":{"pid":100,"name":"codex"}}'; exit 0 ;;
esac
if [ -e "$work/refuse" ]; then
  n=\$#
  for a in "\$@"; do
    case "\$a" in session:*) a=session:00000000-0000-7000-8000-000000000000 ;; esac
    set -- "\$@" "\$a"
  done
  shift "\$n"
fi
# A server of \`rex server run\` tells whoami no block's location, as the
# owner's default server does: it is filled in from that server's own
# inspection of the block Rex named to the caller.
case "\${REX_BLOCK:+in} \$* " in
  "in "*" whoami --json "*)
    who=\$("$real_rex" -S "$server" --autostart=false whoami --json) || exit \$?
    at=\$("$real_rex" -S "$server" --autostart=false block inspect "\$REX_BLOCK" --json) || exit \$?
    sid=\$(printf '%s' "\$at" | sed -n 's/^  "session_id": "\\([^"]*\\)".*/\\1/p')
    printf '%s' "\$who" | sed '\$d'
    printf ',"session_id":"%s","block_id":"%s"}\n' "\$sid" "\$REX_BLOCK"
    exit 0 ;;
esac
# The disposable server stands where the owner's default one would: Rex
# names no server to a block's process, so a call naming none is sent here.
case " \$* " in
  *" -S "*) exec "$real_rex" "\$@" ;;
  *) exec "$real_rex" -S "$server" "\$@" ;;
esac
EOF
# Codex: its exec is the reviewer stand-in, which records where it runs,
# takes two seconds, and answers; anything else is refused.
cat > "$work/bin/codex" <<EOF
#!/bin/sh
if [ "\$1" = exec ]; then
  echo "\$REX_BLOCK \$(pwd) \$CODEX_HOME" >> "$work/reviewer.log"
  out=; prev=
  for a in "\$@"; do [ "\$prev" = -o ] && out=\$a; prev=\$a; done
  sleep 2
  printf '%s' '{"fact":"read the evidence","review":"two unchanged results","hypothesis":"the cache hides the change","experiment":"a cold read","falsifier":"the same cold timing","next":"measure","status":"ready"}' > "\$out"
  exit 0
fi
exec "$repo/tests/standins/codex" "\$@"
EOF
ln -s "$real_frex" "$work/bin/factorium-rex"
chmod +x "$work/bin/rex" "$work/bin/codex"
export PATH="$work/bin:/bin:/usr/bin" TRIAL="$db"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_HOME
now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
since() { perl -e "printf '%.2f', $(now) - $1"; }
mt() { "$binary" --db "$db" "$@"; }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$1"; }

"$real_rex" server run --listen "$server" --state-dir "$work/state" --restore=false > "$work/server.log" 2>&1 &
pid=$!
t=$(now)
until "$real_rex" -S "$server" --autostart=false whoami --json > /dev/null 2>&1; do
  sleep 0.1
  [ "$(perl -e "print $(now) - $t > 10 ? 1 : 0")" = 0 ] || { echo "rex server did not start" >&2; exit 1; }
done
# The origin: a block whose process creates the mandate, then stays.
# Rex puts its own directory first on a block's PATH: the wrapper goes back
# in front.
cat > "$work/origin.sh" <<EOF
#!/bin/sh
export PATH="$work/bin:\$PATH"
"$binary" --db "$db" mandate create proof --key open --words Review --outcome Validated --scope Samples --criterion Verify --next Start > "$work/created.json"
exec perl "$repo/scripts/deliver-receiver.pl" codex thread-proof "$work/origin.bytes" "$work/codex-home"
EOF
chmod +x "$work/origin.sh"
created=$("$real_rex" -S "$server" --autostart=false new proof --json --shell=none --cwd "$work/project" \
  --env "PATH=$PATH" --env "TRIAL=$db" --env CODEX_THREAD_ID=thread-proof --env "CODEX_HOME=$work/codex-home" \
  -- "$work/origin.sh")
session=$(printf '%s' "$created" | sed -n 's/.*"session_id": "\([^"]*\)".*/\1/p' | head -1)
origin=$(printf '%s' "$created" | grep -o 'block:[^"]*' | head -1)
until [ -s "$work/created.json" ]; do sleep 0.1; done
mt runner enable proof > /dev/null
bound=$(grep -c '"state":"bound"' "$work/created.json" || true)
# Two stalls, as the runner would have judged them.
sql "UPDATE enrollment SET phase='review',stalls=2,due=0 WHERE id='proof'"

# The control: Rex refuses the launch.
touch "$work/refuse"
t=$(now)
control=$(mt runner once --wait --timeout 30)
control_s=$(since "$t")
rm "$work/refuse"
control_blocks=$("$real_rex" -S "$server" --autostart=false block ls -s "$session" --json | grep -c '"label": "moontractor review' || true)

# The review.
sql "UPDATE enrollment SET due=0 WHERE id='proof'"
t=$(now)
started=$(mt runner once --wait --timeout 30)
started_s=$(since "$t")
block=$(printf '%s' "$started" | sed -n 's/.*"block":"\(block:[^"]*\)".*/\1/p')
listed=$("$real_rex" -S "$server" --autostart=false block ls -s "$session" --json)
found=$(printf '%s' "$listed" | grep -A1 "\"block_id\": \"$block\"" | grep -c '"label": "moontractor review proof turn' || true)
find=$(mt runner status | grep -o '"find":"rex -S [^"]*"' | head -1)
until [ -s "$work/reviewer.log" ]; do sleep 0.1; done
ran_in=$(cut -d' ' -f1 "$work/reviewer.log")
ran_dir=$(cut -d' ' -f2 "$work/reviewer.log")
ran_home=$(cut -d' ' -f3 "$work/reviewer.log")
applied=
until printf '%s' "$applied" | grep -q '"runner":"reviewed"'; do
  applied=$(mt runner once --wait --timeout 30)
  [ "$(perl -e "print $(now) - $t > 60 ? 1 : 0")" = 0 ] || { echo "no answer applied: $applied" >&2; exit 1; }
  sleep 0.5
done
reviewed_s=$(since "$t")
delivered=$(mt runner once --wait --timeout 30)
sleep 0.5
told=$(grep -c "An independent review" "$work/origin.bytes" || true)
again=$(mt runner once --wait --timeout 30)
reviewers=$(grep -c "" "$work/reviewer.log")
launches=$("$real_rex" -S "$server" --autostart=false block ls -s "$session" --json | grep -c '"label": "moontractor review' || true)
real_project=$(cd "$work/project" && pwd -P)
ok=true
printf '%s' "$control" | grep -q '"runner":"unlaunched"' || ok=false
[ "$control_blocks" = 0 ] || ok=false
printf '%s' "$started" | grep -q '"runner":"reviewing"' || ok=false
[ "$found" = 1 ] && [ "$ran_in" = "$block" ] || ok=false
[ "$(cd "$ran_dir" && pwd -P)" = "$real_project" ] && [ "$ran_home" = "$work/codex-home" ] || ok=false
printf '%s' "$delivered" | grep -q '"runner":"delivered"' || ok=false
[ "$told" = 1 ] && [ "$reviewers" = 1 ] && [ "$launches" = 0 ] || ok=false
printf '%s' "$again" | grep -q '"runner":"idle"' || ok=false
cat <<EOF
{"ok":$ok,"rex":"$("$real_rex" version 2>/dev/null | head -1)","origin_bound":$bound,"origin_block":"$origin",
 "control":$control,"control_seconds":$control_s,"review_terminals_after_control":$control_blocks,
 "started":$started,"start_seconds":$started_s,"found_by_label_while_running":$found,"status_find":{$find},
 "reviewer_ran_in":"$ran_in","reviewer_dir_is_origin_dir":$([ "$(cd "$ran_dir" && pwd -P)" = "$real_project" ] && echo true || echo false),
 "reviewer_home_is_origin_home":$([ "$ran_home" = "$work/codex-home" ] && echo true || echo false),
 "applied":$applied,"launch_to_applied_seconds":$reviewed_s,"experiment":$delivered,
 "origin_told_review_times":$told,"reviewers_started":$reviewers,"review_terminals_left":$launches,"next_pass":$again}
EOF
$ok
