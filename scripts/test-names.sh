#!/bin/sh
# tide-cli skeleton 38, 8bd1140a1af68c83: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# The suite's tests, one name per line as `moon test -v` names them: the
# listing truefit.toml's `[promises] tests` runs, for `truefit check`.
# MoonBit has no command that lists tests without running them all, so each
# name is read from the sources git knows (committed or not, ignored files
# aside): `test "<name>"` and `async test "<name>"` at a line's start, but
# those marked `#skip`. Nothing is built or run: the gate's `slimfit check`
# runs the tests. Any failure (no git, an unreadable file) exits nonzero.
set -eu
cd "$(dirname "$0")/.."
sources=$(git ls-files --cached --others --exclude-standard -- '*.mbt' '*.mbt.md')
[ -n "$sources" ] || exit 0
IFS='
'
set -f
# shellcheck disable=SC2086 # one path per line, no globbing
awk '
    FNR == 1 { skip = 0 }
    /^#skip/ { skip = 1; next }
    /^(async[ \t]+)?test[ \t]+"/ {
        if (!skip && match($0, /"([^"\\]|\\.)*"/)) {
            name = substr($0, RSTART + 1, RLENGTH - 2)
            gsub(/\\"/, "\"", name)
            gsub(/\\\\/, "\\", name)
            print name
        }
        skip = 0
        next
    }
    /^[ \t]*$/ || /^[ \t]*\/\// || /^#/ { next }
    { skip = 0 }
' $sources
