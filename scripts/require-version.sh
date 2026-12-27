#!/bin/sh
# tide-cli skeleton 60, 48d2330a18a86d00: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# Usage: scripts/require-version.sh TOOL MINIMUM
set -eu
said=$("$1" --version 2>&1) || said="no $1: $said"
has=$(printf '%s\n' "$said" | sed -nE "s/^$1 ([0-9]+\.[0-9]+\.[0-9]+).*/\1/p")
if [ -z "$has" ] || [ "$(printf '%s\n' "$2" "$has" | sort -t. -k1,1n -k2,2n -k3,3n | sed -n 1p)" != "$2" ]; then
    echo "gate: $1 check needs $1 $2 or newer, and this is: $said. Run brew upgrade sunfmin/tap/$1 (or brew install sunfmin/tap/$1)." >&2
    exit 1
fi
