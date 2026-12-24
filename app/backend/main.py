import sqlite3
from functools import wraps
from inspect import signature
from statistics import median
from time import perf_counter
from typing import Literal

import psycopg
from fastapi import FastAPI, HTTPException
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field, SecretStr

from .db import APP, ROOT, Runtime, demo, model

app = FastAPI(title="IEEE 荣誉班 · 画像与科研推荐")
runtime = Runtime()
DIST = APP / "frontend" / "dist"


@app.exception_handler(RequestValidationError)
def invalid(request, exc):
    return JSONResponse({"detail": "请检查必填字段、参数类型和分数范围"}, 422)


@app.exception_handler(sqlite3.Error)
@app.exception_handler(psycopg.Error)
def db_error(request, exc):
    return JSONResponse({"detail": "数据库操作失败，请检查连接、外键和约束"}, 409)


def transaction(fn):
    """Pin a single mode for each request, including audit and readback."""

    @wraps(fn)
    def wrapped(*args, **kwargs):
        with runtime.session() as db:
            return fn(db, *args, **kwargs)

    sig = signature(fn)
    wrapped.__signature__ = sig.replace(parameters=list(sig.parameters.values())[1:])
    return wrapped


class Connection(BaseModel):
    mode: Literal["demo", "postgres"] = "postgres"
    host: str = Field(default="127.0.0.1", pattern=r"^[\w.:-]+$")
    port: int = Field(default=5432, ge=1, le=65535)
    user: str = "postgres"
    db: str = Field(default="ieee_profile_rec", pattern=r"^[\w-]+$")
    password: SecretStr = SecretStr("")


@app.get("/api/system/status")
def status():
    return runtime.status()


@app.post("/api/system/db-connect")
def switch(c: Connection):
    cfg = None
    if c.mode == "postgres":
        if not c.password.get_secret_value():
            raise HTTPException(422, "请提供本次连接的密码")
        cfg = {
            "host": c.host,
            "port": c.port,
            "user": c.user,
            "dbname": c.db,
            "password": c.password.get_secret_value(),
        }
    if not runtime.switch(cfg):
        raise HTTPException(400, runtime.error)
    return status()


@app.get("/api/schema/model")
def schema():
    return model()


@app.get("/api/student/list")
@transaction
def students(db):
    return db.all(
        "SELECT student_id,student_no,full_name,major_track,class_name FROM student ORDER BY student_id"
    )


@app.get("/api/student/{student_id}/profile")
@transaction
def profile(db, student_id: int):
    wide = db.one(
        "SELECT w.*,s.bio FROM mv_student_profile_wide w JOIN student s USING(student_id) WHERE student_id=?",
        student_id,
    )

    def owned(stmt):
        return db.all(stmt + " WHERE student_id=?", student_id)

    snapshots = db.all(
        """SELECT p.*,term_code FROM profile_snapshot p JOIN academic_term USING(term_id)
                        WHERE student_id=? ORDER BY start_date""",
        student_id,
    )
    for snap in snapshots:
        snap["dimensions"] = db.all(
            """SELECT category_code,dim_score,grade_rank FROM profile_snapshot_dim
            JOIN tag_category USING(category_id) WHERE snapshot_id=? ORDER BY category_id""",
            snap["snapshot_id"],
        )
    return {
        "wide": wide,
        "radar": {
            k.split("_")[0]: v for k, v in wide.items() if k.endswith("_dim_score")
        },
        "courses": owned(
            "SELECT * FROM student_course_record JOIN course USING(course_id) JOIN academic_term USING(term_id)"
        ),
        "research": owned(
            "SELECT * FROM student_research_output LEFT JOIN research_project USING(project_id)"
        ),
        "awards": owned(
            "SELECT * FROM student_competition_award JOIN competition USING(competition_id)"
        ),
        "tags": owned("SELECT * FROM student_tag JOIN tag_definition USING(tag_id)"),
        "audits": owned(
            "SELECT * FROM tag_audit_request JOIN tag_definition USING(tag_id)"
        ),
        "tag_tree": db.all("SELECT * FROM v_tag_hierarchy ORDER BY full_path"),
        "snapshots": snapshots,
    }


class Claim(BaseModel):
    tag_id: int
    claimed_score: float = Field(ge=0, le=100)
    evidence_desc: str = Field(min_length=1)
    evidence_url: str | None = Field(default=None, max_length=255)


@app.post("/api/student/{student_id}/tag-audit")
@transaction
def claim(db, student_id: int, c: Claim):
    if not c.evidence_desc.strip():
        raise HTTPException(422, "请填写申报依据")
    return db.one(
        """INSERT INTO tag_audit_request(student_id,tag_id,claimed_score,evidence_desc,evidence_url)
        VALUES(?,?,?,?,?) RETURNING *""",
        student_id,
        c.tag_id,
        c.claimed_score,
        c.evidence_desc,
        c.evidence_url,
    )


def recs(db, sid, term):
    return db.all(
        """SELECT rr.*,coalesce(m.full_name,r.project_title,c.comp_name) AS target_name,
        coalesce(m.research_summary,r.summary,c.description) AS summary,
        w_tag_match,w_academic_gpa,w_competition,w_research,w_feedback_adj
        FROM rec_result rr JOIN rec_weight_config USING(config_id)
        LEFT JOIN mentor m ON target_mentor_id=m.mentor_id LEFT JOIN research_project r ON target_project_id=r.project_id
        LEFT JOIN competition c ON target_competition_id=c.competition_id
        WHERE rr.student_id=? AND rr.term_id=? ORDER BY rr.target_type,rec_rank""",
        sid,
        term,
    )


class Batch(BaseModel):
    term_id: int | None = None
    config_id: int | None = None


@app.get("/api/student/{student_id}/recommendations")
@transaction
def recommendations(db, student_id: int, term_id: int | None = None):
    return recs(db, student_id, term_id or db.term())


@app.post("/api/student/{student_id}/recommendations/generate")
@transaction
def generate(db, student_id: int, b: Batch | None = None):
    b = b or Batch()
    term = b.term_id or db.term()
    db.generate(student_id, term, b.config_id)
    return recs(db, student_id, term)


class Action(BaseModel):
    action_type: Literal["IMPRESSION", "CLICK", "FAVORITE", "APPLY", "DISMISS"]
    dwell_seconds: int | None = Field(default=None, ge=0)
    feedback_note: str | None = Field(default=None, max_length=200)


@app.post("/api/recommendations/{rec_id}/feedback")
@transaction
def feedback(db, rec_id: int, a: Action):
    return db.one(
        """INSERT INTO rec_feedback_log(rec_id,student_id,action_type,dwell_seconds,feedback_note)
        SELECT rec_id,student_id,?,?,? FROM rec_result WHERE rec_id=? RETURNING *""",
        a.action_type,
        a.dwell_seconds,
        a.feedback_note,
        rec_id,
    )


class Grant(BaseModel):
    scope_code: str
    grantee_type: Literal["SPECIFIC_MENTOR", "ADMIN_ONLY", "ALL_MENTORS"]
    grantee_mentor_id: int | None = None
    visibility_level: Literal["FULL", "HIDDEN", "MASKED"]
    is_active: bool = True


@app.get("/api/student/{student_id}/privacy")
@transaction
def privacy(db, student_id: int):
    return {
        "scopes": db.all("SELECT * FROM privacy_scope ORDER BY scope_id"),
        "grants": db.all(
            "SELECT * FROM student_privacy_grant JOIN privacy_scope USING(scope_id) WHERE student_id=?",
            student_id,
        ),
    }


@app.put("/api/student/{student_id}/privacy")
@transaction
def grant(db, student_id: int, g: Grant):
    scope = db.one(
        "SELECT scope_id FROM privacy_scope WHERE scope_code=?", g.scope_code
    )["scope_id"]
    specific = g.grantee_type == "SPECIFIC_MENTOR"
    if specific != (g.grantee_mentor_id is not None):
        raise HTTPException(422, "请核对指定导师")
    conflict = "student_id,scope_id,grantee_type" + (
        ",grantee_mentor_id" if specific else ""
    )
    predicate = "IS NOT NULL" if specific else "IS NULL"
    return db.one(
        f"""INSERT INTO student_privacy_grant(student_id,scope_id,grantee_type,grantee_mentor_id,visibility_level,is_active)
        VALUES(?,?,?,?,?,?) ON CONFLICT({conflict}) WHERE grantee_mentor_id {predicate}
        DO UPDATE SET visibility_level=excluded.visibility_level,is_active=excluded.is_active,expires_at=NULL RETURNING *""",
        student_id,
        scope,
        g.grantee_type,
        g.grantee_mentor_id,
        g.visibility_level,
        g.is_active,
    )


@app.get("/api/mentor/list")
@transaction
def mentors(db):
    rows = db.all("SELECT * FROM mentor ORDER BY mentor_id")
    for m in rows:
        m["tags"] = db.all(
            "SELECT * FROM mentor_tag JOIN tag_definition USING(tag_id) WHERE mentor_id=?",
            m["mentor_id"],
        )
        m["projects"] = db.all(
            "SELECT * FROM research_project WHERE mentor_id=?", m["mentor_id"]
        )
    return rows


@app.get("/api/mentor/{mentor_id}/students")
@transaction
def cards(db, mentor_id: int):
    db.one("SELECT mentor_id FROM mentor WHERE mentor_id=?", mentor_id)
    # Use only directory fields. Per-mentor scores and contacts require an audited read.
    rows = db.all(
        "SELECT student_id,student_no,full_name,major_track,grade_year,class_name FROM v_mentor_student_public_card ORDER BY student_id"
    )
    for row in rows:
        level = db.levels(mentor_id, row["student_id"])["BASIC_PROFILE"]
        if level == "HIDDEN":
            row["major_track"] = "[已隐藏]"
        if level != "FULL":
            row["full_name"] = (
                row["full_name"][:1] + "**" if level == "MASKED" else "[匿名学生]"
            )
            row["student_no"] = (
                row["student_no"][:4] + "****" if level == "MASKED" else "[已隐藏]"
            )
    return rows


@app.get("/api/mentor/{mentor_id}/student/{student_id}/profile")
@transaction
def visible(db, mentor_id: int, student_id: int):
    if db.live:
        return db.one(
            "SELECT * FROM fn_get_mentor_visible_profile(?::bigint,?::bigint,?::varchar)",
            mentor_id,
            student_id,
            "导师浏览学生画像",
        )
    return demo.visible(db, mentor_id, student_id)


@app.get("/api/admin/overview")
@transaction
def overview(db):
    return dict(
        terms=db.all("SELECT * FROM academic_term ORDER BY start_date DESC"),
        admin=db.one("SELECT * FROM academic_admin ORDER BY admin_id LIMIT 1"),
        **db.one("""SELECT count(*) AS profiles,max(refreshed_at) AS refreshed_at,
            (SELECT count(*) FROM tag_audit_request WHERE audit_status='PENDING') AS pending,
            (SELECT count(*) FROM profile_snapshot) AS snapshots,
            (SELECT count(*) FROM rec_result) AS recommendations FROM mv_student_profile_wide"""),
    )


@app.get("/api/admin/audits")
@transaction
def audits(db):
    return db.all("""SELECT a.*,s.full_name,s.student_no,t.tag_name FROM tag_audit_request a
        JOIN student s USING(student_id) JOIN tag_definition t USING(tag_id) ORDER BY audit_id DESC""")


class Review(BaseModel):
    audit_status: Literal["APPROVED", "REJECTED"]
    approved_score: float | None = Field(default=None, ge=0, le=100)
    review_comment: str = ""


@app.post("/api/admin/audits/{audit_id}/review")
@transaction
def review(db, audit_id: int, r: Review):
    result = db.run(
        """UPDATE tag_audit_request SET audit_status=?,approved_score=?,review_comment=?,
        reviewer_user_id=(SELECT user_id FROM academic_admin ORDER BY admin_id LIMIT 1)
        WHERE audit_id=? AND audit_status='PENDING'""",
        r.audit_status,
        r.approved_score if r.audit_status == "APPROVED" else None,
        r.review_comment,
        audit_id,
    )
    if not result.rowcount:
        raise HTTPException(409, "申请不存在或已处理")
    return db.one("SELECT * FROM tag_audit_request WHERE audit_id=?", audit_id)


def measure_profile(db, query):
    if db.live:
        plan = db.one("EXPLAIN (ANALYZE, FORMAT JSON) " + query)["QUERY PLAN"][0]
        lines = db.all("EXPLAIN ANALYZE " + query)
        return {
            "ms": plan["Execution Time"],
            "planning": plan["Planning Time"],
            "rows": int(plan["Plan"]["Actual Rows"]),
            "node": plan["Plan"]["Node Type"],
            "text": "\n".join(line["QUERY PLAN"] for line in lines),
        }

    lines = db.all("EXPLAIN QUERY PLAN " + query)
    times = []
    for _ in range(20):
        start = perf_counter()
        rows = db.run(query).fetchall()
        times.append((perf_counter() - start) * 1000)
    return {
        "ms": round(median(times), 6),
        "planning": None,
        "rows": len(rows),
        "node": lines[0]["detail"],
        "text": "\n".join(f"{r['id']} {r['parent']} {r['detail']}" for r in lines),
    }


@app.get("/api/admin/profile-benchmark")
@transaction
def profile_benchmark(db):
    order = " ORDER BY composite_profile_score DESC"
    source_sql = demo.PROFILE_SOURCE if db.live else "SELECT * FROM computed_profile"
    source = measure_profile(db, source_sql + order)
    wide = measure_profile(db, "SELECT * FROM mv_student_profile_wide" + order)
    note = (
        "耗时取自 PostgreSQL 18 EXPLAIN (ANALYZE, FORMAT JSON)。文本计划单独执行，耗时可能不同。"
        if db.live
        else "本地 SQLite 镜像实测，每条查询完整读取 20 次取中位数。EXPLAIN QUERY PLAN 不提供规划耗时。"
    )
    if source["rows"] != wide["rows"]:
        note += f"源表返回 {source['rows']} 行，与宽表行数不同，请先刷新宽表。"
    return {
        "mode": "postgres" if db.live else "demo",
        "source_ms": source["ms"],
        "wide_ms": wide["ms"],
        "planning_source_ms": source["planning"],
        "planning_wide_ms": wide["planning"],
        "speedup": round(source["ms"] / wide["ms"], 2) if wide["ms"] else None,
        "row_count": wide["rows"],
        "source_plan_node": source["node"],
        "wide_plan_node": wide["node"],
        "source_plan_text": source["text"],
        "wide_plan_text": wide["text"],
        "note": note,
    }


@app.post("/api/admin/profile-wide/refresh")
@transaction
def refresh(db):
    start = perf_counter()
    db.refresh()
    return dict(
        elapsed_ms=round((perf_counter() - start) * 1000, 2),
        **db.one("SELECT count(*) AS count FROM mv_student_profile_wide"),
    )


@app.post("/api/admin/snapshots/create")
@transaction
def capture(db, b: Batch | None = None):
    b = b or Batch()
    start = perf_counter()
    term = b.term_id or db.term()
    db.snapshot(term)
    return dict(
        term_id=term,
        elapsed_ms=round((perf_counter() - start) * 1000, 2),
        **db.one(
            "SELECT count(*) AS count FROM profile_snapshot WHERE term_id=?", term
        ),
    )


@app.get("/api/admin/weights")
@transaction
def weights(db):
    return db.all("SELECT * FROM rec_weight_config ORDER BY config_id")


class Weight(BaseModel):
    w_tag_match: float = Field(ge=0, le=99.99)
    w_academic_gpa: float = Field(ge=0, le=99.99)
    w_competition: float = Field(ge=0, le=99.99)
    w_research: float = Field(ge=0, le=99.99)
    w_feedback_adj: float = Field(ge=0, le=99.99)
    recalculate: bool = False


@app.put("/api/admin/weights/{config_id}")
@transaction
def tune(db, config_id: int, w: Weight):
    term = db.term()

    def stats():
        return db.one(
            "SELECT count(*) AS count,round(avg(total_score),2) AS mean FROM rec_result WHERE config_id=? AND term_id=?",
            config_id,
            term,
        )

    before = stats()
    config = db.one(
        """UPDATE rec_weight_config SET w_tag_match=?,w_academic_gpa=?,w_competition=?,w_research=?,
        w_feedback_adj=?,updated_by=(SELECT admin_id FROM academic_admin ORDER BY admin_id LIMIT 1)
        WHERE config_id=? RETURNING *""",
        w.w_tag_match,
        w.w_academic_gpa,
        w.w_competition,
        w.w_research,
        w.w_feedback_adj,
        config_id,
    )
    if w.recalculate:
        for student in db.all("SELECT student_id FROM student"):
            db.generate(student["student_id"], term, config_id)
    return {"config": config, "before": before, "after": stats()}


@app.get("/api/admin/access-logs")
@transaction
def logs(db):
    return db.all("""SELECT a.*,s.full_name,s.student_no,u.username AS viewer_username,m.full_name AS viewer_name
        FROM profile_access_log a JOIN student s USING(student_id) JOIN sys_user u ON u.user_id=a.viewer_user_id
        LEFT JOIN mentor m ON m.user_id=u.user_id ORDER BY access_log_id DESC""")


@app.get("/api/admin/rec-performance")
@transaction
def performance(db):
    return db.all("SELECT * FROM v_rec_performance_summary ORDER BY target_type")


app.mount("/diagrams", StaticFiles(directory=ROOT / "diagrams"), name="diagrams")
app.mount(
    "/assets", StaticFiles(directory=DIST / "assets", check_dir=False), name="assets"
)


@app.get("/{path:path}", include_in_schema=False)
def spa(path: str):
    if path.startswith("api/"):
        raise HTTPException(404)
    return FileResponse(DIST / "index.html")
