#!/bin/sh
# Reconsidering a change that landed after the last optimization
# (docs/adr/0044), on one fixed workload, against the stand-ins: a
# disposable store, Rex block, Codex thread and tracker, never a real
# engine, tracker, owner mandate or setting.
#
#   scripts/reconsider-bench.sh BINARY STANDINS CASE [SIZE [SAYS [SHA [FILLERS]]]]
#
# BINARY is a moontractor executable; STANDINS the directory of the rex,
# codex and adjacent ../replay fixtures of this revision. CASE:
# quiet (nothing lands), changed (the stand-in issue lands at day 4, after a long quiet
# spell), covered (it lands at 1:00, waking the turn, whose answer names
# it), irrelevant (it lands at 1:00, the optimization names another
# checkout and none is granted), filled (covered, then at 3:00 the owner
# reports FILLERS waits naming nothing, default 50, and the issue lands
# again as abcdef012345, the answer naming nothing: docs/adr/0048), partial
# (at 0:15 the issue lands as SHA, then again as abcdef012345, both open when
# the first reconsideration is asked, whose answer says SAYS, default
# "reran on SHA: 1.4 s still": docs/adr/0055), deferred (at day 4 the block is
# busy as the issue lands as SHA; 2 min later it lands again as abcdef012345,
# and 5 min after the first the block is free: docs/adr/0064). SIZE is small (default) or year: 105120
# kept reports of this mandate before its own (a year of 5-minute turns), and 50 other
# mandates' 20000 rows, in the store first. SAYS is what covered's answer
# says after the landing (default "checked app#1 with the batch: 1.4 s
# still"), so a reference to another issue or commit can be tried; SHA the
# commit the issue lands as (default 96ed321c7cc8).
# UPGRADE in the environment is the build that takes partial's store over at
# that answer: with SWITCH=before (default) it applies it, with after it finds it
# applied and the next question already chosen (docs/adr/0055).
#
# The workload: an ongoing mandate, proactive, one criterion, following
# the stand-in issue, made in the block's conversation; its first turn verifies the
# criterion by an optimization of the case "app bench healthy" (web for
# irrelevant), 2.0 s to 1.4 s, leaving the fallback path untested, and
# waits for the tool past 1.0.0, which never comes (covered: for the
# linked issue). Then 9 simulated days, a pass every 15 minutes for 2 days
# and hourly after, each a fresh process; every turn is answered "nothing
# new". Prints one JSON object: messages typed, reconsiderations among
# them and those naming the stand-in issue's landing; what the last pass did; Rex,
# tracker and tool calls (the child processes the runner started); models
# the runner itself started; the store's growth; the wall
# and CPU seconds of the 9 days; and, on the final store, the rows and
# bytes of this mandate's history and the SQLite steps of the
# reconsideration's three reads.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
case=$3
size=${4:-small}
sha=${6:-96ed321c7cc8}
said="checked app#1 with the batch: 1.4 s still"
[ "$case" = partial ] && said="reran on $sha: 1.4 s still"
says=${5:-$said}
fillers=${7:-50}
work=$(mktemp -d "${TMPDIR:-/tmp}/reconsider-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
cat > "$work/bin/tool" <<'EOF'
#!/bin/sh
echo tool >> "$TRIAL.tool-calls"
echo "tool 1.0.0"
EOF
chmod +x "$work/bin/tool"
export PATH="$work/bin:$standins/../replay:$standins:/bin:/usr/bin" TRIAL="$db" MOONTRACTOR_REPLAY=tracker TZ=UTC
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
export HOME="$db.home"
mt() { "$binary" --db "$db" "$@"; }
here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
sql() { sqlite3 -cmd ".timeout 10000" "$db" "$1"; }
clock() { sql "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
issue() {
  printf '{"checkout":"app","number":1,"status":"%s","reason":%s,"comments":[],"waits":[]}' "$2" "$3" > "$db.issue"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"c%s"}' "$1" > "$db.events"
}
told() { grep -c "$1" "$db.queued.thread-a" 2>/dev/null || true; }
last() { awk 'BEGIN{RS="\n-- queued --\n"} {m=$0} END{print m}' "$db.queued.thread-a"; }
turn() { last | tr ' ' '\n' | awk 'p{print; exit} $0=="--turn"{p=1}' | tr -dc 0-9; }
answer() { here mt runner answer self --turn "$(turn)" --report "$1" > /dev/null 2>&1 || true; }
once() { got=$(mt runner once --wait --timeout 30 | jq -r .runner); }
await='installed:tool>1.0.0'
case $case in covered|filled) await=linked ;; esac
nothing='{"fact":"nothing new: the check still waits","next":"run the check once it can","status":"waiting","unchanged":true,"await":"'$await'"}'
reply=$nothing
pass() {
  once
  if [ "$got" = delivered ]; then
    if [ "$case" = partial ] && last | grep -q 'Its last optimization took' && [ "$(told 'Its last optimization took')" = 1 ]; then
      answer "$(printf '%s' "$nothing" | jq -c --arg f "$says" '.fact=$f | .unchanged=false')"
      [ "${SWITCH:-before}" = after ] && once
      binary=${UPGRADE:-$binary}
    else
      answer "$reply"
    fi
    once
  fi
}
checkout=app
[ "$case" = irrelevant ] && checkout=web
echo block:a > "$db.rex-blocks"
echo thread-a > "$db.rex-thread.block:a"
issue 0 working null
here mt mandate create self --key open --words "Batch the reads" --outcome "The batch is faster" \
  --scope Samples --criterion "The batch is faster" --next Start --mode ongoing > /dev/null
if [ "$size" = year ]; then
  sql "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<105120) INSERT INTO history(seq,id,key,at,request,brief) SELECT -i,'self','y'||i,i,'{\"verb\":\"report\",\"fact\":\"turn '||i||' found nothing new on app\",\"next\":\"wait\"}',(SELECT brief FROM history WHERE id='self' AND seq>0 ORDER BY seq LIMIT 1) FROM n;
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<20000) INSERT INTO history(id,key,at,request,brief) SELECT 'other-'||(i%50),'k'||i,i,'{\"verb\":\"report\"}',(SELECT json_set(brief,'$.id','other-'||(i%50)) FROM history WHERE id='self' AND seq>0 ORDER BY seq LIMIT 1) FROM n;"
fi
clock 1000000
mt runner enable self > /dev/null
mt briefing follow self --source "app#1" --revision 1 > /dev/null
mt briefing tick > /dev/null
optimized=$(jq -nc --arg c "$checkout bench healthy, 37 turns" --arg a "$await" '{fact:"batched the reads: 2.0 s to 1.4 s at equal quality",next:"run the check once it can",status:"waiting",await:$a,check:1,validation:"measurement",reference:$c,before:"2.0",after:"1.4",timing:"work",quality:"equal",unknowns:"the fallback path without rex do"}')
reply=$optimized
pass
reply=$nothing
landing=
case $case in
  changed|deferred) landing=$((1000000 + 4 * 86400000)) ;;
  covered|irrelevant|filled) landing=$((1000000 + 3600000)) ;;
  partial) landing=$((1000000 + 900000)) ;;
esac
fill=
[ "$case" = filled ] && fill=$((1000000 + 3 * 3600000))
rm -f "$db.rex-calls" "$db.tracker" "$db.tool-calls" "$db.launches"
before=$(($(stat -f %z "$db") + $(stat -f %z "$db-wal" 2>/dev/null || echo 0)))
times > "$work/t0"; cpu0=$(awk "NR==2" "$work/t0")
start=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
at=$((1000000 + 900000))
end_at=$((1000000 + 9 * 86400000))
while [ "$at" -le "$end_at" ]; do
  if [ -n "$landing" ] && [ "$at" -ge "$landing" ]; then
    issue 1 landing null
    clock "$at"
    if [ "$case" = partial ]; then pass; else once; fi
    [ "$case" = deferred ] && echo working > "$db.rex-state.block:a"
    issue 2 closed "\"landed as $sha\""
    if [ "$case" = partial ]; then
      pass
      issue 3 landing null
      pass
      issue 4 closed '"landed as abcdef012345"'
    fi
    if [ "$case" = deferred ]; then
      once
      clock $((at + 60000))
      issue 3 landing null
      once
      clock $((at + 120000))
      issue 4 closed '"landed as abcdef012345"'
      once
      echo idle > "$db.rex-state.block:a"
      at=$((at + 300000))
    fi
    case $case in covered|filled) reply=$(jq -nc --arg f "$says" '{fact:$f,next:"run the check once it can",status:"waiting",await:"linked"}') ;; esac
    landing=
  fi
  if [ -n "$fill" ] && [ "$at" -ge "$fill" ]; then
    clock "$at"
    i=0
    while [ "$i" -lt "$fillers" ]; do
      rev=$(sql "SELECT json_extract(brief,'$.revision') FROM history WHERE id='self' AND brief IS NOT NULL ORDER BY seq DESC LIMIT 1")
      mt mandate report self --key "filler-$i" --revision "$rev" --fact "nothing new: the check still waits" \
        --next "run the check once it can" --status waiting > /dev/null
      i=$((i + 1))
    done
    reply=$nothing
    issue 3 landing null
    pass
    issue 4 closed '"landed as abcdef012345"'
    reply=$nothing
    fill=
  fi
  clock "$at"
  pass
  if [ "$at" -lt $((1000000 + 2 * 86400000)) ]; then at=$((at + 900000)); else at=$((at + 3600000)); fi
done
end=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000')
times > "$work/t1"; cpu1=$(awk "NR==2" "$work/t1")
after=$(($(stat -f %z "$db") + $(stat -f %z "$db-wal" 2>/dev/null || echo 0)))
secs() { printf '%s\n' "$1" | awk '{t=0; for(i=1;i<=2;i++){split($i,a,"m"); sub("s","",a[2]); t+=a[1]*60+a[2]} printf "%.2f", t}'; }
cpu=$(awk -v a="$(secs "$cpu0")" -v b="$(secs "$cpu1")" 'BEGIN{printf "%.2f", b-a}')
count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
steps() {
  printf '.stats on\n%s;\n' "$1" | sqlite3 "$db" 2>/dev/null | awk '/Virtual Machine Steps/{s+=$NF} END{print s+0}'
}
# The reconsideration's reads: before docs/adr/0048 the landings, the last
# work and the newest 50 reports; since, the landings with their coverage
# and the last work.
work_read="SELECT json_extract(request,'\$.verb') FROM history WHERE id='self' AND brief IS NOT NULL AND (json_extract(request,'\$.verb')='steer' OR (json_extract(request,'\$.verb')='report' AND json_extract(request,'\$.timing')='work')) ORDER BY seq DESC LIMIT 1"
if [ "$(sql "SELECT COUNT(*) FROM sqlite_master WHERE name='landings_open'")" = 1 ]; then
  # Since docs/adr/0069 the open landings of the checkouts it may be about.
  in="substr(topic,1,instr(topic,'#')-1)"
  reads=$(( $(steps "WITH RECURSIVE c(name) AS (SELECT (SELECT MIN($in) FROM landings WHERE id='self' AND covered=0) UNION ALL SELECT (SELECT MIN($in) FROM landings WHERE id='self' AND covered=0 AND $in>name) FROM c WHERE name IS NOT NULL) SELECT name FROM c WHERE name IS NOT NULL") \
    + $(steps "SELECT topic,sha FROM landings WHERE id='self' AND covered=0 AND $in='app' AND at>=0 ORDER BY at DESC,topic LIMIT 20") + $(steps "$work_read") ))
elif [ "$(sql "SELECT COUNT(*) FROM pragma_table_info('landings') WHERE name='covered'")" = 1 ]; then
  reads=$(( $(steps "SELECT topic,sha,at,covered FROM landings WHERE id='self' ORDER BY at DESC,topic LIMIT 20") + $(steps "$work_read") ))
else
  reads=$(( $(steps "SELECT topic,sha,at FROM landings WHERE id='self' ORDER BY at DESC,topic LIMIT 20") + $(steps "$work_read") \
    + $(steps "SELECT at,request FROM history WHERE id='self' AND brief IS NOT NULL AND json_extract(request,'\$.verb')='report' ORDER BY seq DESC LIMIT 50") ))
fi
jq -n \
  --arg case "$case" \
  --arg size "$size" \
  --argjson messages "$(told '^-- queued --$')" \
  --argjson reconsidered "$(told 'Its last optimization took')" \
  --argjson grounded "$(told 'app#1 (96ed321)')" \
  --arg last "$got" \
  --argjson rex "$(count rex-calls)" \
  --argjson tracker "$(count tracker)" \
  --argjson tool "$(count tool-calls)" \
  --argjson launches "$(count launches)" \
  --argjson growth "$((after - before))" \
  --argjson ms "$((end - start))" \
  --argjson cpu "$cpu" \
  --argjson rows "$(sql "SELECT COUNT(*) FROM history WHERE id='self'")" \
  --argjson bytes "$(sql "SELECT COALESCE(SUM(octet_length(request)+COALESCE(octet_length(brief),0)),0) FROM history WHERE id='self'")" \
  --argjson steps "$reads" \
  '{case: $case, size: $size, simulated_days: 9, messages: $messages, reconsiderations: $reconsidered, of_app_1: $grounded, last_pass: $last, rex_calls: $rex, tracker_calls: $tracker, tool_probes: $tool, models_started_by_runner: $launches, store_growth_bytes: $growth, wall_ms: $ms, cpu_s: $cpu, history_rows: $rows, history_bytes: $bytes, reconsider_read_steps: $steps}'
