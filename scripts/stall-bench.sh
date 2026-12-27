#!/bin/sh
# Whether the stalls counted by one build are the same ones to the next
# (docs/adr/0070), against the stand-ins: a disposable store, Rex block,
# Codex thread and tracker, never a real engine, tracker or mandate.
#
#   scripts/stall-bench.sh STANDINS BINARY WAKES [BINARY WAKES]...
#
# One proactive mandate follows the stand-in issue and awaits a tool past the
# one installed. Each BINARY, a moontractor executable, in turn opens the store
# and is woken by WAKES, a letter each, a minute apart, every pass and answer a
# process of its own:
#   i  a later version is installed, its report measures nothing
#   v  a later version is installed, its report measures it
#   c  a person comments on the followed issue, its report moves nothing
#   p  a person comments, the report proves the check anew
# After a letter, `~` has its report await the issue, not a later version, and
# `.` leaves a lead it opens untold, to the next BINARY.
# A lead the wakes open is answered as nothing new. Last, one more version
# is installed, passed over three times and measured. Prints one JSON object:
# the stalls counted before that version, by source, the leads told and of
# what, the messages, that version's own, Rex calls, version probes, models
# and ms.
set -eu
standins=$(cd "$1" && pwd)
shift
work=$(mktemp -d "${TMPDIR:-/tmp}/stall-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/tool" <<'TOOL'
#!/bin/sh
echo tool >> "$TRIAL.tool-calls"
echo "tool $(cat "$TRIAL.tool-version")"
TOOL
chmod +x "$work/bin/tool"
jq=$(command -v jq)
export PATH="$work/bin:$standins/../replay:$standins:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC HOME="$db.home"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$((1000000 + $1 * 60000)))"; }
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || true; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
once() { got=$(mt runner once --wait --timeout 30 | "$jq" -r .runner); }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
ms() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
comment() {
  printf '{"checkout":"app","number":1,"status":"working","reason":null,"comments":[%s],"waits":[]}' "$2" > "$db.issue"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"c%s"}' "$1" > "$db.events"
}
# The report that gives $1, its next step the same, past the version installed.
report() {
  printf '{"next":"verify each release as it is installed","status":"waiting","await":"%s",%s}' "${await:-installed:tool>$(cat "$db.tool-version")}" "$1"
}
# Answers the turn told with $1, applied by the next pass.
answer() {
  here mt runner answer self --turn "$(turn)" --report "$(report "$1")" > /dev/null
  once
}
# One pass that delivers, its answer $1.
wake() {
  once
  if [ "$got" != delivered ]; then echo "wake $k gave $got" >&2; exit 1; fi
  answer "$1"
}
idle='"fact":"nothing measured"'
measured() { printf '"fact":"tool %s is installed: %s bytes"' "$(cat "$db.tool-version")" $((5183104 + k)); }
leads() {
  once
  while [ "$got" = delivered ]; do
    answer "$idle"
    once
  done
}
binary=$1 k=0 await= w=
echo 1.0.0 > "$db.tool-version"
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
comment 0 ""
here mt mandate create self --key open --words "Verify each release" --outcome "Releases are trusted" \
  --scope Samples --criterion "Each release works" --next Start --mode ongoing > /dev/null
clock 0
mt runner enable self > /dev/null
mt briefing follow self --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
mt runner explore self > /dev/null
wake '"fact":"tool 1.0.0 is installed: 5183104 bytes"'
rm -f "$db.rex-calls" "$db.tool-calls"
start=$(ms) ran= notes=
while [ $# -gt 0 ]; do
  binary=$1 wakes=$2
  shift 2
  ran="$ran $("$binary" --version | sed 's/.* //'):$wakes"
  case $w in *.) leads ;; esac
  for w in $(echo "$wakes" | sed 's/[a-z][~.]*/& /g'); do
    k=$((k + 1))
    clock "$k"
    await=
    case $w in *~*) await=linked ;; esac
    case $w in
      i* | v*) echo "1.$k.0" > "$db.tool-version" ;;
      *)
        notes="$notes${notes:+,}$(printf '{"by":"owner","text":"any news? %s","at":%s}' "$k" "$k")"
        comment "$k" "$notes"
        mt briefing tick > /dev/null ;;
    esac
    case $w in
      v*) wake "$(measured)" ;;
      p*) wake '"fact":"it works for round '"$k"'","check":1,"validation":"test","reference":"runs/'"$k"'"' ;;
      *) wake "$idle" ;;
    esac
    await=
    case $w in *.) ;; *) leads ;; esac
  done
done
signals=$(mt runner status self | "$jq" -c '[.. | .signals? // empty | .[] | select(.kind=="stalled")] | unique | map({key:.key,value:.samples}) | from_entries')
before=$(messages) k=$((k + 1))
echo "1.$k.0" > "$db.tool-version"
clock "$k"
wake "$(measured)"
for _ in 1 2 3; do once; done
"$jq" -nc --arg ran "${ran# }" --argjson stalled "$signals" \
  --argjson leads "$(grep -o 'woken by new evidence ([^)]*)' "$db.queued.thread-a" | sed 's/.*(\(.*\))/\1/' | "$jq" -Rn '[inputs]')" \
  --argjson messages "$(messages)" --argjson later "$(($(messages) - before))" \
  --argjson rex "$(count rex-calls)" --argjson probes "$(count tool-calls)" --argjson models "$(count launches)" \
  --argjson ms "$(($(ms) - start))" \
  '{ran:$ran,stalled:$stalled,leads:$leads,messages:$messages,later_build_messages:$later,rex_calls:$rex,version_probes:$probes,models:$models,ms:$ms}'
