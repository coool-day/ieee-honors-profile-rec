"""Load 03 into an existing, empty schema. Never runs the DROP statements in 01."""

import argparse
import re
from getpass import getpass
from pathlib import Path

import psycopg

SQL = Path(__file__).resolve().parent.parent / "database_design"


def seed(conn, verify=False):
    with conn.transaction():
        _load(conn, verify)


def _load(conn, verify):
    if conn.execute(
        "SELECT EXISTS(SELECT FROM sys_user) OR EXISTS(SELECT FROM academic_term)"
    ).fetchone()[0]:
        raise ValueError("检测到已有账号或学期，已停止。请使用未初始化的空表。")
    initial, checks = (
        next(SQL.glob("03_*.sql")).read_text(encoding="utf-8-sig").split("-- 第二部分")
    )
    conn.execute(initial)
    if verify:
        # CALL rejects scalar subqueries on PG18. Run each SELECT in this same
        # transaction, replacing only that numeric argument with its result.
        for letter, block in re.findall(
            r"-- 验证 \(([a-g])\)(.*?)(?=-- 验证 \([a-g]\)|\Z)", checks, re.DOTALL
        ):

            def resolve(match):
                return str(int(conn.execute(match[1]).fetchone()[0]))

            block = re.sub(
                r"^CALL [^;]+;",
                lambda m: re.sub(
                    r"\((SELECT (?:student|term)_id FROM \w+ WHERE [^()]+)\)",
                    resolve,
                    m[0],
                ),
                block,
                flags=re.MULTILINE,
            )
            result = conn.execute("-- " + block)
            counts = []
            while True:
                if result.description:
                    counts.append(len(result.fetchall()))
                if not result.nextset():
                    break
            print(f"03 ({letter}) rows={counts}")
    else:
        # Mirror demo.initialize: only dated facts change between captures.
        terms = dict(conn.execute("SELECT term_code, term_id FROM academic_term"))
        spring, current = terms["2025-SPRING"], terms["2025-FALL"]
        facts = (
            "student_course_record",
            "student_competition_award",
            "student_research_output",
        )
        for table in facts:
            conn.execute(
                f"""CREATE TEMP TABLE later_{table} ON COMMIT DROP AS
                WITH held AS (DELETE FROM {table} WHERE term_id = %s RETURNING *)
                SELECT * FROM held""",
                (current,),
            )
        conn.execute("CALL sp_create_term_snapshots(%s::int)", (spring,))
        for table in facts:
            conn.execute(f"INSERT INTO {table} SELECT * FROM later_{table}")
        # The procedure refreshes the materialized view before each capture.
        conn.execute("CALL sp_create_term_snapshots(%s::int)", (current,))
        for (sid,) in conn.execute("SELECT student_id FROM student"):
            conn.execute(
                "CALL sp_generate_recommendations(%s::bigint,%s::int,NULL)",
                (sid, current),
            )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--verify",
        action="store_true",
        help="运行 03 的验证段，含审批、反馈及隐私策略变更",
    )
    parser.add_argument("--user", default="postgres")
    parser.add_argument("--port", type=int, default=5432)
    args = parser.parse_args()
    with psycopg.connect(
        host="127.0.0.1",
        port=args.port,
        user=args.user,
        dbname="ieee_profile_rec",
        password=getpass("PostgreSQL password: "),
        connect_timeout=4,
    ) as conn:
        seed(conn, args.verify)
    print("Seed committed.")
