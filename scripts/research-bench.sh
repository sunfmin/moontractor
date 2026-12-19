#!/bin/sh
# Research within exploration (docs/adr/0028) on one fixed workload, against
# the stand-ins and a controlled search fixture: a disposable store, Rex
# block and Codex thread, never a real engine, tracker, network, owner
# mandate or setting.
#
#   scripts/research-bench.sh BINARY STANDINS RESEARCH [HISTORY]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# factorium-rex, codex and factorium stand-ins of this revision. RESEARCH is
# public, local or evidence: public and local set `runner explore
# --research` (a binary from before has none, and is left as it is);
# evidence sets the policy evidence-only, where nothing is proposed and no
# research is eligible. HISTORY, when given, first adds that many finished
# attempts of 30 other mandates, 100 told questions and 50 conclusions to
# each: retained history.
#
# The workload, on a simulated clock of 24 hours, a pass every 5 minutes: an
# ongoing mandate, proactive, with two criteria, made in the block's
# conversation, follows the stand-in issue; its first turn names the open
# problem "routine alerts" (installed 0.1.20's action bench: 6 messages, 3
# routine) and waits for the installed tool past 1.0.0, which never comes.
# A turn told a research question answers it as an origin would: under
# public it runs the fixture's search, captured in `searches`, and cites
# what it read, rejecting the transfer; under local it reads nothing.
# Every other turn is answered unchanged. Every pass is a fresh process, so
# hour 12 to 24 is the same evidence after restarts. Prints one JSON
# object: messages typed, research questions told, searches and reads in
# each half, conclusions kept, answers refused, Rex, factorium and tool
# calls, models the runner itself started, prompt bytes, the store's growth
# and the wall milliseconds.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
research=$3
history=${4:-0}
work=$(mktemp -d "${TMPDIR:-/tmp}/research-bench.XXXXXX")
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
# The controlled search fixture: what a public search for alert grouping
# returns, recorded; each query is captured as the origin would send it.
search() { echo "$1" >> "$db.searches"; }
read_source() { echo "$1" >> "$db.reads"; }
sources='[{"url":"https://example.org/alerting/grouping","published":"v0.27, 2024-03","claim":"a burst of one kind pages once","bearing":"supports","basis":"documented"},{"url":"https://example.org/postmortems/grouping-hid-a-page","published":"2025-06-02","claim":"grouping held a page that needed action","bearing":"contradicts","basis":"documented"},{"url":"https://example.org/email/daily-digest","published":"2023-11","claim":"a digest batches a day","bearing":"incompatible","basis":"inferred"},{"url":"https://example.org/chat/group-threads","published":"2024-01","claim":"chats thread replies","bearing":"irrelevant","basis":"documented"}]'
await='installed:tool>1.0.0'
nothing='{"fact":"nothing new: the check still waits","next":"run the check once it can","status":"waiting","unchanged":true,"await":"'$await'"}'
answers=0
answer() {
  turn=$(last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)
  report=$nothing
  if last | grep -q 'research question tied to this work'; then
    if [ "$research" = public ]; then
      search "alert grouping burst"
      for u in $(printf '%s' "$sources" | jq -r '.[].url'); do read_source "$u"; done
      report=$(jq -nc --argjson n "$nothing" --argjson s "$sources" '$n + {research: {decision: "rejected", reason: "a wait window that groups a burst delays an ask mixed into it", access: "public", queries: ["alert grouping burst"], sources: $s, reopen_when: "asks are routed apart from grouping"}}')
    else
      report=$(jq -nc --argjson n "$nothing" '$n + {research: {decision: "rejected", reason: "nothing local keeps an ask apart from a group", access: "local", unknowns: "how other notifiers keep an ask apart", reopen_when: "public sources are allowed"}}')
    fi
  fi
  here mt runner answer self --turn "$turn" --report "$report" > /dev/null
  answers=$((answers + 1))
}
trace=
once() {
  got=$(mt runner once --wait --timeout 30 | jq -r .runner)
  trace="$trace $1:$got"
}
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
here mt mandate create self --key open --words "Validate the release across clients" \
  --outcome "Validated across clients" --scope Samples --criterion "Cross-client check" \
  --criterion Performance --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
once 0
here mt runner answer self --turn "$(last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9)" \
  --report '{"fact":"action-bench delivered 6 messages, 3 of them routine progress","next":"run the check once it can","status":"waiting","await":"'$await'","problem":"routine alerts"}' > /dev/null
once 0
case $research in
  evidence) mt runner explore self --policy evidence > /dev/null ;;
  *) mt runner explore self --policy proactive > /dev/null
     mt runner explore self --research "$research" > /dev/null 2>&1 || true ;;
esac
if [ "$history" -gt 0 ]; then
  sqlite3 "$db" "WITH RECURSIVE n(k) AS (SELECT 1 UNION ALL SELECT k+1 FROM n WHERE k<$history)
    INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,ended,outcome,retry)
    SELECT 100000+k, printf('m%02d',(k-1)%30), 1, 'j'||k, 1, 'act', 1000*k, 1000*k+5, 1000*k+900, 'unchanged', 0 FROM n;"
  sqlite3 "$db" "WITH RECURSIVE n(k) AS (SELECT 1 UNION ALL SELECT k+1 FROM n WHERE k<3000)
    INSERT INTO backlog(id,source,question,why,evidence,terms,value,cost,state,seen,told,turn)
    SELECT printf('m%02d',(k-1)%30), 'agent', 'question '||k||' of an older mandate', '', '', k||' mandate older question', 1, 1, 'tried', 1000*k, 1000*k, 100000+k FROM n;"
  sqlite3 "$db" "WITH RECURSIVE n(k) AS (SELECT 1 UNION ALL SELECT k+1 FROM n WHERE k<1500)
    INSERT INTO research(id,thread,question,terms,decision,reason,evidence,record,turn,at)
    SELECT printf('m%02d',(k-1)%30), 'problem '||k, 'how others solved problem '||k, k||' others problem solved', 'rejected', 'did not fit', 'open', '{\"decision\":\"rejected\",\"sources\":[{\"url\":\"https://example.org/'||k||'\"}]}', 100000+k, 1000*k FROM n;" 2>/dev/null || true
fi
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
  --arg research "$research" \
  --argjson history "$history" \
  --argjson messages "$(messages)" \
  --argjson asked "$(told 'research question tied to this work')" \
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
  '{research: $research, retained_attempts: $history, simulated_seconds: 86400, messages: $messages, research_questions: $asked, other_chosen_questions: $chosen, searches_first_12h: $searches1, reads_first_12h: $reads1, searches_after_restarts: $searches2, reads_after_restarts: $reads2, conclusions_kept: $kept, reports_refused: $refused, prompt_bytes: $prompt, answers_received: $answers, rex_calls: $rex, factorium_calls: $factorium, tool_probes: $tool, models_started_by_runner: $launches, store_growth_bytes: $growth, wall_ms: $ms}'
