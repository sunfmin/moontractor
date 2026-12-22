#!/bin/sh
# tide-cli skeleton 42, 18b36ef011239e28: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# The definition of "may land": the same wherever it runs
# (`tide-cli help gate`).
set -eu
cd "$(dirname "$0")"
start=$(date +%s)
# The toolchain MoonBit's default channel offers now, whatever the PATH of
# the shell that started it: scripts/moon-path finds or installs it, and
# fails unless it prints exactly the pair the channel names. Every step
# below runs on that one pair, which the gate names first.
. scripts/moon-path
echo "gate: $TIDE_CLI_MOON, moonc $TIDE_CLI_MOONC" >&2

moon fmt --check
# A warning is an error: a table's missing variant fails here.
moon check --deny-warn --target native
# Each C stub as Windows' build of the release reads it, which no host
# here builds before a cut: a POSIX-only header or call outside an
# `#ifndef _WIN32` block fails here, named by file and line
# (scripts/posix-only.sh).
scripts/posix-only.sh
# The pure packages' contracts, alone, before the tests.
moon prove
# Every scratch directory a test makes is gone after: one the tests leave
# (its maker ended) fails here, named (scripts/scratch-left.sh). They make
# them in a directory of this gate's own, so what a run beside it leaves,
# killed, is not counted.
# Those an earlier run left, ended by a signal (its limit) before its tests'
# defers ran, are removed first, and this run's as it ends, however it ends.
scripts/scratch-left.sh sweep
TIDE_CLI_SCRATCH=$(scripts/scratch-left.sh run)
export TIDE_CLI_SCRATCH
# Every process this run starts, each inheriting that directory, is ended
# before it returns, however it ends: a test's helper that leaves the
# session factorium ends with the gate (setsid), or a build tool that puts
# its compilers in groups of their own, would write into the checkout after
# it is gone (scripts/procs-left.sh). By the trap, and by a watcher in a
# session of its own, which a gate ended by a signal leaves running 5 s: a
# SIGKILL runs no trap, and a limit's misses what starts meanwhile.
watcher=$(scripts/procs-left.sh watch "$TIDE_CLI_SCRATCH" $$)
trap 'ended=$?; [ "$ended" -ge 128 ] || kill "$watcher" 2>/dev/null; scripts/procs-left.sh end "$TIDE_CLI_SCRATCH" $$ "$watcher"; scripts/scratch-left.sh sweep "$TIDE_CLI_SCRATCH"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
# The tests, the real binary's among them, run by slimfit in place of
# `moon test`: it holds the change to its baseline (`slimfit help
# factorium`).
slimfit check
scripts/scratch-left.sh check
# What a cut releases, built into a temporary directory, its formula checked
# (packaging/release.sh). First, as it renews a stale version stamp: the
# build after it then reuses cmd/main's, one release build per gate.
packaging/release.sh dry
moon build --target native --release
# The documents, each under its kind and within its budget.
docfit check
# Every tie truefit judges without the real system, in one run (`truefit
# check --help`): each stand-in found, under tests/standins/ or a directory
# truefit.toml's `[contract] standins` adds, declared and answering its
# cases; each promise an ADR makes checked by its test. A tool with neither
# passes. The real programs, the models and the simulations are none of it:
# `truefit next --all` names what they owe, at idle. A truefit older than
# 0.1.44, the first with `check`, is refused here naming the upgrade,
# never run in an older step's place.
truefit_said=$(truefit --version 2>&1) || truefit_said="no truefit: $truefit_said"
truefit_has=$(printf '%s\n' "$truefit_said" | sed -n 's/^truefit \([0-9]*\.[0-9]*\.[0-9]*\).*/\1/p')
if [ "$(printf '%s\n' 0.1.44 "$truefit_has" | sort -t. -k1,1n -k2,2n -k3,3n | sed -n 1p)" != 0.1.44 ]; then
    echo "gate: the step that judges truefit.toml needs truefit 0.1.44 or newer, and this is: $truefit_said. Upgrade it: brew upgrade sunfmin/tap/truefit (or brew install sunfmin/tap/truefit)." >&2
    exit 1
fi
truefit check
# Each model truefit.toml declares, and the traces that back it, checked
# here where no promotion stage checks them: no factorium.toml, or one whose
# `[gate] slow` names no script (`tide-cli help gate`). Both are read as it
# runs; the record it rewrites is regenerated.
if grep -q '^[[:space:]]*\[\[model\]\]' truefit.toml &&
    ! grep -q '^[[:space:]]*slow[[:space:]]*=.*\.sh' factorium.toml 2>/dev/null; then
    truefit model >/dev/null
fi
echo "gate: green in $(( $(date +%s) - start ))s" >&2
