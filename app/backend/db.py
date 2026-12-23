import json
import os
import sys
import threading
from contextlib import contextmanager
from pathlib import Path

import psycopg
from dotenv import dotenv_values
from fastapi import HTTPException
from psycopg.rows import dict_row

APP = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(APP.parent))
from database_design.model import ROOT, model

from . import demo

__all__ = ["APP", "ROOT", "Runtime", "demo", "model"]
TABLES = model()["pdm"]
LOCK = threading.RLock()


class Database:
    def __init__(self, conn, live=False):
        self.conn, self.live = conn, live

    def run(self, sql, *params):
        if self.live:
            return self.conn.execute(sql.replace("?", "%s"), params)
        return self.conn.execute(sql, params)

    def all(self, sql, *params):
        rows = [dict(r) for r in self.run(sql, *params)]
        if not self.live:
            for row in rows:
                for key, value in row.items():
                    if key in ("top_tags_json", "score_breakdown", "visible_top_tags"):
                        row[key] = json.loads(value)
                    if key.startswith("is_"):
                        row[key] = bool(value)
        return rows

    def one(self, sql, *params):
        rows = self.all(sql, *params)
        if not rows:
            raise HTTPException(404, "未找到记录，请核对编号或先刷新画像宽表")
        return rows[0]

    def term(self):
        return self.one(
            "SELECT term_id FROM academic_term ORDER BY is_current DESC,start_date DESC LIMIT 1"
        )["term_id"]

    def levels(self, mid, sid):
        return {
            r["scope_code"]: r["level"]
            for r in self.all(
                """
            SELECT scope_code,coalesce((SELECT CASE WHEN grantee_type='ADMIN_ONLY' THEN 'HIDDEN' ELSE visibility_level END
              FROM student_privacy_grant g WHERE student_id=? AND g.scope_id=p.scope_id AND is_active
              AND (expires_at IS NULL OR expires_at>CURRENT_TIMESTAMP)
              AND (grantee_mentor_id IS NULL OR grantee_mentor_id=?)
              ORDER BY CASE grantee_type WHEN 'SPECIFIC_MENTOR' THEN 1 WHEN 'ADMIN_ONLY' THEN 2 ELSE 3 END LIMIT 1),
              default_level) AS level FROM privacy_scope p ORDER BY scope_id""",
                sid,
                mid,
            )
        }

    def refresh(self):
        if self.live:
            self.run("CALL sp_refresh_profile_wide()")
        else:
            demo.refresh(self)

    def snapshot(self, term):
        self.one("SELECT term_id FROM academic_term WHERE term_id=?", term)
        if self.live:
            self.run("CALL sp_create_term_snapshots(?::int)", term)
        else:
            demo.snapshot(self, term)

    def generate(self, sid, term, config=None):
        self.one("SELECT student_id FROM student WHERE student_id=?", sid)
        self.one("SELECT term_id FROM academic_term WHERE term_id=?", term)
        if self.live:
            self.run(
                "CALL sp_generate_recommendations(?::bigint,?::int,?::int)",
                sid,
                term,
                config,
            )
        else:
            demo.generate(self, sid, term, config)


class Runtime:
    def __init__(self):
        self.demo = Database(demo.connect())
        demo.initialize(self.demo)
        self.config = self.error = None
        if os.getenv("IEEE_FORCE_DEMO") == "1":
            return
        env = {**dotenv_values(APP / ".env", interpolate=False), **os.environ}
        if all(env.get(key) for key in ("PGHOST", "PGUSER", "PGPASSWORD")):
            self.switch(
                {
                    "host": env["PGHOST"],
                    "user": env["PGUSER"],
                    "port": env.get("PGPORT", "5432"),
                    "password": env.get("PGPASSWORD", ""),
                    "dbname": env.get("PGDATABASE", "ieee_profile_rec"),
                }
            )

    def connect(self, cfg):
        return psycopg.connect(
            **cfg,
            connect_timeout=4,
            row_factory=dict_row,
            options="-c statement_timeout=30000",
        )

    def switch(self, cfg):
        with LOCK:
            if cfg:
                try:
                    with self.connect(cfg) as conn:
                        if not 180000 <= conn.info.server_version < 190000:
                            raise ValueError()
                        m = model()
                        for table in TABLES + [
                            v["name"] for v in m["views"] + m["materialized_views"]
                        ]:
                            conn.execute(f"SELECT * FROM {table} LIMIT 0")
                        for r in m["routines"]:
                            if not conn.execute(
                                "SELECT to_regproc(%s) IS NOT NULL AS ok", (r["name"],)
                            ).fetchone()["ok"]:
                                raise ValueError()
                except (psycopg.Error, ValueError, TypeError, OverflowError):
                    self.error = "连接失败，请检查 PostgreSQL 18、连接参数和 01 / 02 对象是否已导入"
                    return False
            self.config, self.error = cfg, None
            return True

    @contextmanager
    def session(self):
        with LOCK:
            if self.config:
                with self.connect(self.config) as conn:
                    yield Database(conn, True)
            else:
                with self.demo.conn:
                    yield self.demo

    def status(self):
        with LOCK:
            cfg = self.config or {}
            counts = {}
            try:
                with self.session() as db:
                    counts = db.one(
                        "SELECT "
                        + ",".join(f"(SELECT count(*) FROM {t}) AS {t}" for t in TABLES)
                    )
            except psycopg.Error:
                self.error = "当前实库不可用，请重新连接或切换至演示模式"
            return {
                "mode": "postgres" if cfg else "demo",
                "host": cfg.get("host", "localhost"),
                "name": cfg.get("dbname", ":memory:"),
                "port": cfg.get("port"),
                "last_error": self.error,
                "table_count": len(counts),
                "counts": counts,
            }
