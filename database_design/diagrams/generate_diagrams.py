"""Build the report plates. A grid router reserves card bounds, connector labels and used tracks."""

import heapq
import math
import os
import sys
import tempfile
import xml.etree.ElementTree as ET
from html import escape
from itertools import pairwise
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from model import COLORS, DOMAINS, model
from PIL import Image, ImageStat
from playwright.sync_api import sync_playwright

M = model()
INK = "#122846"
SUB = "#516780"
NAMES = ["01_cdm_er_diagram", "02_pdm_26tables_diagram", "03_system_db_architecture"]
DIRECTIONS = [(1, 0), (-1, 0), (0, 1), (0, -1)]
G = 12
# SQL ordinal, zero marks space reserved for a wider card.
SLOTS = [
    [3, 1, 5, 10, 11, 6],
    [0, 4, 2, 9, 8, 7],
    [19, 20, 14, 13, 18, 17],
    [27, 0, 15, 12, 16, 0],
    [26, 25, 24, 23, 22, 21],
]


class Plate:
    def __init__(self, w, h, n, title, sub):
        self.name = NAMES[n]
        self.buf = [
            f'''<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
        <title>{title}</title><style>text{{font-family:"Microsoft YaHei",SimHei,"Segoe UI",sans-serif}}
        .code{{font-family:Consolas,"Microsoft YaHei",monospace}}</style>'''
        ]
        self.rect(0, 0, w, h, "#f8fafd")
        self.rect(0, 0, w, 136, INK)
        self.text(
            48,
            39,
            f"IEEE   /   HONORS PROGRAM     +     DATABASE DESIGN                                         FIG. 0{n + 1}",
            16,
            "#82d7f9",
            700,
        )
        self.text(46, 99, title, 38, "white", 700)
        self.text(w - 48, 91, sub, 21, "#e3ebfa", 500, "end")

    def put(self, s):
        self.buf.append(s)

    def rect(self, x, y, w, h, fill, r=0, stroke="none", alpha=1):
        self.put(
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}" stroke="{stroke}" fill-opacity="{alpha}"/>'
        )

    def text(self, x, y, s, size=16, color=INK, weight=500, anchor="start", code=False):
        self.put(
            f'<text x="{x}" y="{y}" class="{"code" if code else ""}" text-anchor="{anchor}" font-size="{size}" font-weight="{weight}" fill="{color}">{escape(str(s))}</text>'
        )

    def save(self):
        path = HERE / (self.name + ".svg")
        path.write_text("\n".join(self.buf + ["</svg>"]), encoding="utf-8")
        ET.parse(path)
        return path


class Router:
    def __init__(self, boxes, w, h):
        self.w, self.h = w, h
        self.boxes = boxes
        self.block = set()
        self.track = {}
        self.reserved = {}
        if concept:
            for name in M["cdm"]["associations"]:
                for p, q, d in self.ports(name):
                    self.reserved[p] = name
        for x, y, a, b in boxes.values():
            for i in range(x - 3, x + a + 4):
                for j in range(y - 2, y + b + 3):
                    self.block.add((i, j))

    def ports(self, name, side=0):
        x, y, w, h = self.boxes[name]
        diamond = concept and name in M["cdm"]["associations"]
        for dx, dy in DIRECTIONS:
            if side and dx != side:
                continue
            length = h if dx else w
            for offset in [length // 2] if diamond else range(3, length - 2, 3):
                px = x + (w if dx > 0 else 0) if dx else x + offset
                py = y + (h if dy > 0 else 0) if dy else y + offset
                port = (px + dx * 4, py + dy * 3)
                if port in self.block or port in self.track:
                    continue
                if any((px + dx * i, py + dy * i) in self.track for i in range(1, 4)):
                    continue
                yield port, (px, py), abs(offset - length // 2) * 0.15

    def route(self, a, b):
        src = list(self.ports(a, 1 if a == b else 0))
        dst = {p: q for p, q, _ in self.ports(b, -1 if a == b else 0)}
        # For a recursive FK choose two distinct ports on the same edge.
        if a == b:
            dst = {src[-1][0]: src[-1][1]}
            src = src[:1]
        heap = []
        dist = {}
        prev = {}
        for p, q, d in src:
            state = (p, 0)
            dist[state] = d
            heapq.heappush(heap, (d, state))
            prev[state] = q
        while heap:
            cost, state = heapq.heappop(heap)
            if cost > dist[state]:
                continue
            p, axis = state
            if p in dst:
                break
            for dx, dy in DIRECTIONS:
                pt = (p[0] + dx, p[1] + dy)
                if pt in self.reserved and pt not in dst:
                    continue
                new = 1 if dx else 2
                if pt in self.block or not (
                    1 <= pt[0] < self.w and 20 <= pt[1] < self.h
                ):
                    continue
                if p in self.track and axis != new:
                    continue
                if self.track.get(pt, 0) & new:
                    continue
                value = (
                    cost
                    + 1
                    + (6 if axis and axis != new else 0)
                    + (12 if pt in self.track else 0)
                )
                key = pt, new
                if value < dist.get(key, math.inf):
                    dist[key] = value
                    prev[key] = state
                    heapq.heappush(heap, (value, key))
        else:
            raise ValueError((a, b, len(src), len(dst)))
        path = [dst[p]]
        while state[1]:
            path.append(state[0])
            state = prev[state]
        path.extend([state[0], prev[state]])
        path.reverse()
        for p, q in pairwise(path):
            axis = 1 if p[1] == q[1] else 2
            for point in [p, q]:
                self.track[point] = self.track.get(point, 0) | axis
        for x, y in (path[1], path[-2]):
            for i in range(x - 1, x + 2):
                for j in range(y - 1, y + 2):
                    self.block.add((i, j))
        return [
            p
            for i, p in enumerate(path)
            if not i
            or i == len(path) - 1
            or (path[i - 1][0] == p[0]) != (path[i + 1][0] == p[0])
        ]


def network(cdm):
    global concept
    concept = cdm
    tables = M["tables"] + M["materialized_views"]
    W = 28 if cdm else 36
    dx = W + 14
    boxes = {}
    zones = {}
    top = 20
    for row in SLOTS:
        cards = []
        for col, num in enumerate(row):
            if num == 0 or (num == 27 and cdm):
                continue
            t = tables[num - 1]
            ht = (
                (16 if t.get("association") else 12)
                if cdm
                else 6 + 2 * len(t["columns"])
            )
            cards.append((t, col, ht))
        height = max(c[2] for c in cards) + 12
        for t, col, ht in cards:
            x = 2 + col * dx
            if row == SLOTS[1] and col < 3:
                x -= dx // 2
            if row == SLOTS[3] and col >= 2:
                x += dx // 2
            if t == tables[-1]:
                x += dx // 2
            d = t["domain"]
            box = (x + 7, top + (height - ht) // 2, W, ht)
            boxes[t["name"]] = box
            zones.setdefault(d, []).append((x, top, x + dx, top + height))
        top += height
    width = dx * 6 + 4
    plate = Plate(
        width * G,
        (top + 2) * G,
        0 if cdm else 1,
        "概念数据模型  /  CDM" if cdm else "物理数据模型  /  PDM",
        "19 个核心实体     +     7 个带属性联系     /     E-R"
        if cdm
        else f"PostgreSQL 18     /     {len(M['tables'])} 张 3NF 表     +     1 个物化视图     /     {len(M['foreign_keys'])} 条外键",
    )
    for i, (title, c) in enumerate(zip(DOMAINS, COLORS)):
        x = 50 + i * 235
        plate.rect(x, 174, 18, 18, c, 4)
        plate.text(x + 30, 191, f"0{i + 1}   {title}", 20, c, 700)
        z = zones[i]
        x0, y0, x1, y1 = [f(k) for f, k in zip((min, min, max, max), zip(*z))]
        if i == 3:
            y1 = max(k[3] for k in zones[2])
        plate.rect(
            x0 * G + 5,
            y0 * G + 5,
            (x1 - x0) * G - 10,
            (y1 - y0) * G - 10,
            c,
            20,
            c + "55",
            0.055,
        )
    legend = (
        "矩形  实体      ◇  带属性联系      端点  最小,最大      虚线  推荐目标三选一"
        if cdm
        else "PK  主键      FK  外键      UQ  唯一键成员      MV  物化视图      虚线  推荐目标三选一      箭头  指向被引用表"
    )
    plate.text(width * G - 50, 191, legend, 19, SUB, 500, "end")
    router = Router(boxes, width, top + 2)

    def distance(e):
        a, b = [boxes[e[k]] for k in ("source", "target")]
        return abs(a[0] - b[0]) + abs(a[1] - b[1])

    for e in sorted(M["foreign_keys"], key=distance):
        a, b = e["source"], e["target"]
        path = [(x * G, y * G) for x, y in router.route(a, b)]
        c = COLORS[next(t["domain"] for t in tables if t["name"] == a)]
        points = " ".join(f"{x},{y}" for x, y in path)
        style = 'stroke-dasharray="8 5"' if e["column"].startswith("target_") else ""
        plate.put(
            f'<g data-source="{a}" data-target="{b}" data-column="{e["column"]}"><title>{a}.{e["column"]} → {b}.{e["ref"]}</title>'
        )
        for color, sw, extra in [("#fff", 6, ""), (c, 2.2, style)]:
            plate.put(
                f'<polyline points="{points}" stroke="{color}" stroke-width="{sw}" {extra} fill="none" stroke-linejoin="round"/>'
            )
        for k, (x, y), (xx, yy), label in [
            (0, path[0], path[1], e["many"]),
            (1, path[-1], path[-2], e["one"]),
        ]:
            u, v = (xx > x) - (xx < x), (yy > y) - (yy < y)
            if cdm:
                # Merise participation is shown on the entity side of a diamond.
                if a in M["cdm"]["associations"] and e["column"] != "verified_by":
                    if not k:
                        continue
                    label = e["many"]
                cx, cy = x + u * 23, y + v * 17
                plate.rect(cx - 17, cy - 11, 34, 22, "white", 6, c)
                plate.text(cx, cy + 5, label, 14, c, 700, "middle")
            elif k:
                plate.put(
                    f'<path d="M{x} {y} l{u * 12 + v * 6} {v * 12 - u * 6} l{-v * 12} {u * 12} Z" fill="{c}"/>'
                )
            else:
                plate.put(f'<circle cx="{x}" cy="{y}" r="4.5" fill="{c}"/>')
        plate.put("</g>")
    for t in tables[: 26 if cdm else 27]:
        name = t["name"]
        x, y, w, h = [v * G for v in boxes[name]]
        cx, cy = x + w // 2, y + h // 2
        c = COLORS[t["domain"]]
        plate.put(
            f'<g data-node="{name}" data-domain="{t["domain"]}" data-box="{x} {y} {w} {h}">'
        )
        if cdm and t["association"]:
            plate.put(
                f'<polygon points="{cx},{y} {x + w},{cy} {cx},{y + h} {x},{cy}" fill="white" stroke="{c}" stroke-width="2"/>'
            )
            plate.text(cx, cy - 9, t["title"], 21, c, 700, "middle")
            plate.text(cx, cy + 15, name, 15, INK, 600, "middle", True)
            col = next(k["name"] for k in t["columns"] if not k["pk"] and not k["fk"])
            plate.text(cx, cy + 39, col, 14, SUB, 500, "middle", True)
        elif cdm:
            plate.rect(x, y, w, h, "white", 12, c)
            plate.rect(x + 16, y + 18, 6, h - 36, c, 3)
            plate.text(x + 38, y + 43, t["title"], 23, c, 700)
            plate.text(x + 38, y + 77, name, 18, INK, 600, "start", True)
            plate.text(
                x + 38,
                y + 112,
                "#  " + t["columns"][0]["name"],
                17,
                SUB,
                500,
                "start",
                True,
            )
        else:
            plate.rect(x, y, w, h, "white", 10, c)
            plate.rect(x, y, w, 61, c, 9)
            plate.rect(x, y + 48, w, 13, c)
            plate.text(x + 16, y + 25, t["title"], 18, "white", 700)
            plate.text(x + 16, y + 48, name, 17, "white", 500, "start", True)
            plate.text(
                x + w - 16,
                y + 34,
                "MV" if t == tables[-1] else f"{tables.index(t) + 1:02}",
                18,
                "white",
                700,
                "end",
            )
            for i, col in enumerate(t["columns"]):
                yy = y + 80 + i * 24
                if i % 2:
                    plate.rect(x + 1, yy - 17, w - 2, 24, "#f2f6fa")
                for j, (key, color) in enumerate(
                    [("pk", "#a25706"), ("fk", "#1d55ae"), ("uq", "#077768")]
                ):
                    if col.get(key):
                        plate.rect(x + 9 + j * 27, yy - 14, 25, 18, color, 4)
                        plate.text(
                            x + 21 + j * 27, yy, key.upper(), 12, "white", 700, "middle"
                        )
                dtype = col["type"]
                plate.text(x + 96, yy, col["name"], 15, INK, 500, "start", True)
                plate.text(x + w - 10, yy, dtype, 14, SUB, 500, "end", True)
        plate.put("</g>")
    return plate.save()


def architecture():
    p = Plate(
        2220,
        1270,
        2,
        "系统与数据库架构",
        "IEEE 荣誉班     /     学生画像与科研推荐系统",
    )
    mv = M["materialized_views"][0]["name"]
    view, perf, card = [v["name"] for v in M["views"]]
    refresh, snapshot, score, mask = [v["name"] for v in M["routines"]]
    steps = [
        (
            "事务数据层",
            "OLTP   /   PostgreSQL 18",
            [
                "26 张 3NF 表  ·  47 条外键",
                "用户与学期  /  四维学术事实",
                "标签与审核  /  画像快照",
                "推荐与反馈  /  隐私与审计",
                "6 个独立性能索引  +  5 个部分唯一索引",
            ],
        ),
        (
            "触发器与一致性",
            "TRIGGERS   /   3 GROUPS",
            [
                "自动维护 updated_at",
                "成绩变更同步 GPA 与学分",
                "审核流转校验与标签认证",
                "trg_course_record_sync_gpa",
                "trg_tag_audit_after_update",
            ],
        ),
        (
            "画像聚合层",
            "MATERIALIZED VIEW",
            [
                mv,
                refresh + "()",
                "课程 30%   技能 25%   竞赛 20%   科研 25%",
                "Top 6 标签  /  JSONB + GIN",
                view,
            ],
        ),
        (
            "快照与推荐引擎",
            "ANALYTICS   /   RANKING",
            [
                snapshot,
                score,
                "年级分区排名  /  四维分数",
                "精确匹配 + 父标签 60% + GPA 校验",
                perf,
            ],
        ),
        (
            "隐私与访问审计",
            "VISIBILITY   /   AUDIT",
            [
                mask,
                card,
                "指定导师 → 仅管理员 → 全体导师 → 默认",
                "FULL   /   MASKED   /   HIDDEN",
                "profile_access_log",
            ],
        ),
        (
            "三角色交互平台",
            "WEB   /   FastAPI + React",
            [
                "学生  ·  成长画像、申报与推荐反馈",
                "导师  ·  按授权检视候选人",
                "学业中心  ·  审批、调参与访问审计",
                "建模工作台  ·  CDM / LDM / PDM",
                "单进程服务  ·  SQLite 演示镜像",
            ],
        ),
    ]
    for i, (title, sub, lines) in enumerate(steps):
        c = COLORS[i]
        x = 70 + (i if i < 3 else 5 - i) * 735
        y = 204 if i < 3 else 692
        p.rect(x, y, 610, 390, "white", 18, "#c9d6e6")
        p.rect(x + 30, y + 30, 68, 68, c, 14)
        p.text(x + 64, y + 76, "0" + str(i + 1), 30, "white", 700, "middle")
        p.text(x + 120, y + 58, title, 30, INK, 700)
        p.text(x + 120, y + 94, sub, 18, c, 700)
        p.rect(x + 30, y + 123, 550, 2, "#e1e9f1")
        for j, line in enumerate(lines):
            code = "_" in line and " " not in line
            p.text(
                x + 34,
                y + 175 + 45 * j,
                line,
                22,
                c if code else SUB,
                600 if code else 500,
                "start",
                code,
            )
        if i != 5:
            d = (
                "M1845 605 v76 l-10 -14 m10 14 l10 -14"
                if i == 2
                else f"M{x + 621 if i < 2 else x - 11} {y + 195} h{103 if i < 2 else -103} l{-14 if i < 2 else 14} -10 m{14 if i < 2 else -14} 10 l{-14 if i < 2 else 14} 10"
            )
            p.put(f'<path d="{d}" stroke="{c}" fill="none" stroke-width="4"/>')
    p.rect(70, 1140, 2080, 80, INK, 12)
    p.text(
        1110,
        1192,
        "反馈闭环      /      曝光  ·  点击  ·  收藏  ·  投递  ·  忽略      →      rec_feedback_log      →      权重修正与重排",
        25,
        "white",
        600,
        "middle",
    )
    return p.save()


def verify():
    for n, name in enumerate(NAMES):
        root = ET.parse(HERE / (name + ".svg"))
        if n < 2:
            assert len(root.findall(".//*[@data-source]")) == len(M["foreign_keys"])
            assert len(root.findall(".//*[@data-node]")) == 26 + n
        with Image.open(HERE / (name + ".png")) as im:
            var = ImageStat.Stat(im.convert("L")).var[0]
            assert im.width >= 1800 and var > 100
            print(f"{name} SVG + PNG {im.width}x{im.height} variance={var:.2f} PASS")


if __name__ == "__main__":
    if "--check" not in sys.argv:
        paths = [network(True), network(False), architecture()]
        with tempfile.TemporaryDirectory(dir=HERE) as tmp:
            os.environ["TEMP"] = os.environ["TMP"] = tmp
            from contextlib import ExitStack

            with ExitStack() as stack:
                pw = stack.enter_context(sync_playwright())
                browser = pw.chromium.launch(channel="msedge", headless=True)
                stack.callback(browser.close)
                for path in paths:
                    size = {
                        k: int(ET.parse(path).getroot().get(k))
                        for k in ["width", "height"]
                    }
                    page = browser.new_page(viewport=size, device_scale_factor=1.5)
                    page.goto(path.as_uri())
                    page.evaluate("document.fonts.ready")
                    # Test the actual installed fonts, including FK cardinality labels.
                    collisions = page.evaluate("""() => {
                        const boxes = Array.from(document.querySelectorAll('text'), el =>
                            ({r:el.getBBox(),name:el.textContent}));
                        const hit=[];
                        boxes.forEach(({r:a,name},i) => {
                            if (a.x<0 || a.y<0 || a.right>innerWidth || a.bottom>innerHeight)
                                hit.push([name,'outside']);
                            for (const {r:b,name:other} of boxes.slice(0,i)){
                                if (a.left<b.right && b.left<a.right && a.top<b.bottom && b.top<a.bottom)
                                    hit.push([name,other]);
                            }
                        });
                        return hit;
                    }""")
                    assert not collisions, (path.name, len(collisions), collisions[:10])
                    page.screenshot(path=str(path.with_suffix(".png")))
                    page.close()
    verify()
