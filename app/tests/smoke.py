"""Run only against an in-memory demo, or an explicitly generated disposable cluster."""

import json
import os
import socket
import sys
import tempfile
import threading
import time
from contextlib import contextmanager
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import Request, urlopen

import uvicorn

APP = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(APP))
os.environ["IEEE_FORCE_DEMO"] = "1"


@contextmanager
def server():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        url = f"http://127.0.0.1:{port}"
        service = uvicorn.Server(
            uvicorn.Config(
                "backend.main:app", log_level="error", host="127.0.0.1", port=port
            )
        )
        thread = threading.Thread(
            target=service.run, kwargs={"sockets": [sock]}, daemon=True
        )
        thread.start()
        try:
            for _ in range(200):
                if service.started:
                    break
                if not thread.is_alive():
                    raise RuntimeError("Startup failed")
                time.sleep(0.05)
            assert service.started
            yield url
        finally:
            service.should_exit = True
            thread.join(10)
            sock.close()
            assert not thread.is_alive()
            with socket.socket() as probe:
                probe.settimeout(0.4)
                assert probe.connect_ex(("127.0.0.1", port)) != 0
            print(f"STOP {port} listening=False")


def call(url, path, body=None, method=None, expected=200):
    data = json.dumps(body).encode() if body is not None else None
    req = Request(
        url + "/api/" + path, data, {"Content-Type": "application/json"}, method=method
    )
    try:
        with urlopen(req, timeout=30) as r:
            assert r.status == expected
            return json.load(r)
    except HTTPError as e:
        assert e.code == expected, (path, e.code, e.read())
        return None


def check_history(profiles, overview):
    terms = ["2024-FALL", "2025-SPRING", "2025-FALL", "2026-SPRING"]
    assert [t["term_code"] for t in overview["terms"] if t["is_current"]] == terms[-1:]
    assert overview["snapshots"] == 24 and overview["recommendations"] == 72
    for item in profiles:
        history = item["snapshots"]
        assert [t["term_code"] for t in history] == terms
        assert all(
            len(s["dimensions"]) == 4
            and all(d["grade_rank"] >= 1 for d in s["dimensions"])
            for s in history
        )
        enrolled = terms[2:] if item["wide"]["grade_year"] == 2025 else terms
        assert {c["term_code"] for c in item["courses"]} == set(enrolled)
        assert len({(c["term_id"], c["course_id"]) for c in item["courses"]}) == len(
            item["courses"]
        )

    def series(index, category, key="dim_score"):
        return [
            float(d[key])
            for s in profiles[index]["snapshots"]
            for d in s["dimensions"]
            if d["category_code"] == category
        ]

    assert [float(s["composite_score"]) for s in profiles[0]["snapshots"]] == [
        50.65,
        54.23,
        76.76,
        89.34,
    ]
    assert series(0, "SKILL") == [85, 86, 88, 88]
    assert series(0, "COMPETITION") == [9, 22, 88, 88]
    assert series(0, "RESEARCH") == [0, 0, 36, 86]
    assert series(0, "COURSE", "grade_rank")[:2] == [2, 1]
    assert series(1, "COURSE", "grade_rank")[:2] == [1, 2]
    assert series(5, "SKILL") == [0] * 4
    assert all(
        float(d["dim_score"]) == 0
        for s in profiles[5]["snapshots"][:2]
        for d in s["dimensions"]
    )
    print(
        "4 terms | 24 snapshots | 96 dimensions | skill 85/86/88/88 | course crossover PASS"
    )


def smoke(url, mode="demo"):
    def api(*args, **kw):
        return call(url, *args, **kw)

    with urlopen(url + "/") as r:
        assert (
            r.status == 200
            and "text/html" in r.headers["Content-Type"]
            and b'id="root"' in r.read()
        )
    status = api("system/status")
    assert status["mode"] == mode
    counts = status["counts"]
    for table, size in {
        "student": 6,
        "mentor": 4,
        "academic_admin": 1,
        "academic_term": 4,
        "course": 8,
        "competition": 6,
        "research_project": 5,
        "tag_definition": 19,
        "tag_audit_request": 4,
        "rec_weight_config": 3,
        "privacy_scope": 6,
    }.items():
        assert counts[table] == size
    m = api("schema/model")
    sizes = [
        len(a)
        for a in [
            m["tables"],
            m["cdm"]["entities"],
            m["cdm"]["associations"],
            m["materialized_views"],
            m["views"],
            m["indexes"],
            m["trigger_groups"],
            m["routines"],
            m["foreign_keys"],
        ]
    ]
    assert sizes == [26, 19, 7, 1, 3, 6, 3, 4, 47]
    print(mode, "GET / 200 HTML | schema", sizes)
    benchmark = api("admin/profile-benchmark")
    assert benchmark["mode"] == mode and benchmark["row_count"] == 6
    source, wide = benchmark["source_ms"], benchmark["wide_ms"]
    assert source > 0 and wide > 0 and benchmark["speedup"] == round(source / wide, 2)
    for key in ("source", "wide"):
        assert benchmark[key + "_plan_node"]
        plan = benchmark[key + "_plan_text"]
        planning = benchmark["planning_" + key + "_ms"]
        if mode == "postgres":
            assert (
                planning >= 0 and "Execution Time" in plan and "Planning Time" in plan
            )
            assert (
                "student_course_record"
                if key == "source"
                else "mv_student_profile_wide"
            ) in plan
        else:
            assert planning is None and "SCAN" in plan
            assert "EXPLAIN QUERY PLAN" in benchmark["note"]
    print(f"{mode} benchmark {source} / {wide} ms | {benchmark['speedup']}x PASS")
    assert len(api("student/list")) == 6 and len(api("mentor/list")) == 4
    base = "student/1/"
    p = api(base + "profile")
    assert (
        p["wide"]["full_name"] == "陆明远"
        and float(p["wide"]["cumulative_gpa"]) == 4.19
    )
    profiles = [p] + [api(f"student/{sid}/profile") for sid in range(2, 7)]
    overview = api("admin/overview")
    check_history(profiles, overview)
    current = next(t for t in overview["terms"] if t["is_current"])
    for item in profiles:
        rows = api(f"student/{item['wide']['student_id']}/recommendations")
        assert {r["term_id"] for r in rows} == {current["term_id"]}
        assert len(rows) == 12 and all(
            sum(r["target_type"] == kind for r in rows) == 4
            for kind in ("MENTOR", "PROJECT", "COMPETITION")
        )
    assert len(p["tag_tree"]) == 19 and max(t["depth"] for t in p["tag_tree"]) == 3
    courses = {
        t["tag_code"]: t for t in p["tag_tree"] if t["category_code"] == "COURSE"
    }
    assert set(courses) == {"COURSE_FOUND", "COURSE_ALGO_HONORS", "COURSE_DB_SYS"}
    root = courses.pop("COURSE_FOUND")
    assert root["depth"] == 1 and all(
        t["depth"] == 2 and t["parent_tag_id"] == root["tag_id"]
        for t in courses.values()
    )
    freshman = profiles[-1]
    for student in (p, freshman):
        assert any(
            t["tag_code"] == "COURSE_ALGO_HONORS" and t["is_verified"]
            for t in student["tags"]
        )
        assert any(
            a["tag_code"] == "COURSE_ALGO_HONORS" and a["audit_status"] == "APPROVED"
            for a in student["audits"]
        )
    assert float(freshman["wide"]["skill_dim_score"]) == 0
    assert list(map(float, p["radar"].values())) == [94.14, 88, 88, 86]
    print("radar", p["radar"], "snapshots=24 recommendations=72")
    assert overview["pending"] == 2
    assert {
        (item["wide"]["student_no"], a["tag_code"])
        for item in profiles
        for a in item["audits"]
        if a["audit_status"] == "PENDING"
    } == {("2024010001", "SKILL_PG_DB"), ("2025010006", "COMP_ALGO")}

    def submit(tag):
        a = api(
            base + "tag-audit",
            {"tag_id": tag, "claimed_score": 95, "evidence_desc": "课程实验"},
        )
        assert a["audit_status"] == "PENDING"
        return "admin/audits/" + str(a["audit_id"]) + "/review"

    audit = submit(1)
    assert api(
        audit,
        {"audit_status": "APPROVED", "approved_score": 97, "review_comment": "通过"},
    )["reviewed_at"]
    api(audit, {"audit_status": "REJECTED"}, expected=409)
    assert api(submit(2), {"audit_status": "REJECTED"})["audit_status"] == "REJECTED"
    assert any(
        t["tag_id"] == 1 and t["is_verified"] is True
        for t in api(base + "profile")["tags"]
    )
    assert api("admin/profile-wide/refresh", {})["count"] == 6
    assert float(api(base + "profile")["wide"]["skill_dim_score"]) == 91
    print("PENDING -> APPROVED verified=True | REJECTED | repeat=409 | refresh=6")

    def score():
        r = api(base + "recommendations/generate", {})
        assert len(r) == 12
        return {i["rec_id"]: i for i in r if i["target_type"] == "COMPETITION"}

    before = score()
    a, b = list(before)[:2]
    assert [(before[k]["rec_rank"], before[k]["target_name"]) for k in (a, b)] == [
        (1, "美国大学生数学建模竞赛"),
        (2, "ICPC 国际大学生程序设计竞赛亚洲区域赛"),
    ]
    assert [float(before[k]["total_score"]) for k in (a, b)] == [88.64, 87.87]
    for rec, action in [(a, "DISMISS"), (b, "FAVORITE")]:
        api(f"recommendations/{rec}/feedback", {"action_type": action})
    after = score()
    assert [after[k]["rec_rank"] for k in (a, b)] == [2, 1]
    assert [float(after[k]["score_breakdown"]["feedback_adj_raw"]) for k in (a, b)] == [
        -15,
        8,
    ]
    print(
        "DISMISS/FAVORITE ranks 1,2 -> 2,1 | scores",
        *[after[k]["total_score"] for k in (a, b)],
    )
    assert [float(after[k]["total_score"]) for k in (b, a)] == [89.07, 86.39]
    for rec, action in [
        (a, "IMPRESSION"),
        (a, "CLICK"),
        (b, "IMPRESSION"),
        (b, "APPLY"),
    ]:
        api(f"recommendations/{rec}/feedback", {"action_type": action})
    perf = api("admin/rec-performance")
    assert len(perf) == 3
    group = next(r for r in perf if r["target_type"] == "COMPETITION")
    scores = [
        Decimal(str(r["total_score"]))
        for sid in range(1, 7)
        for r in api(f"student/{sid}/recommendations")
        if r["target_type"] == "COMPETITION"
    ]
    mean = (sum(scores) / len(scores)).quantize(Decimal(".01"), rounding=ROUND_HALF_UP)
    assert group["total_recommendations"] == len(scores) == 24
    assert Decimal(str(group["avg_total_score"])) == mean
    assert [
        group[k + "_cnt"]
        for k in ("impression", "click", "favorite", "apply", "dismiss")
    ] == [2, 1, 1, 1, 1]
    assert float(group["ctr_pct"]) == 50 and float(group["apply_rate_pct"]) == 4.17
    print(
        f"6 events on 2 recommendations | count=24 mean={mean} CTR=50% apply=4.17% PASS"
    )
    assert len(api("mentor/1/students")) == 6

    def visit(mid=1):
        return api(f"mentor/{mid}/student/1/profile")

    assert (
        visit()["visible_gpa"] == "4.19"
        and "*" in visit()["visible_email"]
        and "*" not in visit(2)["visible_email"]
    )

    def privacy(kind, level, mid=None, scope="COURSE_GRADES"):
        api(
            base + "privacy",
            {
                "scope_code": scope,
                "grantee_type": kind,
                "visibility_level": level,
                "grantee_mentor_id": mid,
            },
            "PUT",
        )

    n = len(api("admin/access-logs"))
    privacy("ALL_MENTORS", "HIDDEN")
    assert visit()["visible_gpa"] == "[已隐藏]"
    logs = api("admin/access-logs")
    assert len(logs) == n + 1
    assert logs[0]["effective_visibility"] == (
        "BASIC:FULL|GRADES:HIDDEN|AWARDS:FULL|RESEARCH:FULL|TAGS:FULL|CONTACT:MASKED"
    )
    print(logs[0]["effective_visibility"], "PASS")
    privacy("ALL_MENTORS", "FULL")
    privacy("ADMIN_ONLY", "FULL")
    privacy("SPECIFIC_MENTOR", "MASKED", 2)
    assert visit()["visible_gpa"] == "[已隐藏]" and "脱敏" in visit(2)["visible_gpa"]
    print("COURSE_GRADES=HIDDEN visible_gpa=[已隐藏] log +1 | priority PASS")
    privacy("ALL_MENTORS", "HIDDEN", scope="BASIC_PROFILE")
    assert visit()["major_track"] == "[已隐藏]"
    assert api("mentor/1/students")[0]["major_track"] == "[已隐藏]"
    print("BASIC_PROFILE=HIDDEN major_track=[已隐藏] profile + directory PASS")
    assert api("admin/snapshots/create", {"term_id": current["term_id"]})["count"] == 6
    w = api("admin/weights")[0]
    w.update(w_tag_match=0.1, recalculate=True)
    diff = api("admin/weights/" + str(w["config_id"]), w, "PUT")
    assert (
        diff["after"]["count"] == 24 and diff["before"]["mean"] != diff["after"]["mean"]
    )
    print("snapshots=6 | weight recompute=24 PASS")


def scoring_test(url):
    from playwright.sync_api import sync_playwright
    from scoring_browser import check_scoring

    errors = []
    with (
        tempfile.TemporaryDirectory(dir=APP) as tmp,
        patch.dict(os.environ, TEMP=tmp, TMP=tmp),
        sync_playwright() as pw,
    ):
        browser = pw.chromium.launch(channel="msedge", headless=True)
        try:
            page = browser.new_page(viewport={"width": 1440, "height": 990})
            page.on("pageerror", lambda e: errors.append(str(e)))
            page.on(
                "console",
                lambda m: errors.append(m.text) if m.type == "error" else None,
            )
            page.on("requestfailed", lambda r: errors.append(r.url))
            page.on(
                "response", lambda r: errors.append(r.url) if r.status >= 400 else None
            )
            page.set_default_timeout(7000)
            page.goto(url + "/scoring")
            check_scoring(page, url + "/scoring")
            assert not errors, errors
        finally:
            browser.close()


def browser_test(url):
    from playwright.sync_api import sync_playwright

    errors = []
    with tempfile.TemporaryDirectory(dir=APP) as tmp:
        os.environ["TEMP"] = os.environ["TMP"] = tmp
        with sync_playwright() as pw:
            browser = pw.chromium.launch(channel="msedge", headless=True)
            try:
                p = browser.new_page(viewport={"width": 1440, "height": 990})
                p.set_default_timeout(6000)
                p.on("pageerror", lambda e: errors.append(str(e)))
                p.on(
                    "response",
                    lambda r: (
                        errors.append((r.status, r.url)) if r.status >= 400 else None
                    ),
                )
                p.goto(url)

                def shot(name):
                    p.wait_for_timeout(1050)
                    assert p.evaluate("document.body.scrollWidth<=innerWidth"), name
                    if "--shots" in sys.argv:
                        p.screenshot(path=str(APP / (name + ".png")))

                def click(s):
                    p.get_by_text(s, exact=True).first.click()

                p.locator("article").first.wait_for()
                shot("desktop")
                click("公开算分规则 →")
                p.locator(".formula-card").first.wait_for()
                p.get_by_label("切换学生").select_option("6")
                p.locator(".score-banner").filter(has_text="何致远").wait_for()
                click("学生端")
                p.locator(".hero").filter(has_text="何致远").wait_for()
                p.get_by_text("入学前的快照", exact=False).wait_for()
                click("查看验算 →")
                p.locator(".score-banner").filter(has_text="何致远").wait_for()
                p.get_by_label("切换学生").select_option("1")
                p.locator(".score-banner").filter(has_text="陆明远").wait_for()
                click("学生端")
                p.locator("article").first.wait_for()
                click("年级排名")
                click("科研课题")
                click("收藏")
                click("重算推荐")
                p.wait_for_timeout(400)
                click("标签申报")
                p.locator("textarea").fill("浏览器测试")
                click("提交申报")
                p.wait_for_timeout(300)
                click("隐私授权")
                p.locator(".policy").first.wait_for()
                click("导师端")
                p.locator(".policy").first.wait_for()
                shot("mentor")
                click("管理端")
                p.get_by_text("SQLite 镜像实测", exact=True).wait_for()
                with p.expect_response("**/api/admin/profile-benchmark") as rerun:
                    click("重新实测")
                assert rerun.value.json()["mode"] == "demo"
                p.locator(".benchmark summary").click()
                p.locator(".plans pre").first.wait_for()
                click("审批")
                click("确认审批")
                p.locator(".dialog").wait_for(state="hidden")
                click("刷新画像宽表")
                shot("admin")
                click("建模工作台")
                p.locator("[data-node]").first.wait_for()
                shot("model")
                click("PDM 物理模型")
                p.locator('[data-node="mv_student_profile_wide"]').wait_for()
                p.locator(".finder input").fill("cumulative_gpa")
                p.locator(".finder button").first.click()
                p.locator(".dict").wait_for()
                click("LDM 逻辑模型")
                p.wait_for_timeout(400)
                assert p.locator("[data-node]").count() == 26
                card = p.locator('[data-node="student"]')
                before = card.bounding_box()
                x, y = before["x"] + 20, before["y"] + 20
                p.mouse.move(x, y)
                p.mouse.down()
                p.mouse.move(x + 35, y + 15, steps=6)
                p.mouse.up()
                assert abs(card.bounding_box()["x"] - before["x"] - 35) < 2
                click("重置布局")
                p.wait_for_timeout(350)
                with p.expect_download() as download:
                    click("导出高清 PNG")
                assert download.value.suggested_filename.endswith(".png")
                p.locator(".db").click()
                p.locator('input[name="password"]').wait_for()
                p.keyboard.press("Escape")
                click("学生端")
                p.set_viewport_size({"width": 390, "height": 844})
                p.locator("article").first.wait_for()
                shot("mobile")
                assert not errors, errors
                print(
                    "Edge desktop + mobile | student / mentor / admin / CDM LDM PDM PASS"
                )
            finally:
                browser.close()


def check_sync():
    from backend.main import runtime

    with runtime.session() as db:

        def totals():
            return db.one(
                "SELECT cumulative_gpa,total_credits FROM student WHERE student_id=1"
            )

        default = totals()
        db.run(
            "UPDATE student_course_record SET grade_point=0,is_passed=false WHERE record_id=1"
        )
        assert (
            totals()["total_credits"] == 18.5
            and totals()["cumulative_gpa"] < default["cumulative_gpa"]
        )
        db.run(
            "UPDATE student_course_record SET grade_point=4.08,is_passed=true WHERE record_id=1"
        )
        assert totals() == default
        db.run("""INSERT INTO student_course_record(student_id,course_id,term_id,numeric_score,grade_point)
            VALUES(1,6,2,88,3.70)""")
        assert totals()["total_credits"] == 25.5
        db.run("DELETE FROM student_course_record WHERE student_id=1 AND course_id=6")
        assert totals() == default
    print("SQLite GPA/credits INSERT UPDATE DELETE PASS")


if __name__ == "__main__":
    with server() as url:
        check_sync()
        if "--browser" in sys.argv:
            scoring_test(url)
        smoke(url)
        if "--browser" in sys.argv:
            browser_test(url)
