#!/bin/sh
# tide-cli skeleton 36, aa24885c7bb2fd06: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# Writes the binary's version, stamped from moon.mod and git, into a
# generated .mbt: `0.1.0` at a commit tagged `v0.1.0`, otherwise
# `0.1.0+<commits>.g<commit>[.dirty]`. A set RELEASE_VERSION is the version
# instead: a release's build stamps its tag's (packaging/release.sh).
# Run by cmd/main's pre-build.
set -eu
mod=$1
out=$2
version=$(sed -n 's/^version = "\(.*\)"$/\1/p' "$mod")
dir=$(dirname "$mod")
if [ -n "${RELEASE_VERSION:-}" ]; then
    stamp=$RELEASE_VERSION
elif commit=$(git -C "$dir" rev-parse --short HEAD 2>/dev/null); then
    if [ "$(git -C "$dir" tag --points-at HEAD)" = "v$version" ] && [ -z "$(git -C "$dir" status --porcelain)" ]; then
        stamp=$version
    else
        stamp="$version+$(git -C "$dir" rev-list --count HEAD).g$commit"
        [ -z "$(git -C "$dir" status --porcelain)" ] || stamp="$stamp.dirty"
    fi
else
    stamp="$version+0.dirty"
fi
printf '///|\n/// The version, stamped when the binary was built.\nlet version : String = "%s"\n' "$stamp" > "$out"
