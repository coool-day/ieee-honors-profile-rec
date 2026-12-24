"""Fresh cluster only. Never connects to the installed service or reads .env."""

import ctypes
import os
import secrets
import shutil
import socket
import subprocess
import tempfile
import threading
from contextlib import contextmanager
from pathlib import Path
from unittest.mock import patch

import psycopg
from smoke import APP, call, scoring_test, server, smoke

SQL = APP.parent / "database_design"


def pg_bin():
    if os.getenv("IEEE_PG_BIN"):
        return Path(os.environ["IEEE_PG_BIN"])
    import winreg

    key = r"SOFTWARE\PostgreSQL\Installations\postgresql-x64-18"
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, key) as install:
            return Path(winreg.QueryValueEx(install, "Base Directory")[0]) / "bin"
    except OSError:
        executable = shutil.which("pg_ctl.exe")
        if not executable:
            raise RuntimeError("Set IEEE_PG_BIN to the PostgreSQL 18 bin directory")
        return Path(executable).parent


def init_cluster(run, user, password):
    # initdb on Windows accepts a named pipe as --pwfile. Never create a password file.
    pipe = r"\\.\pipe\ieee_" + secrets.token_hex(16)
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateNamedPipeW.restype = ctypes.c_void_p
    handle = ctypes.c_void_p(
        kernel.CreateNamedPipeW(pipe, 2, 8, 1, 4096, 4096, 0, None)
    )
    if handle.value == ctypes.c_void_p(-1).value:
        raise ctypes.WinError(ctypes.get_last_error())

    def supply():
        if kernel.ConnectNamedPipe(handle, None) or ctypes.get_last_error() == 535:
            payload = (password + "\n").encode()
            kernel.WriteFile(
                handle, payload, len(payload), ctypes.byref(ctypes.c_ulong()), None
            )
            kernel.FlushFileBuffers(handle)

    t = threading.Thread(target=supply, daemon=True)
    t.start()
    try:
        run(
            "initdb",
            "-D",
            "data",
            "-U",
            user,
            "-A",
            "scram-sha-256",
            "--pwfile=" + pipe,
            "--no-locale",
            "-E",
            "UTF8",
            "--no-sync",
            timeout=30,
        )
    finally:
        kernel.CloseHandle(handle)
        t.join(1)


@contextmanager
def cluster():
    binaries = pg_bin()
    with tempfile.TemporaryDirectory(dir=APP, prefix="pg-test-") as directory:

        def run(exe, *args, **kw):
            if exe == "pg_ctl":
                kw.update(
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    stdin=subprocess.DEVNULL,
                )
            else:
                kw.update(capture_output=True)
            result = subprocess.run(
                [binaries / (exe + ".exe"), *args],
                cwd=directory,
                check=False,
                creationflags=subprocess.CREATE_NO_WINDOW,
                **kw,
            )
            if result.returncode:
                raise RuntimeError(
                    ((result.stdout or b"") + (result.stderr or b"")).decode(
                        "utf8", "replace"
                    )[-1500:]
                )

        user = "lab_" + secrets.token_hex(8)
        password = secrets.token_urlsafe(32)
        init_cluster(run, user, password)
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        try:
            run(
                "pg_ctl",
                "-D",
                "data",
                "-l",
                "server.log",
                "-o",
                f"-h 127.0.0.1 -p {port} -F -c max_parallel_workers=0",
                "-w",
                "start",
            )
            yield {
                "host": "127.0.0.1",
                "user": user,
                "password": password,
                "port": port,
            }
        finally:
            if (Path(directory) / "data/postmaster.pid").exists():
                run("pg_ctl", "-D", "data", "-m", "fast", "-w", "stop")
            with socket.socket() as probe:
                probe.settimeout(0.4)
                assert probe.connect_ex(("127.0.0.1", port)) != 0
            print(f"PG STOP {port} listening=False")


if __name__ == "__main__":
    from seed_pg import seed

    with cluster() as cfg:
        with psycopg.connect(**cfg, dbname="postgres", autocommit=True) as c:
            c.execute("CREATE DATABASE ieee_profile_rec")
        with psycopg.connect(**cfg, dbname="ieee_profile_rec") as c:
            print("PG", c.info.server_version)
            for file in sorted(SQL.glob("0[12]*.sql")):
                c.execute(file.read_text(encoding="utf-8-sig"))
            with c.transaction(force_rollback=True):
                c.execute(next(SQL.glob("03_*.sql")).read_text(encoding="utf-8-sig"))
                assert c.execute(
                    "SELECT count(*) FROM profile_snapshot"
                ).fetchone() == (24,)
                print("Standalone 03 (a-g) PASS")
            for file in sorted(SQL.glob("0[12]*.sql")):
                c.execute(file.read_text(encoding="utf-8-sig"))
            seed(c, verify=True)
            logs = c.execute(
                "SELECT effective_visibility FROM profile_access_log"
            ).fetchall()
            assert len(logs) == 3 and all(row[0].startswith("BASIC:") for row in logs)
            for file in sorted(SQL.glob("0[12]*.sql")):
                c.execute(file.read_text(encoding="utf-8-sig"))
            seed(c)
        from backend.db import Runtime

        with patch.dict(
            os.environ,
            IEEE_FORCE_DEMO="0",
            PGHOST=cfg["host"],
            PGPORT=str(cfg["port"]),
            PGUSER=cfg["user"],
            PGPASSWORD=cfg["password"],
            PGDATABASE="ieee_profile_rec",
        ):
            startup = Runtime()
            assert startup.status()["mode"] == "postgres"
            startup.demo.conn.close()
            print("PG environment startup PASS")
        with server() as url:

            def rankings():
                return [
                    (r["total_score"], r["rec_rank"], r["target_name"])
                    for sid in range(1, 7)
                    for r in call(url, f"student/{sid}/recommendations")
                ]

            def snapshots():
                return [
                    (
                        s["term_code"],
                        float(s["gpa_at_snapshot"]),
                        float(s["total_credits_at_snapshot"]),
                        float(s["composite_score"]),
                        [
                            (d["category_code"], float(d["dim_score"]), d["grade_rank"])
                            for d in s["dimensions"]
                        ],
                    )
                    for sid in range(1, 7)
                    for s in call(url, f"student/{sid}/profile")["snapshots"]
                ]

            demo = rankings()
            history = snapshots()
            assert (
                call(
                    url,
                    "system/db-connect",
                    dict(cfg, mode="postgres", db="ieee_profile_rec"),
                )["mode"]
                == "postgres"
            )
            live = rankings()
            assert len(history) == 24 and snapshots() == history
            print("24/24 snapshots match | 2024-FALL -> 2026-SPRING", history[:4])
            differences = [
                (a, b)
                for a, b in zip(demo, live)
                if float(a[0]) != float(b[0]) or a[1:] != b[1:]
            ]
            assert len(demo) == len(live) == 72 and not differences, differences
            print("72/72 demo and PostgreSQL scores, targets and ranks match")
            scoring_test(url)
            smoke(url, "postgres")
            with psycopg.connect(**cfg, dbname="ieee_profile_rec") as c:
                actual = c.execute("""SELECT total_recommendations, avg_total_score
                    FROM v_rec_performance_summary WHERE target_type='COMPETITION'""").fetchone()
                expected = c.execute("""SELECT COUNT(*), ROUND(AVG(total_score), 2)
                    FROM rec_result WHERE target_type='COMPETITION'""").fetchone()
                assert actual == expected and actual[0] == 24
                assert c.execute("""SELECT major_track FROM
                    fn_get_mentor_visible_profile(1,1,'验收')""").fetchone() == (
                    "[已隐藏]",
                )
            assert call(url, "system/db-connect", {"mode": "demo"})["mode"] == "demo"
            print("postgres -> demo PASS")
