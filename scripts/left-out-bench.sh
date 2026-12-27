#!/bin/sh
# What a reconsideration of more changes than it shows says of the rest
# (docs/adr/0065), against the stand-ins: a disposable store, Rex block,
# Codex thread and tracker, never a real engine, tracker or mandate.
#
#   scripts/left-out-bench.sh BINARY STANDINS [PREDATING]
#
# Five issues of a followed goal end closed, #100 to #104 of the stand-in
# checkout. Those numbered in PREDATING (default "104") land before an optimization
# is measured, the rest together at day 4, their answer naming nothing;
# passes, each a process, until day 9, and the tool awaited is installed at
# day 10. Prints one JSON object: the digest of the first question but for the turn
# it names, whether it says more landed, what its turn, read with no
# tracker on PATH, says it left out, the questions, the installation's
# messages, BINARY's calls, models and ms since the landing.
set -eu
binary=$1 standins=$(cd "$2" && pwd) predating=${3-104}
work=$(mktemp -d "${TMPDIR:-/tmp}/left-out-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/tool" <<'TOOL'
#!/bin/sh
echo "tool $(cat "$TRIAL.tool-version")"
TOOL
chmod +x "$work/bin/tool"
jq=$(command -v jq)
export PATH="$work/bin:$standins/../replay:$standins:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC HOME="$db.home"
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || true; }
asked() { grep -c 'Its last optimization took' "$db.queued.thread-a" 2>/dev/null || true; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
once() { got=$(mt runner once --wait --timeout 30 | "$jq" -r .runner); }
answer() { here mt runner answer self --turn "$(turn)" --report "$1" > /dev/null; }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
ms() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
quiet='{"fact":"nothing new","next":"run the check once it can","status":"waiting","unchanged":true,"await":"installed:tool>1.0.0"}'
# Event $1: the issues numbered $2 are closed, the others under way.
shows() {
  rows='[]'
  for i in 100 101 102 103 104; do
    f=$db.fixes.$i status=working
    echo Work > "$f.title"
    case " $2 " in *" $i "*) status=closed; echo "landed as ${i}abcd333333333333333333333333333333333" > "$f.reason" ;; esac
    echo "$status" > "$f.status"
    rows=$(echo "$rows" | "$jq" -c --argjson n "$i" --arg s "$status" '.+[{n:$n,s:$s}]')
  done
  echo "$rows" | "$jq" -c '{goal:7,of:length,name:"batch",state:"open",stuck:[],under_way:map(select(.s!="closed")|{issue:"fixes#\(.n)",at:"working"}),done:map(select(.s=="closed")|{issue:"fixes#\(.n)",finished:true})}' > "$db.goal"
  echo "$rows" | "$jq" -c --arg c "c$1" '{changes:([{kind:"goal",data:{goal:7}}]+map({kind:"issue",checkout:"fixes",number:.n})),cursor:$c}' > "$db.events"
}
first=
passes() {
  for quarter in 0 1 2 3; do
    clock $((1000000 + $1 * 86400000 + quarter * 900000))
    once
    if [ "$got" = delivered ]; then
      [ -n "$first" ] || ! last | grep -q 'Its last optimization took' || first=$(turn)
      [ "$first" != "$(turn)" ] || last > "$work/first"
      answer "$quiet"
      once
    fi
  done
}
echo 1.0.0 > "$db.tool-version"
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
shows 0 ""
here mt mandate create self --key open --words "Batch the reads" --outcome "The batch is faster" \
  --scope Samples --criterion "The batch is faster" --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source goal:7 --revision 1 > /dev/null
mt briefing tick > /dev/null
shows 1 "$predating"
mt briefing tick > /dev/null
once
answer "$(echo "$quiet" | "$jq" -c '.+{fact:"batched the reads",check:1,validation:"measurement",reference:"fixes bench",before:"2.0",after:"1.4",timing:"work",quality:"equal",unchanged:false}')"
once
passes 1
passes 2
rm -f "$db.rex-calls" "$db.tracker"
start=$(ms)
shows 2 "100 101 102 103 104"
for day in 4 5 6 7 8 9; do passes "$day"; done
took=$(($(ms) - start)) sent=$(messages)
details=$(PATH=/bin:/usr/bin "$binary" --db "$db" runner turn self --turn "$first")
echo 1.1.0 > "$db.tool-version"
clock $((1000000 + 10 * 86400000))
once
answer "$(echo "$quiet" | sed 's/1\.0\.0/1.1.0/')"
for i in 1 2 3; do once; done
printf '%s\n' "$details" | "$jq" -c --arg predating "$predating" --argjson ms "$took" \
  --arg digest "$(sed '/^↳/d' "$work/first" | shasum | cut -c1-8)" \
  --arg more "$(grep -o '[0-9]* more such changes* landed too' "$work/first" || true)" \
  --argjson questions "$(asked)" --argjson installed "$(($(messages) - sent))" \
  --argjson rex "$(count rex-calls)" --argjson tracker "$(count tracker)" --argjson models "$(count launches)" \
  '{predating:$predating,question:$digest,says:$more,left_out:(.changes_left_out.landed//null),questions:$questions,installation_messages:$installed,rex_calls:$rex,tracker_calls:$tracker,models:$models,ms:$ms}'
