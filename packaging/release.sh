#!/bin/sh
# tide-cli skeleton 60, b94aafd120dc4375: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# sendoff and the tap call build for the arm64 macOS binary and formula.
# The gate also checks the development version with dry. The version tag
# starts .github/workflows/release.yml, which calls binary and publish for
# the Linux and Windows archives. All three builds read the name from moon.mod.
set -eu
cd "$(dirname "$0")/.."

NAME=$(sed -n 's/^name = "\(.*\)"$/\1/p' moon.mod)
NAME=${NAME##*/}
# The formula's class: the name in CamelCase, as Homebrew names it.
CLASS=$(printf '%s\n' "$NAME" | awk -F- '{ for (i = 1; i <= NF; i++) printf "%s%s", toupper(substr($i, 1, 1)), substr($i, 2) }')
REPO=https://github.com/sunfmin/$NAME
ARCHS=arm64
MACOS_MIN=14.0
# The binary's version, written by cmd/main's pre-build. moon runs it again
# only when the stamp is missing (its input is moon.mod), so build removes a
# stamp that is not the one this build wants, and a release's build removes
# its own after: a development build on an unchanged tree reuses the last
# one.
STAMP=cmd/main/version.mbt

usage() {
    echo "usage: release.sh build <vX.Y.Z[-pre]> <outdir> | binary <vX.Y.Z[-pre]> <outdir> | publish <vX.Y.Z> <dir> | moon | dry [<outdir>]" >&2
    exit 2
}

# check_tag <tag> [pre]: a version tag vX.Y.Z (with pre, vX.Y.Z-<pre> too),
# or usage.
check_tag() {
    pattern='^v[0-9]+\.[0-9]+\.[0-9]+$'
    [ -z "${2:-}" ] || pattern='^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'
    printf '%s\n' "$1" | grep -Eq "$pattern" || usage
}

# binary <release or empty> <outdir> [target-dir]: `<name>` in <outdir>, or
# `<name>.exe` on Windows; answers (in $version) the version it says, and (in
# $bin) its path. An empty release builds the development form.
binary() {
    if [ -n "$1" ]; then export RELEASE_VERSION="$1"; else unset RELEASE_VERSION; fi
    rm -rf "$2"
    mkdir -p "$2"
    sh scripts/version.sh moon.mod "$2/version.mbt"
    cmp -s "$2/version.mbt" "$STAMP" || rm -f "$STAMP"
    rm -f "$2/version.mbt"
    built=$(moon build --target native --release ${3:+--target-dir "$3"} cmd/main) || {
        rm -f "$STAMP"
        exit 1
    }
    [ -z "$1" ] || rm -f "$STAMP"
    # On Windows moon names it `D:\...\main.exe`, its lines ending CRLF.
    exe=$(printf '%s\n' "$built" | tr -d '\r' | sed -En 's/^.* native +((\/|[A-Za-z]:).*main\.exe)$/\1/p')
    [ -f "$exe" ] || {
        echo "release: moon build named no main.exe: $built" >&2
        exit 1
    }
    bin=$2/$NAME
    case $(uname -s) in MINGW* | MSYS*) bin=$bin.exe ;; esac
    cp "$exe" "$bin"
    version=$("$bin" --version | tr -d '\r' | sed "s/^$NAME //")
    [ -z "$1" ] || [ "$version" = "$1" ] || {
        echo "release: $bin --version says '$NAME $version', not '$NAME $1'" >&2
        exit 1
    }
}

# described: answers (in $desc) moon.mod's `description`, the formula's
# desc, or refuses it, naming the rule it breaks: one English sentence of
# what the tool does for an agent, at most 80 characters (Homebrew's
# MAX_DESC_LENGTH), not starting with the tool's name, naming no way it is
# made (`binary`, `parses a command`), no period at its end.
described() {
    desc=$(sed -n 's/^description = "\(.*\)"$/\1/p' moon.mod)
    lower=$(printf '%s\n' "$desc" | tr '[:upper:]' '[:lower:]')
    if [ -z "$desc" ]; then
        broken="is empty"
    elif [ ${#desc} -gt 80 ]; then
        broken="is ${#desc} characters, more than Homebrew's 80"
    else
        case $lower in
        "$NAME"*) broken="starts with the tool's name" ;;
        *binary* | *"parses a command"*) broken="says how the tool is made ('binary', 'parses a command'), not what it does" ;;
        *.) broken="ends with a period" ;;
        *) return 0 ;;
        esac
    fi
    echo "release: moon.mod's description \"$desc\" $broken: write one English sentence of what $NAME does for an agent, at most 80 characters, not starting with its name, without 'binary' or 'parses a command', with no period at its end (tide-cli help release)" >&2
    exit 1
}

# for_agents: answers (in $agent) the formula's lines marking the tool an
# agent's, empty when it has no skill: `# audience: agent`, and `#
# agent-when:` the skill's description on one line, its one home being
# skills/<name>/SKILL.md's front matter. Refuses a skill whose description
# does not begin with `Use when` or exceeds 150 characters.
for_agents() {
    agent=
    skill=skills/$NAME/SKILL.md
    [ -f "$skill" ] || return 0
    # The front matter's description, its folded lines joined: a value on
    # its line, or under `>`/`|` and their variants, or quoted.
    when=$(awk '
        NR == 1 { if ($0 != "---") exit; next }
        $0 == "---" { exit }
        on && /^[^ \t]/ { exit }
        /^description:/ { on = 1; sub(/^description:[ \t]*/, ""); if ($0 ~ /^[>|][-+]?$/) next }
        on { sub(/^[ \t]+/, ""); sub(/[ \t]+$/, ""); if ($0 != "") { printf "%s%s", sep, $0; sep = " " } }
    ' "$skill" | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/")
    case $when in
    "Use when"*) ;;
    *)
        echo "release: $skill's description \"$when\" does not begin with 'Use when': say there when an agent should reach for $NAME, which the formula carries as its agent-when (tide-cli help release)" >&2
        exit 1
        ;;
    esac
    # One leading byte per UTF-8 character. Skip continuation bytes even
    # under the C locale, where wc -m and shell lengths can count bytes.
    characters=$(printf '%s' "$when" | LC_ALL=C tr -d '\200-\277' | wc -c)
    if [ "$characters" -gt 150 ]; then
        echo "release: $skill's description is $((characters)) characters. Keep it to 150 or fewer and move details into the body (tide-cli help release)." >&2
        exit 1
    fi
    agent="  # audience: agent
  # agent-when: $when
"
}

# build <release or empty> <outdir>: the macOS arm64 binary and the formula
# in <outdir>; answers (in $version) the version the binary says. An empty
# release builds the development form. The formula's desc and agent lines
# are checked first, before anything is built.
build() {
    described
    for_agents
    # moon reuses runtime objects across deployment targets. Keep both
    # build and dry apart from the host's ordinary native builds.
    export MACOSX_DEPLOYMENT_TARGET=$MACOS_MIN
    binary "$1" "$2" "_build/macos-$MACOS_MIN"
    archs=$(lipo -archs "$bin")
    [ "$archs" = "$ARCHS" ] || {
        echo "release: $bin holds '$archs', not '$ARCHS'" >&2
        exit 1
    }
    info=$(vtool -show-build "$bin")
    minos=$(printf '%s\n' "$info" | awk '$1 == "minos" { print $2 }')
    [ "$minos" = "$MACOS_MIN" ] || {
        echo "release: $bin has minos '$minos', expected $MACOS_MIN" >&2
        exit 1
    }
    # Even a link at the right minimum can carry thread_pool.o built for 26.
    imports=$(nm -u "$bin")
    if printf '%s\n' "$imports" | grep -qx '_posix_spawn_file_actions_addchdir'; then
        echo "release: $bin imports _posix_spawn_file_actions_addchdir, which requires macOS 26" >&2
        exit 1
    fi
    cat >"$2/$NAME.rb" <<FORMULA
class $CLASS < Formula
${agent}  desc "$desc"
  homepage "$REPO"
  version "$version"

  on_macos do
    depends_on arch: :arm64
    depends_on macos: :sonoma
    url "@URL@"
    sha256 "@SHA256@"
  end

  on_linux do
    on_arm do
      url "$REPO/releases/download/v$version/$NAME-$version-linux-arm64.tar.gz"
      sha256 "@LINUX_ARM64_SHA256@"
    end
    on_intel do
      url "$REPO/releases/download/v$version/$NAME-$version-linux-x86_64.tar.gz"
      sha256 "@LINUX_X86_64_SHA256@"
    end
  end

  def install
    bin.install "$NAME"
  end

  test do
    assert_equal "$NAME #{version}", shell_output("#{bin}/$NAME --version").strip
  end
end
FORMULA
    ruby -c "$2/$NAME.rb" >/dev/null
}

# publish <tag> <dir>: <dir>'s files and SHA256SUMS of them, the GitHub
# release <tag> of this repo ($GH_REPO), published.
publish() {
    (
        cd "$2"
        base=$NAME-${1#v}
        rm -f SHA256SUMS
        # The tap and Scoop both consume these names. Never publish a
        # partial matrix or accidentally include another tag's files.
        for archive in "$base-linux-arm64.tar.gz" "$base-linux-x86_64.tar.gz" "$base-windows-x86_64.zip"; do
            [ -s "$archive" ] || { echo "release: missing or empty $archive" >&2; exit 1; }
        done
        (set -- *; [ "$#" -eq 3 ]) || { echo "release: unexpected files in $2" >&2; exit 1; }
        sha256sum -- * >SHA256SUMS
        cat SHA256SUMS
        if gh release view "$1" >/dev/null 2>&1; then
            gh release upload "$1" --clobber -- *
        else
            gh release create "$1" --verify-tag --title "$NAME ${1#v}" \
                --notes "On Linux (x86_64 or arm64) and macOS $MACOS_MIN or later (arm64, signed and notarized), run \`brew install sunfmin/tap/$NAME\`. On Windows x64, extract the ZIP and run \`$NAME.exe --version\`. Check direct downloads against SHA256SUMS." \
                -- *
        fi
    )
    # An upload leaves a draft a draft: published here, on its tag.
    gh release edit "$1" --verify-tag --draft=false >/dev/null
}

# The publish runner needs only the tag name and the archives.
case "${1:-}" in
build | binary | dry | moon)
    . scripts/moon-path
    ;;
esac

case "${1:-}" in
build)
    [ $# -eq 3 ] || usage
    check_tag "$2" pre
    build "${2#v}" "$3"
    echo "release: built $NAME $version, $ARCHS, in $3, on $TIDE_CLI_MOON, moonc $TIDE_CLI_MOONC"
    exit 0
    ;;
binary)
    [ $# -eq 3 ] || usage
    check_tag "$2" pre
    binary "${2#v}" "$3"
    echo "release: built $bin, $NAME $version, on $TIDE_CLI_MOON, moonc $TIDE_CLI_MOONC"
    exit 0
    ;;
publish)
    [ $# -eq 3 ] || usage
    check_tag "$2"
    publish "$2" "$3"
    echo "release: published $NAME $2"
    exit 0
    ;;
moon)
    [ $# -eq 1 ] || usage
    moon version
    moonc -v
    echo "$MOON_HOME"
    exit 0
    ;;
dry)
    [ $# -le 2 ] || usage
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    out=${2:-$tmp/dist}
    build "" "$out"
    # +0.dirty: a repository with no commit yet, as `tide-cli new` leaves it.
    printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\+([0-9]+\.g[0-9a-f]+(\.dirty)?|0\.dirty)$' || {
        echo "release: $out/$NAME --version says '$version', not X.Y.Z+<commits>.g<commit>[.dirty] or X.Y.Z+0.dirty" >&2
        exit 1
    }
    echo "release: dry ok ($NAME $version, $ARCHS, $out; $TIDE_CLI_MOON, moonc $TIDE_CLI_MOONC)"
    exit 0
    ;;
*) usage ;;
esac
