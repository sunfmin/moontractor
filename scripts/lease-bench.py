# Compares `runner status` of two binaries as the lease of the one running
# job expires while it reads (docs/adr/0078): whether the job and its
# unfinished external attempt are told alike, and its wall and CPU time.
# Disposable WAL stores: no engine, tracker, Rex or mandate.
#   uv run scripts/lease-bench.py BEFORE AFTER [PAIRS [QUEUED]]
# For `runner start` and `runner once`: a running job, an external attempt of
# its runner, and QUEUED (default 10000) queued jobs of that command. PAIRS
# (default 25) alternate which binary goes first; each read's lease is set
# to end 3 to 27 ms after SQLite's clock, then in the timed pairs to 2000 s
# after it. Prints one JSON object a command: `split`, the reads of each
# binary, before then after, that told a running job with an uncertain
# attempt or a lost one with an external; `told`, how many of each pair of
# states; the medians in ms, the pairs in which AFTER took less, and whether
# the stored rows stayed as they were.
import collections
import json
import os
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import time

CLOCK = "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)"


def status(exe: str, db: str) -> tuple[dict, float, float]:
    """Its answer, wall and CPU ms, in a fresh process."""
    with tempfile.TemporaryFile() as out:
        start = time.perf_counter()
        child = subprocess.Popen([exe, "--db", db, "runner", "status"], stdout=out)
        _, code, used = os.wait4(child.pid, 0)
        wall = (time.perf_counter() - start) * 1000
        child.returncode = os.waitstatus_to_exitcode(code)
        assert child.returncode == 0, child.returncode
        out.seek(0)
        return json.load(out), wall, (used.ru_utime + used.ru_stime) * 1000


def rows(conn: sqlite3.Connection) -> list:
    return [conn.execute(f"SELECT * FROM {t}").fetchall() for t in ("jobs", "attempts")]


def case(exes: list[str], verb: str, pairs: int, queued: int) -> dict:
    with tempfile.TemporaryDirectory(prefix="lease-bench.") as work:
        db = f"{work}/m.db"
        status(exes[0], db)
        conn = sqlite3.connect(db, isolation_level=None)
        command = json.dumps({"command": "runner", "verb": verb}, separators=(",", ":"))
        conn.execute("INSERT INTO jobs(id,command,status,runner) VALUES(1,?,'running',1)", (command,))
        conn.execute(
            "INSERT INTO attempts(turn,id,revision,job,runner,pid,phase,due,started,outcome)"
            " VALUES(1,'m',1,'1',1,2,'act',0,0,'external')"
        )
        conn.execute(
            "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<?2)"
            " INSERT INTO jobs(command,status) SELECT ?1,'queued' FROM n",
            (command, queued),
        )

        def read(exe: str, ms: int) -> tuple[str, float, float]:
            conn.execute(f"UPDATE jobs SET lease_until={CLOCK}+? WHERE id=1", (ms,))
            kept = rows(conn)
            answer, wall, cpu = status(exe, db)
            assert rows(conn) == kept, "status wrote"
            job = next(j for j in answer["jobs"] if j["job"] == "1")
            assert len(answer["jobs"]) == queued + 1
            return f"{job['status']}/{answer['attempts'][0]['outcome']}", wall, cpu

        for exe in exes * 2:
            read(exe, 2000000)
        told = [collections.Counter(), collections.Counter()]
        wall, cpu = [[], []], [[], []]
        for n in range(pairs):
            for i in (0, 1) if n % 2 == 0 else (1, 0):
                told[i][read(exes[i], 3 + n % 25)[0]] += 1
        for n in range(pairs):
            for i in (0, 1) if n % 2 == 0 else (1, 0):
                said, w, c = read(exes[i], 2000000)
                assert said == "running/external", said
                wall[i].append(w)
                cpu[i].append(c)
        conn.close()

        def compared(took: list[list[float]]) -> dict:
            return {
                "ms": [round(statistics.median(t), 2) for t in took],
                "lower_in": sum(a < b for b, a in zip(*took)),
            }

        return {
            "verb": verb,
            "queued": queued,
            "pairs": pairs,
            "split": [t["running/uncertain"] + t["lost/external"] for t in told],
            "told": [dict(t) for t in told],
            "wall": compared(wall),
            "cpu": compared(cpu),
        }


def main() -> None:
    exes = sys.argv[1:3]
    pairs, queued = (int(a) for a in (sys.argv[3:5] + ["25", "10000"][len(sys.argv[3:5]):]))
    for verb in ("start", "once"):
        print(json.dumps(case(exes, verb, pairs, queued)), flush=True)


main()
