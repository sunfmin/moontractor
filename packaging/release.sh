#!/bin/sh
# tide-cli skeleton 55, 16a0dbe6d32eecfc: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# One version of the tool this repository builds. macOS arm64 (tide-cli's
# ADR 0006): this repo builds it; sunfmin/homebrew-tap's release workflow,
# run with `archs=arm64`, signs, notarizes and publishes it. Linux and
# Windows (ADR 0019): the tag the cut pushes runs this repo's
# .github/workflows/release.yml, which builds each on a GitHub runner of its
# own with `release.sh binary` and publishes them as this repo's GitHub
# release. The tool's name is the last part of moon.mod's `name`, so
# tide-cli and every tool `tide-cli new` makes run this same script.
# factorium.toml's [cut] runs `packaging/release.sh prepare
# $FACTORIUM_VERSION` as its step and `wait` as its wait, off the host's
# heavy queue, in one worktree at the base's tip, then factorium tags what
# they left at HEAD (the tag the wait pushed, there already) and `brew
# upgrade`s the formula.
#
#   release.sh build <vX.Y.Z[-pre]> <outdir>
#                             on the toolchain scripts/moon-path names
#                             (MoonBit's default channel's, installed beside
#                             any other when this host has none), build
#                             cmd/main for native with the tag's version
#                             stamped (RELEASE_VERSION, read by
#                             scripts/version.sh; moon.mod is not edited),
#                             check it is arm64 and `<name> --version` says
#                             it: <outdir> holds `<name>` and the formula
#                             `<name>.rb`. The tap fills in the signed Mac
#                             URL and all three archive checksums. Signs
#                             nothing, needs no secret. Refuses first, before
#                             building, a moon.mod `description` the formula
#                             cannot carry (described, below), and a
#                             skills/<name>/SKILL.md whose description does
#                             not begin `Use when` (for_agents)
#   release.sh binary <vX.Y.Z[-pre]> <outdir>
#                             build's binary alone, on any host moon runs on
#                             (macOS arm64, Linux, Windows in Git Bash):
#                             <outdir> holds `<name>` (`<name>.exe` on
#                             Windows), checked to say `<name> X.Y.Z`; no
#                             arch check, no formula. What
#                             .github/workflows/release.yml runs on each
#                             runner
#   release.sh prepare <vX.Y.Z>
#                             the cut's part that uses this host: build at the
#                             tag's version, leaving in _build/cut what wait
#                             reads. Tags nothing, dispatches nothing
#   release.sh wait <vX.Y.Z>  the cut's part that waits, after prepare in the
#                             same tree at the same commit, building nothing:
#                             push the tag to origin, run the tap's
#                             release.yml on it and wait for that run, bounded
#                             (RELEASE_WAIT_LIMIT seconds from wait's start,
#                             default 2400); a failing `gh run list` / `gh run
#                             view` is asked again until then, and a run with
#                             a job GitHub never gave a runner, and none that
#                             ran and failed, is dispatched again. Exits 75
#                             (EX_TEMPFAIL), which factorium tries again by
#                             itself, when the limit is up and all that was
#                             wrong is that GitHub gave no runner: the last
#                             run lacked one; or a job of it waits for one and
#                             each that had one is green; or a run before it
#                             lacked one, which took the time it needed, and
#                             no job of it failed. Any other failure exits 1,
#                             a tag it could not take away among them.
#                             Prints a red run's annotations. Fails at once
#                             when this repo's own release run, which the tag
#                             it pushed started, ends red: no archive will
#                             come; prints its URL and failed steps. One that
#                             fails cancels the run it last dispatched, then
#                             deletes the GitHub release the tag it pushed
#                             made and takes away that tag; a green one leaves
#                             the tag, the one push that runs release.yml. On
#                             TERM it leaves the tag and the run while that
#                             run goes on or is green, else takes the tag, and
#                             its release, away. Publishes nothing from this
#                             host
#   release.sh cut <vX.Y.Z>   prepare, then wait, the limit counted from the
#                             cut's start: a release by hand, or a
#                             factorium.toml from before the two
#   release.sh publish <vX.Y.Z> <dir>
#                             <dir>'s archives and their SHA256SUMS, written
#                             there, as this repo's GitHub release <tag>:
#                             uploaded to it when it is there, a draft among
#                             it (a cut that failed after a publish took its
#                             tag away, and GitHub made the release a draft),
#                             made when it is not; then published, never
#                             left a draft, which no other repo's token sees.
#                             Neither step makes a tag origin lacks
#                             (--verify-tag). What release.yml's publish job
#                             runs
#   release.sh moon           the toolchain scripts/moon-path names, as build
#                             uses it, on this host: macOS arm64, Linux or
#                             Windows (Git Bash); prints `moon version`,
#                             `moonc -v` and its MOON_HOME, a line each. What
#                             a CI runner runs before the tests (tide-cli's
#                             ADR 0018), keeping the pair for its later steps
#   release.sh dry [<outdir>] what the gate runs: build at the development form
#                             X.Y.Z+<commits>.g<commit>[.dirty] (X.Y.Z+0.dirty
#                             before the first commit) into <outdir>
#                             (a temporary directory, removed after, when none
#                             is given),
#                             check the formula, publish nothing
set -eu
cd "$(dirname "$0")/.."

NAME=$(sed -n 's/^name = "\(.*\)"$/\1/p' moon.mod)
NAME=${NAME##*/}
# The formula's class: the name in CamelCase, as Homebrew names it.
CLASS=$(printf '%s\n' "$NAME" | awk -F- '{ for (i = 1; i <= NF; i++) printf "%s%s", toupper(substr($i, 1, 1)), substr($i, 2) }')
SLUG=sunfmin/$NAME
REPO=https://github.com/$SLUG
TAP=sunfmin/homebrew-tap
ARCHS=arm64
# The binary's version, written by cmd/main's pre-build. moon runs it again
# only when the stamp is missing (its input is moon.mod), so build removes a
# stamp that is not the one this build wants, and a release's build removes
# its own after: a development build on an unchanged tree reuses the last
# one.
STAMP=cmd/main/version.mbt

usage() {
    echo "usage: release.sh build <vX.Y.Z[-pre]> <outdir> | binary <vX.Y.Z[-pre]> <outdir> | prepare <vX.Y.Z> | wait <vX.Y.Z> | cut <vX.Y.Z> | publish <vX.Y.Z> <dir> | moon | dry [<outdir>]" >&2
    exit 2
}

# check_tag <tag> [pre]: a version tag vX.Y.Z (with pre, vX.Y.Z-<pre> too),
# or usage.
check_tag() {
    pattern='^v[0-9]+\.[0-9]+\.[0-9]+$'
    [ -z "${2:-}" ] || pattern='^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'
    printf '%s\n' "$1" | grep -Eq "$pattern" || usage
}

# toolchain: the one every build here runs on, which scripts/moon-path names:
# MoonBit's default channel's now, or the pair a caller that sourced it
# already holds (the gate, a CI runner's earlier step). publish builds
# nothing, and its runner has no toolchain.
toolchain() {
    . scripts/moon-path
}

# binary <release or empty> <outdir>: the binary in <outdir>, `<name>`, or
# `<name>.exe` on Windows; answers (in $version) the version it says, and (in
# $bin) its path. An empty release builds the development form.
binary() {
    if [ -n "$1" ]; then export RELEASE_VERSION="$1"; else unset RELEASE_VERSION; fi
    rm -rf "$2"
    mkdir -p "$2"
    sh scripts/version.sh moon.mod "$2/version.mbt"
    cmp -s "$2/version.mbt" "$STAMP" || rm -f "$STAMP"
    rm -f "$2/version.mbt"
    built=$(moon build --target native --release cmd/main) || {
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
# does not begin with `Use when`.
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
    binary "$1" "$2"
    archs=$(lipo -archs "$bin")
    [ "$archs" = "$ARCHS" ] || {
        echo "release: $bin holds '$archs', not '$ARCHS'" >&2
        exit 1
    }
    cat >"$2/$NAME.rb" <<FORMULA
class $CLASS < Formula
${agent}  desc "$desc"
  homepage "$REPO"
  version "$version"

  on_macos do
    depends_on arch: :arm64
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
                --notes "On Linux (x86_64 or arm64) and macOS (arm64, signed and notarized), run \`brew install sunfmin/tap/$NAME\`. On Windows x64, extract the ZIP and run \`$NAME.exe --version\`. Check direct downloads against SHA256SUMS." \
                -- *
        fi
    )
    # An upload leaves a draft a draft: published here, on its tag.
    gh release edit "$1" --verify-tag --draft=false >/dev/null
}

# The cut's state, which finish and stopped read. pushed: the tag this cut
# pushed, set before the push, as TERM may come as it ends, and cleared once
# the cut is green. dispatched: the last dispatch, `asked` of GitHub or
# answered `yes`, empty before the first. ended: how the run last dispatched
# ended, green or red, empty while it goes on. lost: what a cut that fails
# adds to its reason once a run had a job never given a runner. own_before:
# this repo's own release run on the tag newest before the push, as own_run
# answers it.
tmp='' own_before='' pushed='' dispatched='' ended='' run='' before='' lost=''

# finish: what the cut leaves when it ends. A run it asked for that has not
# completed is cancelled first, looked for once more when it was not seen
# yet (GitHub may have made it though `gh workflow run` failed), so it does
# not go on to fail on a tag taken away; then a tag this cut pushed is taken
# away, unless the cut is green (pushed cleared): that tag is the version's,
# which factorium tags on the same commit, and its one push runs release.yml.
# The release that push made is deleted before its tag: GitHub turns a
# release whose tag is gone into a draft, which the tap's mirror, seeing no
# draft, waits on when the next cut pushes the tag again. A tag it could not
# take away needs someone, so the cut exits 1, never no_room's 75.
finish() {
    trap '' TERM
    rm -rf "$tmp"
    if [ -n "$dispatched" ] && [ -z "$ended" ]; then
        [ -n "$run" ] || run=$(new_run) || run=
        echo "release: cancelling run ${run:-of $NAME $tag: none found in $TAP}" >&2
        [ -z "$run" ] || gh run cancel "$run" -R "$TAP" >&2 || true
    fi
    [ -n "$pushed" ] || return 0
    if gh release view "$tag" -R "$SLUG" >/dev/null 2>&1; then
        echo "release: deleting $SLUG's release $tag" >&2
        gh release delete "$tag" -R "$SLUG" --yes >&2 ||
            echo "release: $SLUG's release $tag is left: delete it before the next cut" >&2
    fi
    git push --quiet origin ":refs/tags/$tag" || {
        echo "release: could not take away origin's $tag: git push origin :refs/tags/$tag" >&2
        exit 1
    }
}

# stopped, on TERM, which factorium sends every process of the cut as its
# limit is up or its daemon stops, KILL 2s later: too short to cancel a run
# and take its tag away. So a run that goes on, or is green, is left with its
# tag, and factorium waits for the version the tag names. With no such run,
# none dispatched yet, one asked for that GitHub has not answered (2s cannot
# look for it) or the last one red, nothing would publish the tag: the tag
# goes first, then the release its push made, if it is there already.
stopped() {
    trap '' TERM
    if [ "$dispatched" = yes ] && [ "$ended" != red ]; then
        trap - EXIT
        rm -rf "$tmp"
        echo "release: stopped: $NAME $tag is left to its run, with its tag: https://github.com/$TAP/actions${run:+/runs/$run}" >&2
        exit 143
    fi
    trap - EXIT
    rm -rf "$tmp"
    if [ -n "$pushed" ]; then
        echo "release: stopped: taking away origin's $tag, which no run publishes" >&2
        git push --quiet origin ":refs/tags/$tag" || true
        ! gh release view "$tag" -R "$SLUG" >/dev/null 2>&1 ||
            gh release delete "$tag" -R "$SLUG" --yes >&2 || true
    fi
    exit 143
}

# push_tag <tag>: origin has <tag> on HEAD. factorium's own tag step after
# the cut accepts the tag on that same commit; a cut that fails takes it away
# again (finish).
push_tag() {
    head=$(git rev-parse HEAD)
    # An annotated tag's peeled line (^{}) comes after it: the last line is the commit.
    there=$(git ls-remote origin "refs/tags/$1" "refs/tags/$1^{}" | tail -n1 | cut -f1)
    if [ -z "$there" ]; then
        own_before=$(own_run)
        pushed=yes
        git push --quiet origin "$head:refs/tags/$1" || {
            pushed=
            exit 1
        }
    elif [ "$there" != "$head" ]; then
        echo "release: origin's $1 is on $there, not HEAD ($head)" >&2
        exit 1
    fi
}

# latest_run <tag>: the id of the newest run of the tap's release.yml on
# $NAME <tag>, or nothing.
latest_run() {
    gh run list -R "$TAP" --workflow release.yml --event workflow_dispatch --limit 50 \
        --json databaseId,displayTitle \
        --jq "[.[] | select(.displayTitle == \"$NAME $1\") | .databaseId] | max // empty"
}

# new_run: the id of the run last dispatched on $tag, the newest that is not
# $before, or nothing while there is none.
new_run() {
    newest=$(latest_run "$tag") || return
    [ "$newest" = "$before" ] || echo "$newest"
}

# own_run: this repo's newest release.yml run that a push of $tag started, as
# `<id> <url> <status> <conclusion>`, or nothing.
own_run() {
    gh run list -R "$SLUG" --event push --branch "$tag" \
        --json databaseId,displayTitle,status,conclusion,url \
        --jq "[.[] | select(.displayTitle == \"release $tag\")] | max_by(.databaseId) // empty
            | \"\(.databaseId) \(.url) \(.status) \(.conclusion)\""
}

# own_red: the run this cut's push started here ended, and not green, so the
# archives the tap waits for will not come; says which run, and its failed
# steps. A failing `gh run list` is no answer: it is asked again.
own_red() {
    [ -n "$pushed" ] && own=$(own_run) && [ "${own%% *}" != "${own_before%% *}" ] || return 1
    case $own in
    *" completed success") return 1 ;;
    *" completed "*) ;;
    *) return 1 ;;
    esac
    url=${own#* }
    echo "release: $NAME $tag's own release run ${url%% *} ended '${own##* }': no archive will come" >&2
    gh run view "${own%% *}" -R "$SLUG" --json jobs --jq '.jobs[]
        | select(.conclusion != "success" and .conclusion != "skipped")
        | "release: \(.name) ended \(.conclusion): " +
            ([.steps[] | select(.conclusion == "failure") | .name] | join(", "))' >&2 || true
}

# in_time: the cut's limit is not up.
in_time() {
    [ $(($(date +%s) - started)) -lt "$limit" ]
}

# dispatch: runs the tap's release.yml on $tag and waits for $run, its run.
# Asked first, answered after: a call that fails may have made the run all
# the same, which finish then looks for.
dispatch() {
    dispatched=asked ended='' run=''
    gh workflow run release.yml -R "$TAP" -f repo="$NAME" -f "tag=$tag" -f "archs=$ARCHS"
    dispatched=yes
    while :; do
        # A failing gh (seen: HTTP 500) is asked again, within the limit.
        run=$(new_run) || run=
        [ -z "$run" ] || break
        in_time || {
            echo "release: no release.yml run of $NAME $tag in $TAP after ${limit}s$lost" >&2
            exit 1
        }
        sleep 5
    done
    echo "release: waiting for https://github.com/$TAP/actions/runs/$run"
}

# run_jobs: $run's jobs, a line each: its id and how it went: `skipped`,
# `unstarted` (GitHub gave it no runner, and it ran no step), else the
# conclusion of a job that ran, `null` while it goes on. Nothing when 5 tries
# cannot read them.
run_jobs() {
    for _ in 1 2 3 4 5; do
        # Printed only once read: a failing `gh api` puts the error's body on
        # stdout.
        read_jobs=$(gh api "repos/$TAP/actions/runs/$run/jobs" \
            --jq '.jobs[] | "\(.id) \(if .conclusion != "skipped" and (.runner_id // 0) == 0 and (.steps | length) == 0
                then "unstarted" else .conclusion end)"') && {
            echo "$read_jobs"
            return
        }
        sleep 5
    done
}

# annotations <jobs>: what GitHub says of each job, a line each: the only
# reason there is for a job that never ran, which has no log.
annotations() {
    echo "$1" | while read -r job _; do
        [ -z "$job" ] || gh api "repos/$TAP/check-runs/$job/annotations" </dev/null \
            --jq '.[] | "release: " + .annotation_level + ": " + .message' || true
    done
}

# lacked_runner <jobs>: a job was never given a runner, and none that ran
# failed: one that ran is green, or was cancelled with its run's others.
lacked_runner() {
    echo "$1" | grep -q ' unstarted$' &&
        ! echo "$1" | grep -Eqv ' (unstarted|skipped|success|cancelled)$'
}

# awaits_runner <jobs>: a job waits for a runner, and each that had one is
# green.
awaits_runner() {
    echo "$1" | grep -q ' unstarted$' &&
        ! echo "$1" | grep -Eqv ' (unstarted|skipped|success)$'
}

# none_failed <jobs>: each job is green, goes on or waits for a runner.
none_failed() {
    ! echo "$1" | grep -Eqv ' (unstarted|skipped|success|null)$'
}

# no_room: the cut gives up only because GitHub gave it no runner. On 75
# (EX_TEMPFAIL) factorium tries the cut again, for hours before anyone hears
# of it, so no other failure ends here.
no_room() {
    echo "release: GitHub had no runner for $NAME $tag in ${limit}s: nothing to mend, cut it again later (exit 75)" >&2
    exit 75
}

# Every command but publish builds, or (moon) names the toolchain: it is
# resolved first, so each program the script runs after, `date` among them,
# is found on the PATH it leaves.
# Of where `prepare` leaves its mark for `wait`: the tag and the commit it
# built, in the tree both run in (factorium gives each its own TMPDIR).
MARK=_build/cut/of

# prepare: the host's part of the cut, a build at the tag's version, so a tag
# goes out only on a commit that builds at its version; marked for wait.
prepare() {
    rm -f "$MARK"
    build "${tag#v}" "$tmp/dist"
    mkdir -p "$(dirname "$MARK")"
    echo "$tag $(git rev-parse HEAD)" >"$MARK"
    echo "release: $NAME $tag is prepared: packaging/release.sh wait $tag tags and publishes it"
}

# wait: the tag pushed, the tap's release.yml run on it and waited for, run
# again while GitHub gives a job of it no runner. Builds nothing.
wait_for_tap() {
    [ "$(cat "$MARK" 2>/dev/null)" = "$tag $(git rev-parse HEAD)" ] || {
        echo "release: $NAME $tag is not prepared at this commit: packaging/release.sh prepare $tag" >&2
        exit 1
    }
    before=$(latest_run "$tag")
    push_tag "$tag"
    dispatch
    while :; do
        state=$(gh run view "$run" -R "$TAP" --json status,conclusion --jq '.status + " " + .conclusion') ||
            state="unknown (gh run view failed)"
        # Not beside a green run of the tap: that version is published.
        if [ "$state" != "completed success" ] && own_red; then
            case "$state" in completed*) ended=red ;; esac
            exit 1
        fi
        case "$state" in
        "completed success")
            ended=green
            break
            ;;
        completed*)
            ended=red
            jobs=$(run_jobs)
            annotations "$jobs" >&2
            # One that lacked a runner ends in failure; one cancelled in the queue
            # was stopped by someone, and is not run again.
            if [ "$state" = "completed failure" ] && lacked_runner "$jobs"; then
                lost="${lost:-; GitHub gave no runner to run} $run"
                if in_time; then
                    echo "release: run $run of $NAME $tag had a job never given a runner: running it again" >&2
                    before=$run
                    dispatch
                    continue
                fi
                echo "release: run $run of $NAME $tag ended '$state' after ${limit}s$lost" >&2
                no_room
            fi
            echo "release: run $run of $NAME $tag ended '$state'$lost" >&2
            gh run view "$run" -R "$TAP" --log-failed >&2 || true
            exit 1
            ;;
        esac
        in_time || {
            # Only a run read as going on: one GitHub did not answer for may
            # have been cancelled, and `waiting` is for someone's approval.
            no_runner=
            case "$state" in
            "queued "* | "in_progress "*)
                jobs=$(run_jobs)
                if awaits_runner "$jobs"; then
                    no_runner=yes
                    lost="${lost:-; GitHub gave no runner to run} $run"
                elif [ -n "$lost" ] && none_failed "$jobs"; then
                    # The runs lost before it took the time it needed.
                    no_runner=yes
                fi
                ;;
            esac
            echo "release: run $run of $NAME $tag still '$state' after ${limit}s: gh run view $run -R $TAP$lost" >&2
            [ -z "$no_runner" ] || no_room
            exit 1
        }
        sleep 15
    done
    pushed=
    echo "release: $NAME $tag is published ($(($(date +%s) - started))s)"
}

# Every command but publish and wait builds, or (moon) names the toolchain:
# it is resolved first, so each program the script runs after, `date` among
# them, is found on the PATH it leaves. wait builds nothing, and does no
# work of the host's: it asks no channel.
case "${1:-}" in build | binary | dry | moon | prepare | cut) toolchain ;; esac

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
prepare | wait | cut) [ $# -eq 2 ] || usage ;;
*) usage ;;
esac
check_tag "$2"
tag=$2
# The limit's start: wait's own, or the whole cut's.
started=$(date +%s)
# Room for two runs that lacked a runner (GitHub gives up after about 900s) and
# a green one (about 200s), and in `cut` the build.
limit=${RELEASE_WAIT_LIMIT:-2400}
tmp=$(mktemp -d)
trap finish EXIT
trap stopped TERM
case "$1" in
prepare) prepare ;;
wait) wait_for_tap ;;
cut)
    prepare
    wait_for_tap
    ;;
esac
