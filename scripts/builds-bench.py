# Compares `runner status` of two binaries as runner jobs wait
# (docs/adr/0083): its whole answer, what it writes, its wall and CPU time.
# Disposable stores on a fixed clock: no engine, tracker, Rex or mandate.
#   uv run scripts/builds-bench.py BEFORE AFTER [PAIRS]
# Each case adds queued runner jobs, every other one with a recorded build,
# and ended ones with builds, to the same few jobs: current, older and
# unknown running builds, leases past and at the clock, an unrelated
# command, and two held turns inserted out of order. BEFORE makes each
# store; each binary reads a copy whose current build is its own version,
# printed as THIS. After 2 warm pairs, PAIRS (default 11) alternate which
# binary goes first. Prints one JSON object a case: medians in ms, before
# then after, the pairs in which AFTER took less, and whether the answers
# are the same and neither store's dump changed; and `build_reads`, the
# statements of each that read builds: on a store whose view of the builds
# draws one of its own for each statement, and fails at an ended job's.
import hashlib
import json
import os
import shutil
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import time

FIXED = """
INSERT OR REPLACE INTO store_config VALUES('job_clock_ms',1000);
CREATE TEMP TABLE made(verb,status,lease,build);
INSERT INTO made VALUES
 ('once','running',2000,'THIS'),('start','running',2000,NULL),
 ('once','running',2000,'0.0.1'),('start','running',2000,'0.0.2'),
 ('once','running',999,'0.0.1'),('start','running',999,'0.0.1'),
 ('once','running',1000,'0.0.1'),('start','running',1000,'0.0.1'),
 ('start','queued',NULL,'0.0.1'),('once','queued',NULL,NULL);
INSERT INTO attempts(turn,id,revision,job,runner,phase,due,started,outcome) VALUES
 (3,'a',1,'1',1,'act',0,0,'held'),(1,'b',1,'1',1,'act',0,0,'held');
INSERT INTO jobs(command,status,runner,lease_until) VALUES
 ('{"command":"monitor"}','running',1,2000),('{"command":"monitor"}','queued',NULL,NULL);
"""
MADE = """INSERT INTO made
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<?1)
SELECT CASE WHEN i%4<2 THEN 'start' ELSE 'once' END,?2,NULL,
 CASE WHEN i%2=0 OR ?2='done' THEN '0.0.1' END FROM n WHERE ?1>0"""
# The ids go on from the unrelated commands'.
KEPT = """
INSERT INTO jobs(id,command,status,runner,lease_until,answer)
 SELECT rowid+2,json_object('command','runner','verb',verb),status,
 CASE status WHEN 'running' THEN 1 END,lease,CASE status WHEN 'done' THEN '{}' END FROM made;
INSERT INTO runner_builds(job,build) SELECT rowid+2,build FROM made WHERE build IS NOT NULL;
DROP TABLE made;
"""
COUNTED = """
ALTER TABLE runner_builds RENAME TO kept_builds;
CREATE VIEW runner_builds AS SELECT job,
 CASE WHEN (SELECT status FROM jobs WHERE id=job)='done' THEN json('ended '||job)
 ELSE (SELECT hex(randomblob(16))) END AS build FROM kept_builds;
"""


def version(exe: str) -> str:
    return subprocess.check_output([exe, "--version"], text=True).split()[1]


def status(exe: str, db: str) -> tuple[bytes, float, float]:
    """Its answer, wall and CPU ms, in a fresh process."""
    with tempfile.TemporaryFile() as out:
        start = time.perf_counter()
        child = subprocess.Popen([exe, "--db", db, "runner", "status"], stdout=out)
        _, code, used = os.wait4(child.pid, 0)
        wall = (time.perf_counter() - start) * 1000
        child.returncode = os.waitstatus_to_exitcode(code)
        assert child.returncode == 0, child.returncode
        out.seek(0)
        return out.read(), wall, (used.ru_utime + used.ru_stime) * 1000


def dump(db: str) -> str:
    conn = sqlite3.connect(db)
    digest = hashlib.sha256()
    for line in conn.iterdump():
        digest.update(line.encode())
    conn.close()
    return digest.hexdigest()


def case(exes: list[str], queued: int, ended: int, pairs: int) -> dict:
    with tempfile.TemporaryDirectory(prefix="builds-bench.") as work:
        made = f"{work}/made.db"
        status(exes[0], made)
        conn = sqlite3.connect(made)
        conn.executescript(FIXED)
        conn.execute(MADE, (ended, "done"))
        conn.execute(MADE, (queued, "queued"))
        conn.executescript(KEPT)
        conn.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        conn.close()
        dbs, versions = [], [version(exe) for exe in exes]
        for i, exe in enumerate(exes):
            dbs.append(f"{work}/{i}.db")
            shutil.copy(made, dbs[i])
            conn = sqlite3.connect(dbs[i])
            conn.execute("UPDATE runner_builds SET build=? WHERE build='THIS'", (versions[i],))
            conn.commit()
            conn.close()
        kept = [dump(db) for db in dbs]
        answers, wall, cpu = [set(), set()], [[], []], [[], []]
        for n in range(2 + pairs):
            for i in (0, 1) if n % 2 == 0 else (1, 0):
                answer, w, c = status(exes[i], dbs[i])
                answers[i].add(answer.replace(versions[i].encode(), b"THIS"))
                if n >= 2:
                    wall[i].append(w)
                    cpu[i].append(c)
        conn = sqlite3.connect(made)
        conn.executescript(COUNTED)
        conn.close()
        reads = []
        for exe in exes:
            jobs = json.loads(status(exe, made)[0])["jobs"]
            reads.append(len({job["build"] for job in jobs} - {None}))
        told = json.loads(next(iter(answers[1])))

        def compared(took: list[list[float]]) -> dict:
            return {
                "ms": [round(statistics.median(t), 2) for t in took],
                "lower_in": sum(a < b for b, a in zip(*took)),
            }

        return {
            "queued": queued,
            "ended": ended,
            "pairs": pairs,
            "listed": len(told["jobs"]),
            "same_answer": len(answers[0]) == 1 and answers[0] == answers[1],
            "unwritten": kept == [dump(db) for db in dbs],
            "build_reads": reads,
            "wall": compared(wall),
            "cpu": compared(cpu),
        }


def main() -> None:
    exes, pairs = sys.argv[1:3], int(sys.argv[3]) if len(sys.argv) > 3 else 11
    for ended in (0, 50000):
        for queued in (0, 37, 10000):
            print(json.dumps(case(exes, queued, ended, pairs)), flush=True)


main()
