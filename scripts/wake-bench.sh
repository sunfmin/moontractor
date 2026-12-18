#!/bin/sh
# Before and after of evidence-driven wakes and main sessions, on one fixed workload, against the
# stand-ins: never a real engine, tracker or owner mandate.
#
#   scripts/wake-bench.sh BINARY STANDINS
#
# BINARY is a moontractor executable; STANDINS the directory of the
# stablehand and factorium stand-ins it was tested with (for a binary from
# before, `git show <rev>:tests/standins/<name>` of its revision). Prints one
# JSON object: model calls, process starts, prompt bytes, the wake latency
# of a linked comment, the outcome, and the wall seconds of the run.
#
# The workload, on a simulated clock: an ongoing mandate follows one issue.
# At 0 s a comment wakes it and the agent waits, unchanged, with no timer;
# passes run each minute to 360 s (the first reproduction). At 400 s a
# second comment wakes it and the agent asks for a check in 21600 s. At
# 460 s a third comment publishes what it waits for (the second
# reproduction); passes run each minute to 760 s, then at 22000 s and a
# day later. A main turn that sees the third comment verifies the round;
# after it the agent waits, untimed, for a regression. A review and an
# experiment are answered as the issue's reproduction was.
set -eu
binary=$1
standins=$(cd "$2" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/wake-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
db=$work/store.db
mkdir "$work/bin"
# Each stablehand start is counted, and each prompt's bytes.
cat > "$work/bin/stablehand" <<EOF
#!/bin/sh
echo "\$1" >> "$db.procs"
if [ "\$1" = run ]; then
  cat > "$db.in"
  # The agent answers the phase it is asked in: a compliant review, an
  # experiment that changes nothing, else the workload's current reply.
  if grep -q '"phase":"review"' "$db.in"; then cp "$db.review" "$db.reply"
  elif grep -q '"phase":"experiment"' "$db.in"; then cp "$db.experiment" "$db.reply"
  else cp "$db.main" "$db.reply"; fi
  wc -c < "$db.in" | tr -d ' ' >> "$db.bytes"
  exec "$standins/stablehand" "\$@" < "$db.in"
fi
exec "$standins/stablehand" "\$@"
EOF
chmod +x "$work/bin/stablehand"
export PATH="$work/bin:$standins:/bin:/usr/bin" TRIAL="$db" STABLEHAND_CONFIG_DIR="$db.empty-home" TZ=UTC
mt() { "$binary" --db "$db" "$@"; }
clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
reply() {
  printf '%s\n' "$(jq -cn --arg t "$2" '{type:"item.completed",item:{type:"agent_message",text:$t}}')" > "$db.$1"
}
reply review '{"fact":"two unchanged waits","review":"the same artifacts were read twice","hypothesis":"the release is not out yet","experiment":"read the release list","falsifier":"R17 listed","status":"ready","next":"read the release list"}'
reply experiment '{"fact":"release list read","observation":"R17 not listed","next":"await the release","status":"waiting","unchanged":true}'

comment() {
  printf '{"checkout":"app","number":1,"status":"working","comments":[{"text":"%s"}],"waits":[]}' "$2" > "$db.issue"
  printf '{"changes":[{"kind":"issue","checkout":"app","number":1}],"cursor":"c%s"}' "$1" > "$db.events"
}
start=$(date +%s)
printf '{"checkout":"app","number":1,"status":"working","comments":[],"waits":[]}' > "$db.issue"
mt mandate create index --key open --words Review --outcome Validated --scope Samples \
  --criterion Verify --next Start --mode ongoing > /dev/null
clock 1000000
mt runner enable index > /dev/null
mt mandate report index --key wait --revision 1 --fact waiting --next "inspect build" --status waiting > /dev/null
mt briefing follow index --source "app#1" --revision 2 > /dev/null
mt briefing tick > /dev/null
latency=null
verified=null
trace=
calls() { cat "$db.effects" 2>/dev/null | wc -l | tr -d ' '; }
for s in 0 60 120 180 240 300 360 400 460 520 580 640 700 760 22000 108400; do
  at=$((1000000 + s * 1000))
  clock "$at"
  case $s in
    0) comment 1 "first build queued"
       reply main '{"fact":"build queued","next":"await the release","status":"waiting","unchanged":true}' ;;
    400) comment 2 "release R17 tagged"
         reply main '{"fact":"R17 tagged","next":"await R17 published","status":"waiting","wake_seconds":21600}' ;;
    460) comment 3 "release R17 published"
         reply main '{"fact":"R17 published and verified","next":"done","status":"ready","check":1,"validation":"observation","reference":"app#1","finish":true}' ;;
  esac
  before=$(calls)
  got=$(mt runner once --wait --timeout 15 | jq -r .runner)
  trace="$trace $s:$got"
  # Verified, the ongoing mandate watches for a regression: no timer.
  if [ "$got" = verified ] && [ "$verified" = null ]; then
    verified=$s
    reply main '{"fact":"R17 stays verified","next":"watch for a regression","status":"waiting","unchanged":true}'
  fi
  if [ "$(calls)" != "$before" ] && [ "$latency" = null ] && grep -q "R17 published" "$db.prompt"; then
    latency=$((s - 460))
  fi
done
end=$(date +%s)
outcome=$(mt mandate show index | jq -c '.mandate | {status, rounds, evidence: (.evidence | length)}')
jq -n --argjson calls "$(calls)" \
  --argjson procs "$(wc -l < "$db.procs" | tr -d ' ')" \
  --argjson runs "$(grep -c '^run$' "$db.procs" || true)" \
  --argjson bytes "$(paste -sd+ "$db.bytes" | bc)" \
  --argjson latency "$latency" \
  --argjson verified "$verified" \
  --argjson outcome "$outcome" \
  --argjson seconds "$((end - start))" \
  --arg trace "${trace# }" \
  '{passes: $trace, model_calls: $calls, process_starts: $procs, engine_starts: $runs, prompt_bytes: $bytes, wake_latency_s: $latency, verified_at_s: $verified, outcome: $outcome, wall_seconds: $seconds}'
