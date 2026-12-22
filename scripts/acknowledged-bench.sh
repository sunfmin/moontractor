#!/bin/sh
# What an agent that names a met installation await again costs a mandate
# (docs/adr/0061):
#
#   scripts/acknowledged-bench.sh BEFORE AFTER STANDINS [LEGACY]
#
# BEFORE and AFTER are moontractor executables, STANDINS tests/standins. For
# each binary and each of installed:tool>1.0.0 and >=1.1.0, at once, in a
# store of its own: seven checks a simulated minute apart, each `runner once`
# (a restart), of tool 1.1.0 three times, 1.2.0 twice and 1.3.0 twice, every
# notice answered with the same await. Prints a JSON line each: the versions
# told, the checks, Rex calls, deliveries, reports applied after the first,
# and wall seconds. No model runs.
#
# With LEGACY, a build before 0.1.54, each case runs twice more: LEGACY
# delivers the first notice, and the build takes the store over with it
# `delivered` (it takes the answer) or `answered` (LEGACY took it, unapplied).
set -eu
before=$1
after=$2
standins=$(cd "$3" && pwd)
legacy=${4:-}
work=$(mktemp -d "${TMPDIR:-/tmp}/acknowledged-bench.XXXXXX")
trap 'rm -rf "$work"' EXIT
unset REX_BLOCK CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID CODEX_HOME
run() {
  binary=$1 await=$2 dir=$3 left=$5
  [ "$left" = fresh ] || binary=$legacy
  build=$1 at=1000000
  mkdir -p "$dir/bin"
  db=$dir/m.db applied=0
  printf '#!/bin/sh\necho x >> "%s.checks"\necho "tool $(cat "%s.tool-version")"\n' "$db" "$db" > "$dir/bin/tool"
  chmod +x "$dir/bin/tool"
  export PATH="$dir/bin:$standins:/bin:/usr/bin" TRIAL="$db" HOME="$dir"
  mt() { "$binary" --db "$db" "$@"; }
  here() { (export REX_BLOCK=block:a CODEX_THREAD_ID=thread-a CODEX_HOME="$db.codex-home"; "$@"); }
  clock() { sqlite3 -cmd ".timeout 10000" "$db" "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$1)"; }
  # One pass; a turn it delivers is answered with the await, and applied.
  pass() {
    out=$(mt runner once --wait --timeout 30)
    [ "$(printf '%s' "$out" | jq -r .runner)" = delivered ] || return 0
    [ "$left" != delivered ] || [ "$at" = 1000000 ] || binary=$build
    here mt runner answer self --turn "$(printf '%s' "$out" | jq .turn)" --report \
      "$(jq -nc --arg a "$await" '{fact:"nothing new",next:"verify the build",status:"waiting",unchanged:true,await:$a}')" > /dev/null
    applied=$((applied + 1))
    [ "$at" = 1000000 ] || binary=$build
    mt runner once --wait --timeout 30 > /dev/null
  }
  count() { cat "$db.$1" 2>/dev/null | wc -l | tr -d ' '; }
  echo 1.0.0 > "$db.tool-version"
  echo block:a > "$db.rex-blocks"
  echo thread-a > "$db.rex-thread.block:a"
  here mt mandate create self --key open --words Verify --outcome Verified --scope Samples --criterion Verify --next Start > /dev/null
  clock 1000000
  mt runner enable self > /dev/null
  pass
  rm -f "$db.checks" "$db.rex-calls" "$db.deliver-calls" "$db.queued.thread-a"
  applied=0 at=1000000
  start=$(perl -MTime::HiRes=time -e 'print time')
  for version in 1.1.0 1.1.0 1.1.0 1.2.0 1.2.0 1.3.0 1.3.0; do
    echo "$version" > "$db.tool-version"
    at=$((at + 60000))
    clock "$at"
    pass
  done
  seconds=$(perl -MTime::HiRes=time -e 'printf "%.1f", time-$ARGV[0]' "$start")
  told=$(sed -n 's/.*This host now has tool \([0-9.]*\):.*/\1/p' "$db.queued.thread-a" | jq -Rnc '[inputs]')
  receipts=$(sqlite3 "$db" "SELECT COUNT(*)-1 FROM history WHERE json_extract(request,'\$.verb')='report'")
  jq -nc --arg b "$4" --arg l "$left" --arg a "$await" --argjson told "$told" --argjson applied "$receipts" --argjson answered "$applied" \
    --argjson checks "$(count checks)" --argjson rex "$(count rex-calls)" --argjson typed "$(count deliver-calls)" --argjson s "$seconds" \
    '{build:$b,first_notice:$l,await:$a,told:$told,checks:$checks,rex_calls:$rex,deliveries:$typed,answered:$answered,applied:$applied,seconds:$s}'
}
n=0
for left in fresh ${legacy:+delivered answered}; do
  for await in 'installed:tool>1.0.0' 'installed:tool>=1.1.0'; do
    n=$((n + 1))
    (run "$before" "$await" "$work/before$n" before "$left") &
    (run "$after" "$await" "$work/after$n" after "$left") &
  done
done
wait
