#!/bin/sh
# tide-cli skeleton 42, 53cbcfd9a7cb19bd: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# The processes a gate run started that outlive it: gate.sh ends them all
# before it returns, green, red or ended by a signal, so none writes into its
# checkout after, a landing's worktree factorium removes as the gate ends.
#
#   procs-left.sh end <run> [<gate> [<spare>]]
#                                     ends, at once, every process run <run>
#                                     started that still runs, <gate>'s
#                                     descendants among them, but <spare> and
#                                     its own, naming them on stderr; answers
#                                     once none is left
#   procs-left.sh watch <run> <gate>  starts, in a session of its own, the
#                                     watcher, and prints its pid: once the
#                                     process <gate> has ended, it runs `end
#                                     <run>` every 0.25 s for 5 s, then
#                                     ends. A gate that returns ends it (its
#                                     EXIT trap, by that pid); one ended by a
#                                     signal leaves it to run, as a gate
#                                     ended by SIGKILL runs no trap, and a
#                                     limit's KILL, 2 s after its TERM, may
#                                     leave what started meanwhile
#
# <run> is the gate's own scratch directory, exported as TIDE_CLI_SCRATCH
# (scripts/scratch-left.sh run): every process the gate starts inherits it.
# What factorium ends with the gate's session is not all of them
# (2026-12-18: a removed landing worktree of tide-xcode written 19 s after):
# - a test's helper may start a process in a session of its own (setsid),
#   and with it what that process builds;
# - Swift Build starts each compiler in a process group of its own and with
#   an environment of its own, so a `swift-build` ended by SIGKILL, or by a
#   signal to its group, leaves its compilers running, their parent init,
#   writing into the package's .build for seconds after; one that got TERM
#   goes on compiling, and starts compilers after the session was listed to
#   KILL it, which no KILL reaches.
# So a process is the run's when its environment holds TIDE_CLI_SCRATCH=<run>
# (on macOS ps reads it of every program but Apple's own, /bin/sh among the
# ones it reads; on Linux /proc), when it descends from <gate>, when its
# parent is the run's, or when it is an orphan (its parent init) whose
# command names this checkout. This script, what it runs and what runs it
# are not.
# Each found is stopped first, so it starts no other and none is reparented
# while they are listed, then killed; listed again until none is found.
set -u
cd "$(dirname "$0")/.." || exit
root=$(pwd -P)

# The pids whose environment holds exactly TIDE_CLI_SCRATCH=$1, one a line.
marked() {
    if [ -r /proc/self/environ ]; then
        for env in /proc/[0-9]*/environ; do
            tr '\0' '\n' <"$env" 2>/dev/null | grep -qxF "TIDE_CLI_SCRATCH=$1" || continue
            pid=${env#/proc/}
            echo "${pid%/environ}"
        done
    else
        # The environment, after each command, only where the marker is.
        ps -E -ww -ax -o pid=,command= 2>/dev/null |
            awk -v mark="TIDE_CLI_SCRATCH=$1" '{
                at = index($0, " " mark)
                if (at) {
                    next_char = substr($0, at + 1 + length(mark), 1)
                    if (next_char == "" || next_char == " ") print $1
                }
            }'
    fi
}

# The pids of run $1's processes, one a line; $2 the gate, if it runs; $3 a
# process spared, with its descendants.
left() {
    {
        marked "$1" | awk '{ print "marked", $1 }'
        ps -A -o pid=,ppid=,command= 2>/dev/null | awk '{ print "row", $0 }'
    } | awk -v me="$$" -v gate="${2:-0}" -v spare="${3:-0}" -v root="$root/" '
        $1 == "marked" { marked[$2] = 1; next }
        {
            pid = $2; parent[pid] = $3
            command = $0; sub(/^row +[0-9]+ +[0-9]+ /, "", command)
            if ($3 == 1 && index(command, root)) marked[pid] = 1
            if (pid == gate) marked[pid] = 1
        }
        END {
            # Ours: this script, what it runs, and what runs it; and the
            # spared, with what it runs.
            for (pid in parent) {
                for (p = pid; p != "" && p > 1; p = parent[p]) if (p == me || p == spare) { ours[pid] = 1; break }
            }
            for (p = parent[me]; p != "" && p > 1; p = parent[p]) ours[p] = 1
            # The descendants of the run'\''s, by parent, their own environment
            # or not.
            do {
                grew = 0
                for (pid in parent) if (!(pid in marked) && (parent[pid] in marked)) { marked[pid] = 1; grew = 1 }
            } while (grew)
            for (pid in marked) if ((pid in parent) && !(pid in ours)) print pid
        }'
}

case "${1:-}" in
end)
    run=${2:?usage: procs-left.sh end <run> [<gate> [<spare>]]}
    gate=${3:-}
    spare=${4:-}
    # A bound, not a wait: each round signals what it finds at once.
    rounds=0
    while pids=$(left "$run" "$gate" "$spare") && [ -n "$pids" ]; do
        rounds=$((rounds + 1))
        if [ "$rounds" -gt 50 ]; then
            echo "procs-left: still running after 50 rounds: $(echo "$pids" | tr '\n' ' ')" >&2
            exit 1
        fi
        named=$(ps -o comm= -p "$(echo "$pids" | paste -sd, -)" 2>/dev/null | sed 's|.*/||' | sort | uniq -c | awk '{ printf "%s%s %s", sep, $1, $2; sep = ", " }')
        echo "procs-left: ending what the gate left: $named" >&2
        # shellcheck disable=SC2086
        kill -STOP $pids 2>/dev/null
        # shellcheck disable=SC2086
        kill -KILL $pids 2>/dev/null
        sleep 0.1
    done
    ;;
watch)
    run=${2:?usage: procs-left.sh watch <run> <gate>}
    gate=${3:?usage: procs-left.sh watch <run> <gate>}
    # perl, which macOS and Linux have, for setsid(2): out of the gate's
    # session, which factorium ends with the gate.
    perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or exit 1' \
        sh -c 'while kill -0 "$1" 2>/dev/null; do sleep 0.25; done
            i=0
            while [ "$i" -lt 20 ]; do "$0" end "$2"; sleep 0.25; i=$((i + 1)); done' \
        "$root/scripts/procs-left.sh" "$gate" "$run" </dev/null >/dev/null 2>&1 &
    echo $!
    ;;
*)
    echo "usage: procs-left.sh end <run> [<gate> [<spare>]] | watch <run> <gate>" >&2
    exit 2
    ;;
esac
