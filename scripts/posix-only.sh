#!/bin/sh
# tide-cli skeleton 60, 7eda638150b52c60: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# The C stubs of the tool, built for Windows by its release (ADR 0030),
# which nothing on a Mac or a Linux host builds before release. Each POSIX-only
# header they include, and each POSIX-only function they call, outside a
# block Windows' build skips fails here, named with its file and line.
#
#   posix-only.sh [<dir>]   reads each .c and .h file under <dir>, `.`
#                           when not given, but _build's, .mooncakes',
#                           those of a node_modules at any depth (npm's, no
#                           stub of the tool) and those of a directory whose
#                           name starts with `.`
#
# A line is in a block Windows skips when an `#if` around it names
# `!defined(_WIN32)` (or `#ifndef _WIN32`), with no `||` beside it, or when
# it is in an `#elif` or `#else` after a branch that names
# `defined(_WIN32)` (or `#ifdef _WIN32`) alone. Comments and string
# literals are not read.
set -eu
dir=${1:-.}
files=$(find "$dir" \( -name _build -o -name .mooncakes -o -name node_modules -o -name '.?*' \) -prune -o \
    -type f \( -name '*.c' -o -name '*.h' \) -print | LC_ALL=C sort)
[ -n "$files" ] || exit 0
# shellcheck disable=SC2086 # one path a line, none with a space (find's)
IFS='
'
set -f
awk '
BEGIN {
    n = split("spawn.h sys/wait.h unistd.h sys/socket.h termios.h pwd.h grp.h sys/ioctl.h sys/mman.h sys/select.h sys/resource.h sys/un.h sys/utsname.h sys/time.h sys/times.h poll.h dlfcn.h dirent.h libgen.h netdb.h netinet/in.h netinet/tcp.h arpa/inet.h pthread.h sched.h syslog.h", h, " ")
    for (i = 1; i <= n; i++) header[h[i]] = 1
    n = split("fork vfork waitpid wait3 wait4 posix_spawn posix_spawnp execv execve execvp execvpe execl execle execlp setsid setpgid getpgid killpg kill getpwuid getpwnam getgrgid getuid geteuid getgid getegid getppid tcgetattr tcsetattr ioctl socketpair sigaction sigprocmask mkfifo pipe readlink symlink realpath usleep sysconf fchmod fchown chown lstat mmap munmap dlopen dlsym opendir readdir closedir", f, " ")
    for (i = 1; i <= n; i++) func_[f[i]] = 1
    found = 0
}
FNR == 1 { depth = 0; comment = 0 }
# The line as the compiler reads it: block comments, line comments and
# string and character literals dropped.
function code(s,    out, c, i, q) {
    out = ""
    i = 1
    while (i <= length(s)) {
        c = substr(s, i, 1)
        if (comment) {
            if (substr(s, i, 2) == "*/") { comment = 0; i += 2 } else i++
            continue
        }
        if (substr(s, i, 2) == "/*") { comment = 1; i += 2; continue }
        if (substr(s, i, 2) == "//") break
        if (c == "\"" || c == "\047") {
            q = c
            out = out " "
            i++
            while (i <= length(s) && substr(s, i, 1) != q) {
                if (substr(s, i, 1) == "\\") i++
                i++
            }
            i++
            continue
        }
        out = out c
        i++
    }
    return out
}
# Whether the condition `c`, its spaces gone, holds on Windows never
# (-1), always (1), or either (0).
function windows(c) {
    gsub(/[ \t]/, "", c)
    if (c == "0") return -1
    if (c ~ /!defined\(?_WIN32\)?/ && c !~ /\|\|/) return -1
    if (c ~ /^\(?defined\(?_WIN32\)?\)?$/ || c == "_WIN32") return 1
    if (c ~ /^defined\(?_WIN32\)?\|\|defined\(?_WIN64\)?$/) return 1
    return 0
}
function skipped(    i) {
    for (i = 1; i <= depth; i++) if (skip[i]) return 1
    return 0
}
function report(what, fix) {
    printf "%s:%d: %s, which Windows\047 build of the release has not: %s\n", FILENAME, FNR, what, fix
    found = 1
}
{
    line = code($0)
    if (line ~ /^[ \t]*#[ \t]*[a-z]/) {
        d = line
        sub(/^[ \t]*#[ \t]*/, "", d)
        word = d
        sub(/[^a-z].*$/, "", word)
        rest = substr(d, length(word) + 1)
        if (word == "ifdef" || word == "ifndef" || word == "if") {
            depth++
            if (word == "ifdef") w = windows("defined(" rest ")")
            else if (word == "ifndef") w = windows("!defined(" rest ")")
            else w = windows(rest)
            skip[depth] = (w == -1)
            taken[depth] = (w == 1)
        } else if (word == "elif" && depth > 0) {
            if (taken[depth]) skip[depth] = 1
            else {
                w = windows(rest)
                skip[depth] = (w == -1)
                taken[depth] = (w == 1)
            }
        } else if (word == "else" && depth > 0) {
            skip[depth] = taken[depth]
        } else if (word == "endif" && depth > 0) {
            depth--
        } else if (word == "include" && !skipped()) {
            name = rest
            if (match(name, /<[^>]*>/)) {
                name = substr(name, RSTART + 1, RLENGTH - 2)
                if (name in header)
                    report("<" name "> is POSIX-only", "put its #include inside #ifndef _WIN32 ... #endif, with what uses it, and give Windows its own branch under #else")
            }
        }
        next
    }
    if (skipped()) next
    rest = " " line
    while (match(rest, /[A-Za-z_][A-Za-z0-9_]*[ \t]*\(/)) {
        name = substr(rest, RSTART, RLENGTH)
        before = substr(rest, RSTART - 1, 1)
        sub(/[ \t]*\($/, "", name)
        rest = substr(rest, RSTART + RLENGTH)
        if ((name in func_) && before != "." && before != ">")
            report(name "() is POSIX-only", "call it inside #ifndef _WIN32 ... #endif, and give Windows its own branch under #else")
    }
}
END { exit found }
' $files
