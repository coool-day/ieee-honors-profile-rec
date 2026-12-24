"""Build and exercise the Pages subpath in temporary storage. No API server."""

import os
import re
import shutil
import socket
import subprocess
import tempfile
import threading
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from playwright.sync_api import expect, sync_playwright
from scoring_browser import check_scoring

APP = Path(__file__).resolve().parents[1]
BASE = "/ieee-honors-profile-rec/"


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def build(root):
    site = root / BASE.strip("/")
    subprocess.run(
        [
            "node",
            "--input-type=module",
            "-e",
            "import {build} from 'vite'; await build({build:{outDir:process.argv[1]}})",
            str(site),
        ],
        cwd=APP / "frontend",
        env=dict(
            os.environ,
            VITE_STATIC_MODE="1",
            VITE_BASE=BASE,
            GOMAXPROCS="2",
            RAYON_NUM_THREADS="2",
        ),
        check=True,
    )
    (site / ".nojekyll").touch()
    (site / "diagrams").mkdir()
    for file in (APP.parent / "database_design" / "diagrams").iterdir():
        if file.suffix in (".svg", ".png"):
            shutil.copyfile(file, site / "diagrams" / file.name)


def check(browser, url):
    errors, requests = [], []
    page = browser.new_page(viewport={"width": 1440, "height": 990})
    page.set_default_timeout(9000)
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.on("console", lambda m: errors.append(m.text) if m.type == "error" else None)
    page.on("requestfailed", lambda r: errors.append(r.url))
    page.on(
        "response",
        lambda r: errors.append((r.status, r.url)) if r.status >= 400 else None,
    )
    page.on("request", lambda r: requests.append(r.url))
    page.add_init_script("""
        window.drawn = new Set();
        const ctx = CanvasRenderingContext2D.prototype, draw = ctx.fillText;
        ctx.fillText = function(text, ...args) {
          window.drawn.add(text);
          return draw.call(this, text, ...args);
        };
    """)

    def click(label):
        page.get_by_text(label, exact=True).first.click()

    def navigate(role):
        page.locator(f'nav a[href="#/{role}"]').click()
        expect(page).to_have_url(url + "#/" + role)

    page.goto(url + "#/student")
    expect(page.locator(".graphs canvas")).to_have_count(2)
    page.wait_for_function("""() => drawn.has('2024 秋季') && drawn.has('2026 春季') && drawn.has('2025 春季') && drawn.has('2025 秋季')
        && [...drawn].some(t => String(t).includes('94.14'))""")
    page.evaluate("drawn.clear()")
    click("年级排名")
    page.wait_for_function("() => drawn.has('3') && drawn.has('1')")
    assert page.evaluate(r"() => ![...drawn].some(t => /^\d+\.\d+$/.test(t))")
    click("学科竞赛")
    cards = page.locator("article")
    expect(cards).to_have_count(4)
    expect(cards.nth(0)).to_contain_text("美国大学生数学建模竞赛")
    expect(cards.nth(1)).to_contain_text("ICPC")
    expect(cards.first).to_contain_text("国际级")
    cards.nth(0).get_by_text("不感兴趣").click()
    toast = page.locator(".toast")
    expect(toast).to_be_visible()
    assert toast.bounding_box()["y"] > 800
    cards.nth(1).get_by_text("收藏").click()
    click("重算推荐")
    expect(cards.nth(0)).to_contain_text("ICPC")
    expect(cards.nth(0).locator(".score")).to_contain_text("89.07")
    expect(cards.nth(1)).to_contain_text("美国大学生数学建模竞赛")
    expect(cards.nth(1).locator(".score")).to_contain_text("86.39")
    print("Edge radar + 4 terms | DISMISS/FAVORITE 1,2 -> 2,1 (86.39, 89.07) PASS")

    click("查看验算 →")
    check_scoring(page, url + "#/scoring")
    page.locator(".rec-math .seg").get_by_text("学科竞赛").click()
    expect(page.locator(".rec-arithmetic")).to_contain_text("89.07")
    page.get_by_label("验算推荐对象").select_option(index=1)
    expect(page.locator(".rec-arithmetic")).to_contain_text("86.39")
    expect(page.locator(".rec-arithmetic")).to_contain_text("(-15.00)")
    navigate("student")
    click("隐私授权")
    grades = page.locator(".policy").filter(has_text="课程成绩")
    grades.get_by_text("隐藏", exact=True).click()
    expect(grades.locator(".active")).to_have_text("隐藏")
    navigate("admin")
    logs = (
        page.locator("section").filter(has_text="画像访问审计日志").locator("tbody tr")
    )
    expect(page.locator(".tiles")).to_be_visible()
    expect(logs).to_have_count(0)
    navigate("mentor")
    expect(grades).to_contain_text("[已隐藏]")
    navigate("admin")
    expect(logs).to_have_count(1)
    expect(logs).to_contain_text("学籍 · 完整可见　成绩 · 隐藏")
    conversion = page.locator("section").filter(has_text="推荐转化效果")
    expect(conversion.locator("th")).to_have_text(
        ["方向", "平均分", "曝光", "点击", "点击率", "投递率"]
    )
    benchmark = page.locator(".benchmark")
    expect(benchmark).to_contain_text("静态参考数据")
    expect(benchmark).to_contain_text("当前为 GitHub Pages 静态演示参考数据")
    expect(benchmark.get_by_text("重新实测")).to_be_disabled()
    expect(benchmark.locator("canvas")).to_be_visible()
    benchmark.locator("summary").click()
    expect(benchmark.locator("pre")).to_have_text(
        [
            re.compile("参考计划节选.*Merge Left Join", re.DOTALL),
            re.compile("参考计划节选.*mv_student_profile_wide", re.DOTALL),
        ]
    )
    page.locator(".slider input").first.fill("0.30")
    click("保存并重算")
    expect(page.locator(".note").filter(has_text="当期平均分")).to_contain_text(
        "24 条结果"
    )
    navigate("scoring")
    expect(page.locator(".rule-grid .equation")).to_contain_text("标签 0.30")
    expect(page.locator(".rule-grid .equation")).to_contain_text("= 0.85")
    expect(page.locator('.rec-arithmetic [data-match="true"]')).to_have_count(1)
    navigate("admin")
    print("Admin weight 0.45 -> 0.30, sum 0.85, 24 regenerated, live math PASS")
    print("Edge static benchmark reference + BASIC:FULL PASS")
    print("Edge COURSE_GRADES=HIDDEN [已隐藏] | access logs 0 -> 1 PASS")

    pending = page.locator(".tiles strong").nth(1)
    expect(pending).to_have_text("2")
    page.locator("tr").filter(has_text="陆明远").get_by_text("审批").click()
    click("确认审批")
    expect(pending).to_have_text("1")
    page.get_by_text("审批", exact=True).click()
    page.locator('[name="audit_status"]').select_option("REJECTED")
    expect(page.locator('[name="approved_score"]')).to_be_disabled()
    assert page.locator(".dialog form").evaluate(
        "form => !new FormData(form).has('approved_score')"
    )
    click("确认审批")
    expect(pending).to_have_text("0")
    click("刷新画像宽表")
    page.get_by_text("画像刷新完成 · 6 人").wait_for()
    navigate("student")
    expect(page.locator(".chips")).to_contain_text("PostgreSQL")
    click("标签申报")
    expect(page.locator("tbody")).to_contain_text("通过")
    expect(page.locator(".seg button")).to_have_text(
        ["课程 · 3", "技能 · 5", "竞赛 · 1", "科研 · 10"]
    )
    expect(page.locator(".tree")).to_contain_text("算法设计与分析（荣誉）")
    click("技能 · 5")
    expect(page.locator(".tree")).to_contain_text("PostgreSQL")
    print(
        "Edge pending 2 -> 1 -> 0 | reject without score + 4 tag groups + wide refresh 6 PASS"
    )

    def test_svg(route):
        response = route.fetch()
        body = (
            response.text()
            .replace(
                "<svg ",
                '<svg xmlns:xlink="http://www.w3.org/1999/xlink" onload="void 0" ',
                1,
            )
            .replace(
                "</svg>",
                """<defs id="fixture"><script/><foreignObject/><iframe/>
            <a href=" javascript:void(0)" onclick="void 0"/>
            <a xlink:href="https://example.invalid/"/>
            <a href="#fixture"/></defs></svg>""",
            )
        )
        route.fulfill(response=response, body=body)

    page.route("**/01_cdm_er_diagram.svg", test_svg, times=1)
    navigate("modeling")
    nodes = page.locator("svg[data-plate] [data-node]")
    expect(nodes).to_have_count(26)
    expect(page.locator('#fixture [href="#fixture"]')).to_have_count(1)
    assert page.locator("svg[data-plate]").evaluate(
        """svg => !svg.hasAttribute('onload') &&
        [...svg.querySelector('#fixture').children].every(el =>
          el.localName === 'a' && [...el.attributes].every(a => a.value === '#fixture'))"""
    )
    diagrams = url + "diagrams/"
    assert diagrams + "01_cdm_er_diagram.svg" in requests
    click("LDM 逻辑模型")
    page.locator("svg[data-plate]").get_by_text("逻辑数据模型 / LDM").first.wait_for()
    expect(nodes).to_have_count(26)
    click("PDM 物理模型")
    expect(nodes).to_have_count(27)
    assert requests.count(diagrams + "02_pdm_26tables_diagram.svg") == 2
    link = page.get_by_text("系统架构图")
    assert link.evaluate("a => a.href") == diagrams + "03_system_db_architecture.svg"
    assert page.evaluate(
        "async url => (await fetch(url)).ok", link.get_attribute("href")
    )
    for ext in ("SVG", "PNG"):
        with page.expect_download() as download:
            click("导出高清 " + ext)
        assert (
            download.value.suggested_filename
            == "02_pdm_26tables_diagram." + ext.lower()
        )
        assert not download.value.failure()
    assert requests.count(url + "static-seed.json") == 1
    print("Edge CDM/LDM/PDM 26/26/27 nodes | architecture, SVG + PNG downloads PASS")

    page.locator(".db").click()
    expect(page.locator(".dialog")).to_contain_text(r".\app\start_app.ps1")
    with page.expect_navigation():
        click("重置浏览器演示数据")
    expect(nodes).to_have_count(26)
    navigate("admin")
    expect(pending).to_have_text("2")
    expect(logs).to_have_count(0)
    page.set_viewport_size({"width": 390, "height": 844})
    navigate("student")
    cards.first.wait_for()
    assert page.evaluate("document.body.scrollWidth<=innerWidth")
    assert not any("/api/" in r for r in requests)
    assert not errors, errors
    print(
        "Edge reset + deep link + mobile | console/page errors=0 failed requests=0 HTTP errors=0 API requests=0 PASS"
    )


def main():
    with (
        tempfile.TemporaryDirectory(dir=APP) as tmp,
        tempfile.TemporaryDirectory(dir=APP) as artifacts,
    ):
        os.environ["TEMP"] = os.environ["TMP"] = artifacts
        root = Path(tmp)
        build(root)
        with ThreadingHTTPServer(
            ("127.0.0.1", 0), partial(Handler, directory=tmp)
        ) as http:
            worker = threading.Thread(target=http.serve_forever)
            worker.start()
            try:
                with sync_playwright() as pw:
                    browser = pw.chromium.launch(channel="msedge", headless=True)
                    try:
                        check(browser, f"http://127.0.0.1:{http.server_port}{BASE}")
                    finally:
                        browser.close()
            finally:
                http.shutdown()
                worker.join()
        with socket.socket() as probe:
            probe.settimeout(0.5)
            assert probe.connect_ex(http.server_address) != 0
        print(f"STATIC STOP {http.server_port} listening=False")
    assert not root.exists()
    print("Temporary staging directory removed PASS")


if __name__ == "__main__":
    main()
