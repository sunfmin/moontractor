#!/bin/sh
# Enables a mandate in a store a script drives pass by pass on the wall
# clock, starting no watcher: `runner enable` starts one, but not where a
# simulation holds the clock (docs/adr/0082), so it is held for that call.
#
#   scripts/enroll.sh BINARY DB ID
set -eu
clock() { sqlite3 -cmd ".timeout 10000" "$2" "$1"; }
clock "INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',$(date +%s)000)" "$2"
"$1" --db "$2" runner enable "$3" > /dev/null
clock "DELETE FROM store_config WHERE key='job_clock_ms'" "$2"
