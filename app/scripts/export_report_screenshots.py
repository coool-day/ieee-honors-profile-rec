"""Export the report from a local Edge session and a disposable PostgreSQL 18 cluster."""

import os
import shutil
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

import psycopg
from PIL import Image, ImageStat
from playwright.sync_api import expect, sync_playwright

APP = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(APP / "tests"))
from postgres_smoke import SQL, cluster
from seed_pg import seed
from smoke import call, server

OUT = APP.parent / "report_screenshots"
FIGURES = [
    ("01_modeling_cdm", "CDM 概念模型工作台中的 26 实体（19 核心 + 7 关联实体）"),
    ("02_modeling_ldm", "LDM 逻辑模型中的 26 张逻辑表与 47 条关系"),
    ("03_modeling_pdm_inspector", "PDM 中的推荐结果表 rec_result 及其字段与约束"),
    (
        "04_student_radar_snapshots",
        "陆明远（2024010001）的四维能力雷达图与四学期画像演化（2024 秋至 2026 春）",
    ),
    ("05_student_rec_rerank", "忽略首项并收藏次项后，学科竞赛推荐的前两名互换"),
    (
        "06_student_privacy_console",
        "学生将全体导师的课程成绩授权设为隐藏（COURSE_GRADES = HIDDEN）",
    ),
    ("07_mentor_privacy_hidden", "导师调阅时 GPA 与学分隐藏，其他字段按各自授权展示"),
    ("08_admin_audit_benchmark", "标签审核、物化视图执行计划对比与六项生效权限审计"),
    ("09_diagram_cdm_er", "学生画像与科研推荐系统概念实体联系图"),
    ("10_diagram_pdm_26tables", "PostgreSQL 18 物理数据模型与画像物化视图"),
    ("11_diagram_architecture", "系统分层与数据库对象协作关系"),
    (
        "12_scoring_transparency",
        "评分透明页的四维逐行验算、竞赛反馈重排与 E-R 对象血缘",
    ),
]


def capture(page, url, cfg):
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.on("response", lambda r: errors.append(r.url) if r.status >= 400 else None)
    page.set_default_timeout(15000)

    def click(label):
        page.get_by_text(label, exact=True).click()

    def shot(number, region=None):
        page.mouse.move(1, 1)
        page.evaluate("window.scrollTo(0, 0)")
        page.evaluate("document.fonts.ready")
        page.locator(".toast, .animate-spin").first.wait_for(state="hidden")
        page.wait_for_load_state("networkidle")
        page.wait_for_timeout(1200)  # ECharts canvas animation
        assert not errors, errors
        assert page.evaluate("document.body.scrollWidth <= innerWidth")
        path = OUT / (FIGURES[number - 1][0] + ".png")
        if region:
            # Keep the full page width and omit the unrelated student section.
            box = region.bounding_box()
            top = 0 if number == 4 else int(box["y"]) - 12
            clip = {
                "x": 0,
                "y": top,
                "width": 1440,
                "height": int(box["y"] + box["height"]) + 12 - top,
            }
            page.screenshot(path=path, clip=clip, full_page=True)
        else:
            page.screenshot(path=path, full_page=True)
        print(path.name, flush=True)

    page.goto(url + "/modeling")
    nodes = page.locator("svg[data-plate] [data-node]")
    expect(nodes).to_have_count(26)
    shot(1)
    click("LDM 逻辑模型")
    page.locator("svg[data-plate]").get_by_text("逻辑数据模型 / LDM").first.wait_for()
    expect(nodes).to_have_count(26)
    shot(2)
    click("PDM 物理模型")
    expect(nodes).to_have_count(27)
    page.locator(".finder input").fill("rec_result")
    page.locator(".finder button").filter(has_text="rec_result").first.click()
    expect(page.locator(".dict h3").first).to_contain_text("rec_result")
    shot(3)
    click("学生端")
    expect(page.locator(".hero")).to_contain_text("陆明远")
    expect(page.locator(".hero")).to_contain_text("2024010001")
    expect(page.locator(".graphs canvas")).to_have_count(2)
    snaps = call(url, "student/1/profile")["snapshots"]
    assert len(snaps) == 4 and snaps[0]["dimensions"] != snaps[1]["dimensions"]
    shot(4, page.locator(".graphs"))

    status = call(
        url, "system/db-connect", dict(cfg, mode="postgres", db="ieee_profile_rec")
    )
    assert status["mode"] == "postgres"
    page.reload()
    expect(page.locator(".db")).to_contain_text("PostgreSQL 18 实库")
    click("学科竞赛")
    cards = page.locator("article")
    expect(cards.first).to_contain_text("美国大学生数学建模竞赛")
    expect(cards.nth(1)).to_contain_text("ICPC")
    for i, label in enumerate(["不感兴趣", "收藏"]):
        cards.nth(i).get_by_text(label).click()
        expect(cards.nth(i).locator(".chosen")).to_have_text("已记录")
    click("重算推荐")
    expect(cards.first).to_contain_text("ICPC")
    expect(cards.nth(1)).to_contain_text("美国大学生数学建模竞赛")
    shot(5, page.locator("section").filter(has_text="个性化科研推荐"))
    click("隐私授权")
    grades = page.locator(".policy").filter(has_text="课程成绩")
    grades.get_by_text("隐藏", exact=True).click()
    expect(grades.locator(".active")).to_have_text("隐藏")
    shot(6)
    click("导师端")
    expect(grades).to_contain_text("[已隐藏]")
    expect(grades.locator(".badge")).to_have_text("隐藏")
    shot(7)
    with page.expect_response("**/api/admin/profile-benchmark") as measured:
        click("管理端")
    result = measured.value.json()
    assert result["mode"] == "postgres" and result["row_count"] == 6
    page.locator(".benchmark summary").click()
    for i, key in enumerate(["source", "wide"]):
        plan = page.locator(".plans pre").nth(i)
        expect(plan).to_have_text(result[key + "_plan_text"])
        assert "Execution Time" in plan.inner_text()
    page.get_by_text("学籍 · 完整可见　成绩 · 隐藏").wait_for()
    expect(page.get_by_text("审批", exact=True)).to_have_count(2)
    shot(8)
    click("评分透明")
    page.locator(".rec-math .seg").get_by_text("学科竞赛").click()
    expect(page.locator(".rec-arithmetic")).to_contain_text("89.07")
    expect(page.locator('.math-check[data-match="true"]')).to_have_count(6)
    expect(page.locator(".scoring canvas")).to_have_count(2)
    shot(12)
    return result


def index(result, version):
    lines = [
        "# 实验四报告插图索引",
        "",
        "图 1–8、12 由本机 Edge 在 1440 × 900 视口下以 2 倍像素密度采集。长页面保留完整内容，图 4、5 分别截取画像与推荐区域。图 9–11 直接复制自项目图纸目录。",
        "",
        "| 图号 | PNG | 像素 | 来源 | 建议 Word 图注 |",
        "| --- | --- | --- | --- | --- |",
    ]
    for n, (name, caption) in enumerate(FIGURES, 1):
        path = OUT / (name + ".png")
        assert path.stat().st_size > 0
        with Image.open(path) as im:
            variance = ImageStat.Stat(im.convert("L")).var[0]
            assert im.format == "PNG" and im.width >= 1400 and variance > 0, path
            size = f"{im.width}×{im.height}"
        print(f"{path.name} {size} variance={variance:.2f} PASS")
        mode = (
            "SQLite 镜像"
            if n <= 4
            else f"PostgreSQL {version}"
            if n <= 8 or n == 12
            else "项目原图"
        )
        lines.append(
            f"| {n} | [{path.name}]({path.name}) | {size} | {mode} | 图 {n}　{caption} |"
        )
    lines += [
        "",
        "## 数据与复现",
        "",
        "图 4 按四个学期回放课程、获奖、科研记录与标签认证时间。图 5–8 和图 12 使用同一隔离实库，依次完成 DISMISS、FAVORITE、重算、隐藏成绩、导师调阅、管理端审计和评分验算。",
        "",
        f"图 8 的 PostgreSQL {version} 实测共 {result['row_count']} 行。源表聚合与宽表直查的执行时间分别为 {result['source_ms']} ms 和 {result['wide_ms']} ms，规划时间分别为 {result['planning_source_ms']} ms 和 {result['planning_wide_ms']} ms。按执行时间计算加速 {result['speedup']:.2f}×，不计刷新开销。该结果仅代表这次小样本测量。",
        "",
        "图表取自 EXPLAIN (ANALYZE, FORMAT JSON)，展开面板中的 EXPLAIN ANALYZE 文本由另一次执行产生，计时可能不同。",
        "",
        "## PowerDesigner 16.7 Trial",
        "",
        "该 15 天试用版于 2026-12-04 安装。此前 COM 启动等待 12 秒后超时，可能与试用期已过或弹窗阻塞有关，实际原因未确认。未能自动导出 PowerDesigner GUI 截图。本次未再启动该软件，也未绕过授权检查。图 1–3 展示本项目的建模工作台。",
        "",
    ]
    (OUT / "README.md").write_text("\n".join(lines), encoding="utf-8")


def main():
    OUT.mkdir(exist_ok=True)
    with cluster() as cfg:
        with psycopg.connect(**cfg, dbname="postgres", autocommit=True) as conn:
            conn.execute("CREATE DATABASE ieee_profile_rec")
        with psycopg.connect(**cfg, dbname="ieee_profile_rec") as conn:
            assert conn.info.server_version // 10000 == 18
            version = conn.execute("SHOW server_version").fetchone()[0]
            for path in sorted(SQL.glob("0[12]_*.sql")):
                conn.execute(path.read_text(encoding="utf-8-sig"))
            seed(conn)
        with (
            tempfile.TemporaryDirectory(dir=APP) as tmp,
            patch.dict(os.environ, TEMP=tmp, TMP=tmp),
            server() as url,
            sync_playwright() as pw,
        ):
            browser = pw.chromium.launch(channel="msedge", headless=True)
            try:
                page = browser.new_page(
                    viewport={"width": 1440, "height": 900}, device_scale_factor=2
                )
                result = capture(page, url, cfg)
            finally:
                browser.close()
    for n, name in enumerate(
        ["01_cdm_er_diagram", "02_pdm_26tables_diagram", "03_system_db_architecture"], 8
    ):
        shutil.copyfile(
            SQL / "diagrams" / (name + ".png"), OUT / (FIGURES[n][0] + ".png")
        )
    index(result, version)


if __name__ == "__main__":
    main()
