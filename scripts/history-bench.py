# Times one moontractor read in fresh processes, alternating side A and
# side B, and prints the runs as `pstack-cli bench compare` reads them.
# Each side is BINARY:STORE; a run whose answer differs from its side's
# first answer, or exits nonzero, counts as an error; with --writes (a
# command that changes the store, so its answer may too) only the exit code.
#   uv run scripts/history-bench.py --runs 21 --warmup 3 \
#     A_EXE:A_DB B_EXE:B_DB -- runner status
import json
import subprocess
import sys
import time


def main() -> None:
    args = sys.argv[1:]
    runs, warmup, writes = 21, 3, False
    if args[0] == "--writes":
        writes, args = True, args[1:]
    while args[0].startswith("--"):
        flag, value, args = args[0], int(args[1]), args[2:]
        runs, warmup = (value, warmup) if flag == "--runs" else (runs, value)
    split = args.index("--")
    sides = [s.rsplit(":", 1) for s in args[:split]]
    command = args[split + 1 :]
    first: dict[int, bytes] = {}
    samples = []
    for n in range(warmup + runs):
        for i, (exe, db) in enumerate(sides):
            start = time.perf_counter()
            done = subprocess.run([exe, "--db", db, *command], capture_output=True)
            ms = (time.perf_counter() - start) * 1000
            first.setdefault(i, done.stdout)
            if n < warmup:
                continue
            bad = done.returncode != 0 or (not writes and done.stdout != first[i])
            samples.append(
                {"side": "AB"[i], "value": round(ms, 3), "errors": int(bad), "work": 1 if writes else len(done.stdout)}
            )
    json.dump({"metric": " ".join(command), "unit": "ms", "better": "lower", "samples": samples}, sys.stdout)


main()
