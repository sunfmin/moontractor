#!/bin/sh
# tide-cli skeleton 55, 0a6037dba9efafec: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# The scratch directories the tests leave (scratch/scratch.mbt makes and
# removes each one): gate.sh gives its tests a directory of its own for
# them before they run, and checks it after.
#
#   scratch-left.sh run             makes that directory in $base (below) and
#                                   prints it, for the gate to export as
#                                   TIDE_CLI_SCRATCH, where scratch.mbt then
#                                   makes its own. It is named as a scratch
#                                   directory is, its maker the gate: no
#                                   other run's sweep takes it while the
#                                   gate runs, and any does after
#   scratch-left.sh check           fails naming each entry of it whose
#                                   maker has ended. What another run left,
#                                   killed beside this gate, is not there
#   scratch-left.sh list            each of this user's entries there, or in
#                                   $base with no TIDE_CLI_SCRATCH, named as
#                                   scratch.mbt names one, one a line
#   scratch-left.sh sweep [<run>]   removes each entry of $base whose maker
#                                   has ended, naming it on stderr: what a
#                                   run ended by a signal (its limit) left,
#                                   as no defer of its tests ran; and <run>,
#                                   the directory of the gate that ends. All
#                                   leave $base at once, renamed into
#                                   _build/scratch-left, then are
#                                   removed: a limit's SIGKILL
#                                   follows its SIGTERM by 2 s, which
#                                   removing them one by one outlasts on a
#                                   loaded host. What one cut short left
#                                   there, the next removes. A directory
#                                   a killed test left without permission
#                                   to write it is given it first
#
# An entry's name is <prefix><name>.<pid>.<random>, the pid its maker's: one
# whose maker still runs is in use, and is not counted. A name that states no
# maker is not listed: whether one is still in use nothing says.
set -eu
cd "$(dirname "$0")/.."
prefix=$(sed -n 's/^pub let prefix : String = "\(.*\)"$/\1/p' scratch/scratch.mbt)
[ -n "$prefix" ] || {
    echo "scratch-left: no prefix in scratch/scratch.mbt" >&2
    exit 1
}
# Where scratch.mbt makes them under no gate, and each gate its own.
base=${XDG_CACHE_HOME:-${HOME:?}/.cache}/${prefix}scratch
# What stands where the path's name states its maker's pid.
maker() {
    set -- "${1%.*}"
    echo "${1##*.}"
}
# A glob, not find: find fails, naming it, on an entry another run removes
# while it reads the directory (24 of 300 runs beside a loop making and
# removing one entry, on 2026-12-15; this list, 0 of 300); a glob only names
# what it read, and -O asks each now.
list() {
    for path in "$1/$prefix"*.*.*; do
        pid=$(maker "$path")
        if [ -n "${pid##*[!0-9]*}" ] && [ -O "$path" ]; then echo "$path"; fi
    done | sort
}
# The paths read, each whose maker (the pid in its name) has ended and
# that is still there: asked after the maker, as a maker ending between
# the list and this (another run's test) has removed its own by then.
ended() {
    while IFS= read -r path; do
        kill -0 "$(maker "$path")" 2>/dev/null || [ ! -e "$path" ] || echo "$path"
    done
}
aside=_build/scratch-left
# Gives this user every permission on each directory under the paths that
# lacks one, before find enters it; the arguments may end in find's own
# (-maxdepth 0). Not `chmod -R`, which changes files too, and with them a hard
# link's file outside; find follows no symlink. What it cannot change, rm names.
open_dirs() {
    find "$@" -type d ! -perm -700 -exec chmod u+rwx {} \; 2>/dev/null || :
}
mount_of() { df -P "$1" | awk 'END { print $NF }'; }
case "${1:-}" in
run)
    mkdir -p "$base"
    mktemp -d "$base/${prefix}gate.$PPID.XXXXXXXX"
    ;;
list) list "${TIDE_CLI_SCRATCH:-$base}" ;;
check)
    [ -n "${TIDE_CLI_SCRATCH:-}" ] || {
        echo "scratch-left: TIDE_CLI_SCRATCH is not set: the gate exports what \`scripts/scratch-left.sh run\` prints, before its tests" >&2
        exit 2
    }
    left=$(list "$TIDE_CLI_SCRATCH" | ended)
    [ -z "$left" ] || {
        echo "scratch-left: the tests left these; make each with @scratch.with_dir, which removes it:" >&2
        printf '%s\n' "$left" >&2
        exit 1
    }
    ;;
sweep)
    run=${2:-}
    set --
    while IFS= read -r path; do
        [ -n "$path" ] || continue
        echo "scratch-left: removing $path, its maker ended" >&2
        set -- "$@" "$path"
    done <<LEFT
$(list "$base" | ended)
LEFT
    [ -z "$run" ] || set -- "$@" "$run"
    # On another file system a move is a copy, slower than removing.
    if [ $# -gt 0 ] && [ "$(mount_of "$base")" = "$(mount_of .)" ]; then
        mkdir -p "$aside"
        # macOS moves no directory its user may not write.
        open_dirs "$@" -maxdepth 0
        # One another sweep took first is gone: no failure of this one.
        mv "$@" "$aside/" 2>/dev/null || :
    fi
    open_dirs "$@" "$aside"
    rm -rf "$@" "$aside"
    ;;
*)
    echo "usage: scratch-left.sh run | check | list | sweep [<run>]" >&2
    exit 2
    ;;
esac
