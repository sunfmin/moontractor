#!/bin/sh
# A research question grounded on a product choice the work left open
# (docs/adr/0037), on one fixed workload, against the stand-ins and a
# controlled search fixture: a disposable store, Rex block and Codex
# thread, never a real engine, tracker, network, owner mandate or setting.
#
#   scripts/choice-bench.sh BINARY STANDINS CASE [RESEARCH]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. CASE is
# what every report names: choice (how a handoff shows it can be resumed,
# two options, on criterion 1, with the handoff test's evidence), wish (one
# option), settled (chosen) or none. RESEARCH is public (default) or local.
#
# The workload, on a simulated clock of 24 hours, a pass every 5 minutes: an
# ongoing mandate, proactive, with one criterion, made in the block's
# conversation, follows the stand-in issue; its first turn verifies the
# criterion, names no problem, no lead and no timing, and waits for the
# owner. A turn told a research question answers it as an origin would:
# under public it runs the fixture's search, captured in `searches`, cites
# what it read and rejects the transfer; under local it reads nothing.
# Every other turn repeats the first report, unchanged. Every pass is a
# fresh process, so hour 12 to 24 is the same evidence after restarts.
# Prints one JSON object: messages typed, choice questions told, searches
# and reads in each half, conclusions kept, answers refused, Rex, factorium
# and tool calls, models the runner itself started, prompt bytes, the
# store's growth and the wall milliseconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
research=${4:-public}
work=$(mktemp -d "${TMPDIR:-/tmp}/choice-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/tool" <<'EOF'
#!/bin/sh
echo tool >> "$TRIAL.tool-calls"
echo "tool 1.0.0"
EOF
chmod +x "$work/bin/tool"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
export HOME="$db.home"
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
messages() { grep -c '^-- queued --$' "$db.queued.thread-a" 2>/dev/null || echo 0; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
# The controlled search fixture: what a public search for showing that
# work can be resumed returns, recorded; each query is captured as the
# origin would send it.
search() { echo "$1" >> "$db.searches"; }
read_source() { echo "$1" >> "$db.reads"; }
sources='[{"url":"https://example.org/sync/resume-banner","published":"2025-02","claim":"interrupted transfers show a resume action beside the item","bearing":"supports","basis":"documented"},{"url":"https://example.org/editor/session-restore","published":"v4.2","claim":"an editor restores the last session silently at start","bearing":"incompatible","basis":"documented"}]'
options='["a resume command in the handoff message","a resumable state in status"]'
case $case in
  choice) choice='{"decide":"how a handoff shows that the work can be resumed","options":'$options',"criterion":1,"evidence":"handoff test 3 passed; its message names no way to resume"}' ;;
  wish) choice='{"decide":"make resuming nicer","options":["make resuming nicer"],"criterion":1,"evidence":"handoff test 3 passed"}' ;;
  settled) choice='{"decide":"how a handoff shows that the work can be resumed","options":'$options',"criterion":1,"evidence":"handoff test 3 passed; its message names no way to resume","chosen":"a resumable state in status"}' ;;
  none) choice=null ;;
  *) echo "CASE is choice, wish, settled or none" >&2; exit 2 ;;
esac
first=$(jq -nc --argjson c "$choice" '{fact:"handoff test 3 passed: a new session picked up the brief",next:"wait for the owner",status:"waiting",check:1,validation:"test",reference:"tests/handoff.sh",await:"owner"} + (if $c == null then {} else {choice:$c} end)')
nothing=$(jq -nc --argjson f "$first" '$f + {unchanged:true}')
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
answers=0
answer() {
  report=$nothing
  if last | grep -q 'research question tied to this work'; then
    if [ "$research" = public ]; then
      search "resume interrupted transfer indicator"
      for u in $(printf '%s' "$sources" | jq -r '.[].url'); do read_source "$u"; done
      report=$(jq -nc --argjson n "$nothing" --argjson s "$sources" '$n + {research: {decision: "rejected", reason: "a resume action beside an item suits a list; a handoff message has no item", access: "public", queries: ["resume interrupted transfer indicator"], sources: $s, chose_because: "people looked beside the item", costs: "one more action per item", transfers: "naming the resume step where the person already looks", reopen_when: "a person is seen to miss the resume step"}}')
    else
      report=$(jq -nc --argjson n "$nothing" '$n + {research: {decision: "rejected", reason: "the local notes show no place a person looks first", access: "local", unknowns: "where people look to resume", reopen_when: "public sources are allowed"}}')
    fi
  fi
  here mt runner answer self --turn "$(turn)" --report "$report" > /dev/null
  answers=$((answers + 1))
}
once() { got=$(mt runner once --wait --timeout 30 | jq -r .runner); }
pass() {
  once "$1"
  if [ "$got" = delivered ]; then
    answer
    once "$1"
  fi
}
size() { echo $(($(stat -f %z "$db") + $(stat -f %z "$db-wal" 2>/dev/null || echo 0))); }
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
printf '{"checkout":"app","number":1,"status":"working","reason":null,"comments":[],"waits":[]}' > "$db.issue"
printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"c0"}' > "$db.events"
here mt mandate create self --key open --words "Hand off the work to a new session" \
  --outcome "A new session resumes the work" --scope Samples --criterion "A new session resumes the work" \
  --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
once 0
here mt runner answer self --turn "$(turn)" --report "$first" > /dev/null
once 0
mt runner explore self --policy proactive > /dev/null
mt runner explore self --research "$research" > /dev/null 2>&1 || true
rm -f "$db.rex-calls" "$db.tracker" "$db.tool-calls" "$db.searches" "$db.reads"
before=$(size)
start=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
s=300
half_searches=0
half_reads=0
while [ "$s" -le 86400 ]; do
  clock $((1000000 + s * 1000))
  pass "$s"
  if [ "$s" -eq 43200 ]; then
    half_searches=$(count searches)
    half_reads=$(count reads)
  fi
  s=$((s + 300))
done
end=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
after=$(size)
told() { grep -c "$1" "$db.queued.thread-a" 2>/dev/null || true; }
q() { sqlite3 "$db" "$1" 2>/dev/null || echo 0; }
jq -n \
  --arg case "$case" \
  --arg research "$research" \
  --argjson messages "$(messages)" \
  --argjson asked "$(told 'left a choice open')" \
  --argjson chosen "$(told "a question from this mandate's own evidence")" \
  --argjson searches1 "$half_searches" \
  --argjson reads1 "$half_reads" \
  --argjson searches2 "$(( $(count searches) - half_searches ))" \
  --argjson reads2 "$(( $(count reads) - half_reads ))" \
  --argjson kept "$(q "SELECT COUNT(*) FROM research WHERE id='self'")" \
  --argjson refused "$(q "SELECT COUNT(*) FROM attempts WHERE id='self' AND outcome='rejected'")" \
  --argjson prompt "$(q "SELECT COALESCE(SUM(prompt_bytes),0) FROM attempts WHERE id='self'")" \
  --argjson answers "$answers" \
  --argjson rex "$(count rex-calls)" \
  --argjson factorium "$(count tracker)" \
  --argjson tool "$(count tool-calls)" \
  --argjson launches "$(count launches)" \
  --argjson growth "$((after - before))" \
  --argjson ms "$((end - start))" \
  '{case: $case, research: $research, simulated_seconds: 86400, messages: $messages, choice_questions: $asked, other_chosen_questions: $chosen, searches_first_12h: $searches1, reads_first_12h: $reads1, searches_after_restarts: $searches2, reads_after_restarts: $reads2, conclusions_kept: $kept, reports_refused: $refused, prompt_bytes: $prompt, answers_received: $answers, rex_calls: $rex, factorium_calls: $factorium, tool_probes: $tool, models_started_by_runner: $launches, store_growth_bytes: $growth, wall_ms: $ms}'
