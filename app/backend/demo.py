"""SQLite mirror. Keep the source CTEs, filters, formulae and UPSERTs in one place."""

import re
import sqlite3
from decimal import ROUND_HALF_UP, Decimal

from database_design.model import model, read

PROFILE_SOURCE = next(
    view["sql"].split(" AS\n", 1)[1].removesuffix(";")
    for view in model()["materialized_views"]
    if view["name"] == "mv_student_profile_wide"
)


def translate(sql):
    sql = re.sub(r"^COMMENT ON .*?;$", "", sql, flags=re.MULTILINE)
    sql = re.sub(r"::(?:INT|SMALLINT|jsonb|TEXT)\b", "", sql, flags=re.IGNORECASE)
    sql = re.sub(r"\b(?:BIG)?SERIAL\b", "INTEGER", sql)
    sql = re.sub(r"NUMERIC\(\d+,\d+\)", "REAL", sql)
    for a, b in [
        ("NOW()", "CURRENT_TIMESTAMP"),
        ("DATE '", "'"),
        ("CREATE OR REPLACE", "CREATE"),
        ("LEAST(", "min("),
        ("GREATEST(", "max("),
        ("JSONB_AGG(", "json_group_array("),
        ("JSONB_BUILD_OBJECT(", "json_object("),
        ("FORMAT(", "explain_format("),
        ("FROM ranked rk\n", "FROM ranked rk WHERE TRUE\n"),
    ]:
        sql = sql.replace(a, b)
    return sql


def connect():
    con = sqlite3.connect(":memory:", check_same_thread=False)
    con.row_factory = sqlite3.Row
    con.execute("PRAGMA foreign_keys=ON")

    # SQLite evaluates weighted sums in binary floating point. Remove
    # representation noise at ties, then apply PostgreSQL NUMERIC rounding.
    def numeric_round(value, places):
        if value is None:
            return None
        return float(
            Decimal(format(value, ".14g")).quantize(
                Decimal(1).scaleb(-places), rounding=ROUND_HALF_UP
            )
        )

    con.create_function("round", 2, numeric_round, deterministic=True)
    con.create_function("explain_format", -1, lambda fmt, *args: fmt % args)
    con.create_function("regexp_replace", 3, lambda s, p, r: re.sub(p, r, s))
    con.create_function("TO_CHAR", 2, lambda n, f: f"{n:.2f}")
    return con


def initialize(db):
    m = model()
    db.conn.executescript(
        translate(
            "CREATE TABLE sys_user" + read("01").split("CREATE TABLE sys_user", 1)[1]
        )
    )
    for v in m["views"]:
        db.run(translate(v["sql"]))
    for i in m["indexes"]:
        db.run(i["sql"])
    for action, refs in [
        ("INSERT", ["NEW"]),
        ("DELETE", ["OLD"]),
        ("UPDATE", ["NEW", "OLD"]),
    ]:
        updates = "".join(
            f"""
            UPDATE student SET (cumulative_gpa,total_credits)=(
              SELECT coalesce(round(sum(grade_point*credits)/sum(credits),2),0),
                     coalesce(round(sum(credits) FILTER (WHERE is_passed),1),0)
              FROM student_course_record JOIN course USING(course_id) WHERE student_id={ref}.student_id
            ) WHERE student_id={ref}.student_id;
        """
            for ref in refs
        )
        db.run(
            f"CREATE TRIGGER gpa_{action} AFTER {action} ON student_course_record BEGIN {updates} END"
        )
    db.conn.executescript("""
        CREATE TRIGGER check_review BEFORE UPDATE OF audit_status ON tag_audit_request
        WHEN OLD.audit_status != NEW.audit_status AND OLD.audit_status != 'PENDING'
        BEGIN SELECT raise(ABORT,'仅待审核申请允许流转'); END;
        CREATE TRIGGER approve AFTER UPDATE OF audit_status ON tag_audit_request
        WHEN OLD.audit_status='PENDING' AND NEW.audit_status IN ('APPROVED','REJECTED')
        BEGIN
          UPDATE tag_audit_request SET reviewed_at=coalesce(NEW.reviewed_at,CURRENT_TIMESTAMP),
          approved_score=CASE WHEN NEW.audit_status='APPROVED' THEN coalesce(NEW.approved_score,NEW.claimed_score) END
          WHERE audit_id=NEW.audit_id;
          INSERT INTO student_tag(student_id,tag_id,source_type,proficiency_score,is_verified,verified_at)
          SELECT NEW.student_id, NEW.tag_id,
            CASE WHEN (SELECT user_role FROM sys_user WHERE user_id=NEW.reviewer_user_id)='MENTOR'
            THEN 'MENTOR_ENDORSED' ELSE 'ADMIN_ASSIGNED' END,
            coalesce(NEW.approved_score,NEW.claimed_score),TRUE,CURRENT_TIMESTAMP WHERE NEW.audit_status='APPROVED'
          ON CONFLICT(student_id,tag_id) DO UPDATE SET proficiency_score=max(student_tag.proficiency_score,excluded.proficiency_score),
          is_verified=TRUE,source_type=excluded.source_type,verified_at=CURRENT_TIMESTAMP,updated_at=CURRENT_TIMESTAMP;
        END;
    """)
    for table in (
        "sys_user",
        "student_tag",
        "student_privacy_grant",
        "rec_weight_config",
    ):
        db.run(f"""CREATE TRIGGER touch_{table} AFTER UPDATE ON {table}
            BEGIN UPDATE {table} SET updated_at=CURRENT_TIMESTAMP WHERE rowid=NEW.rowid; END""")
    db.conn.executescript(translate(read("03").split("-- 第二部分")[0]))
    mv = translate(PROFILE_SOURCE)
    mv = mv.replace(
        "'is_verified', ranked.is_verified",
        "'is_verified', json(iif(ranked.is_verified,'true','false'))",
    )
    db.run("CREATE VIEW computed_profile AS " + mv)
    db.run("CREATE TABLE mv_student_profile_wide AS SELECT * FROM computed_profile")
    db.run("CREATE UNIQUE INDEX wide_key ON mv_student_profile_wide(student_id)")
    # Mirror the cumulative replay in 03 (d), including GPA trigger updates.
    facts = (
        "student_course_record",
        "student_competition_award",
        "student_research_output",
        "student_tag",
    )
    for table in facts:
        db.run(f"CREATE TEMP TABLE held_{table} AS SELECT * FROM {table}")
        db.run(f"DELETE FROM {table}")
    for term in db.all(
        "SELECT term_id, term_code, end_date, is_current FROM academic_term ORDER BY start_date ASC"
    ):
        for table in facts:
            where, args = "term_id = ?", (term["term_id"],)
            if table == "student_tag":
                where = "? OR substr(verified_at, 1, 10) <= ?"
                args = (term["is_current"], term["end_date"])
            db.run(
                f"INSERT INTO {table} SELECT * FROM held_{table} WHERE {where}", *args
            )
            db.run(f"DELETE FROM held_{table} WHERE {where}", *args)
        snapshot(db, term["term_id"])
    for table in facts:
        if db.all(f"SELECT 1 FROM held_{table} LIMIT 1"):
            raise RuntimeError(f"学期回放未恢复全部记录：{table}")
        db.run(f"DROP TABLE held_{table}")
    term = db.term()
    for s in db.all("SELECT student_id FROM student"):
        generate(db, s["student_id"], term, None)
    db.conn.commit()


def refresh(db):
    db.run("DELETE FROM mv_student_profile_wide")
    db.run("INSERT INTO mv_student_profile_wide SELECT * FROM computed_profile")


def snapshot(db, term):
    refresh(db)
    db.run(
        """INSERT INTO profile_snapshot(student_id,term_id,gpa_at_snapshot,total_credits_at_snapshot,composite_score,top_tags_json)
        SELECT student_id,?,cumulative_gpa,total_credits,composite_profile_score,top_tags_json
        FROM mv_student_profile_wide WHERE TRUE ON CONFLICT(student_id,term_id) DO UPDATE SET
        gpa_at_snapshot=excluded.gpa_at_snapshot,total_credits_at_snapshot=excluded.total_credits_at_snapshot,
        composite_score=excluded.composite_score,top_tags_json=excluded.top_tags_json,created_at=CURRENT_TIMESTAMP""",
        term,
    )
    for key in ["course", "skill", "competition", "research"]:
        db.run(
            f"""INSERT INTO profile_snapshot_dim(snapshot_id,category_id,dim_score,grade_rank)
            SELECT snapshot_id,category_id,{key}_dim_score,
                dense_rank() OVER(PARTITION BY grade_year ORDER BY {key}_dim_score DESC,student_id)
            FROM profile_snapshot JOIN mv_student_profile_wide USING(student_id)
            CROSS JOIN tag_category WHERE term_id=? AND category_code=?
            ON CONFLICT(snapshot_id,category_id) DO UPDATE SET dim_score=excluded.dim_score,grade_rank=excluded.grade_rank""",
            term,
            key.upper(),
        )


# Port only PL/pgSQL control flow. The score, eligibility, ranking, reasons and feedback use 02 verbatim.
SCORING = re.findall(
    r"IF FOUND THEN\s+(WITH stu AS .*?;)\s+END IF;", read("02"), re.DOTALL
)
assert len(SCORING) == 3


def generate(db, sid, term, config):
    refresh(db)
    for sql in SCORING:
        kind = re.search(r"rr.target_type = '(\w+)'", sql)[1]
        rows = db.all(
            """SELECT * FROM rec_weight_config WHERE target_type=? AND is_active
            AND (? IS NULL OR config_id=?) ORDER BY config_id DESC LIMIT 1""",
            kind,
            config,
            config,
        )
        if rows:
            query = (
                translate(sql)
                .replace("v_cfg.", ":")
                .replace("p_student_id", ":sid")
                .replace("p_term_id", ":term")
            )
            query = query.replace(
                "(rk.cumulative_gpa >= rk.required_gpa)",
                "json(iif(rk.cumulative_gpa >= rk.required_gpa,'true','false'))",
            )
            db.conn.execute(query, dict(rows[0], sid=sid, term=term))


def visible(db, mid, sid):
    s = db.one(
        "SELECT s.*,u.email,u.phone FROM student s JOIN sys_user u USING(user_id) WHERE student_id=?",
        sid,
    )
    viewer = db.one("SELECT user_id FROM mentor WHERE mentor_id=?", mid)
    levels = db.levels(mid, sid)
    hidden = "[已隐藏]"

    def show(key, value, masked, hide=hidden):
        return {"HIDDEN": hide, "FULL": value, "MASKED": masked}[levels[key]]

    def details(key, table, fields, reduced):
        if levels[key] == "HIDDEN":
            return []
        return db.all(
            f"SELECT {fields if levels[key] == 'FULL' else reduced} FROM {table} WHERE student_id=?",
            sid,
        )

    gpa, phone = s["cumulative_gpa"], s["phone"]
    grades, contact = "COURSE_GRADES", "CONTACT_INFO"
    summary = "|".join(
        k + ":" + levels[v]
        for k, v in (
            ("BASIC", "BASIC_PROFILE"),
            ("GRADES", grades),
            ("AWARDS", "COMPETITION_AWARDS"),
            ("RESEARCH", "RESEARCH_OUTPUTS"),
            ("TAGS", "TAG_DETAILS"),
            ("CONTACT", contact),
        )
    )
    db.run(
        """INSERT INTO profile_access_log(viewer_user_id,student_id,accessed_scopes,effective_visibility,access_purpose)
               VALUES(?,?,?,?,?)""",
        viewer["user_id"],
        sid,
        ",".join(levels),
        summary,
        "导师浏览学生画像",
    )
    return {
        "student_id": sid,
        "grade_year": s["grade_year"],
        "major_track": hidden
        if levels["BASIC_PROFILE"] == "HIDDEN"
        else s["major_track"],
        "student_no": show(
            "BASIC_PROFILE", s["student_no"], s["student_no"][:4] + "****"
        ),
        "full_name": show(
            "BASIC_PROFILE", s["full_name"], s["full_name"][0] + "**", "[匿名学生]"
        ),
        "visible_gpa": show(
            grades,
            f"{gpa:.2f}",
            ("GPA>=3.70" if gpa >= 3.7 else "GPA<3.70") + " (脱敏分段)",
        ),
        "visible_credits": show(grades, f"{s['total_credits']:.1f}", "[已脱敏]"),
        "visible_awards": details(
            "COMPETITION_AWARDS",
            "student_competition_award JOIN competition USING(competition_id)",
            "comp_name,comp_tier,award_tier,team_role,award_date",
            "comp_tier,award_tier",
        ),
        "visible_research": details(
            "RESEARCH_OUTPUTS",
            "student_research_output",
            "output_type,output_title,venue_or_pub,author_order",
            "output_type,author_order",
        ),
        "visible_tags": details(
            "TAG_DETAILS",
            "student_tag JOIN tag_definition USING(tag_id)",
            "tag_code,tag_name,proficiency_score,is_verified",
            "tag_name,is_verified",
        ),
        "visible_email": show(
            contact, s["email"], re.sub(r"(^.).*(@.*$)", r"\1***\2", s["email"])
        ),
        "visible_phone": show(
            contact,
            phone or "未填写",
            re.sub(r"(\d{3})\d{4}(\d{4})", r"\1****\2", phone or "未填写"),
        ),
        "effective_visibility": levels,
    }
