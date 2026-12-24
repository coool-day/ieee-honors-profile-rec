"""Shared Edge assertions for both SPA routes and the Pages hash route."""

from playwright.sync_api import expect


def check_scoring(page, route):
    expect(page).to_have_url(route)
    expect(page.locator("nav a")).to_have_text(
        ["学生端", "导师端", "管理端", "评分透明", "建模工作台"]
    )
    expect(page.locator(".lineage tbody tr")).to_have_count(5)
    switch = page.get_by_label("切换学生")
    selector = page.get_by_label("验算推荐对象")
    cards = page.locator(".formula-card")
    expect(cards.locator("h3")).to_have_text(["课程", "技能", "竞赛", "科研"])
    expect(page.locator(".formula-card .ledger").first).to_contain_text("96.30 × 4.00")

    def layout():
        assert page.evaluate("""() => document.documentElement.scrollWidth <= innerWidth
            && [...document.querySelectorAll(".scoring section")].every(el => el.scrollWidth <= el.clientWidth + 1)
            && [...document.querySelectorAll("nav a")].every(a => a.offsetTop === document.querySelector("nav a").offsetTop)""")
        expect(page.locator(".scoring canvas")).to_have_count(2)
        for chart in page.locator(".scoring canvas").all():
            expect(chart).to_be_visible()
            assert chart.bounding_box()["width"] >= 240

    names = ["陆明远", "林雨桐", "吴浩宇", "周可欣", "徐嘉伟", "何致远"]
    courses = ["94.14", "92.43", "91.43", "89.55", "93.40", "88.33"]
    for sid, name in enumerate(names, 1):
        switch.select_option(str(sid))
        expect(page.locator(".score-banner")).to_contain_text(name)
        expect(cards.first.locator(".math-check b")).to_have_text(
            [courses[sid - 1]] * 2
        )
        expect(cards.locator('[data-match="true"]')).to_have_count(4)
        expect(page.locator('.composite [data-match="true"]')).to_have_count(1)
        if sid == 6:
            expect(cards.nth(1).locator(".math-check b")).to_have_text(["0.00"] * 2)
        layout()
        for kind in ["导师", "科研课题", "学科竞赛"]:
            page.locator(".rec-math .seg").get_by_text(kind, exact=True).click()
            expect(selector.locator("option")).to_have_count(4)
            for index in range(4):
                selector.select_option(index=index)
                target = (
                    selector.locator("option:checked").inner_text().split(maxsplit=1)[1]
                )
                expect(page.locator(".rec-arithmetic")).to_contain_text(target)
                expect(
                    page.locator('.rec-arithmetic [data-match="true"]')
                ).to_have_count(1)
                values = page.locator(".rec-arithmetic b").all_inner_texts()
                assert len(values) == 2 and values[0] == values[1], (
                    name,
                    target,
                    values,
                )
    page.set_viewport_size({"width": 390, "height": 844})
    switch.select_option("1")
    expect(page.locator(".score-banner")).to_contain_text("陆明远")
    page.locator(".rec-math .seg").get_by_text("科研课题").click()
    selector.select_option(index=1)
    layout()
    page.set_viewport_size({"width": 1440, "height": 990})
    print(
        "Edge scoring 1440/390 | 6 students, 24 dimensions, 6 composites, 72 recommendations PASS"
    )
