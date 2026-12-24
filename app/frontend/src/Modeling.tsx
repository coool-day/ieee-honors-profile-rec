import { useState, useEffect, useRef } from "react";
import {
  Search,
  Maximize,
  Plus,
  Minus,
  RotateCcw,
  Download,
  X,
  BookOpen,
  ChevronRight,
} from "lucide-react";
import { Row, useData, Loading, act, Tabs } from "./common";

const diagrams = `${import.meta.env.BASE_URL}diagrams/`;
const files = [
  "01_cdm_er_diagram",
  "02_pdm_26tables_diagram",
  "03_system_db_architecture",
];
const modes = { CDM: "CDM 概念模型", LDM: "LDM 逻辑模型", PDM: "PDM 物理模型" };
const categories = {
  tables: "数据表",
  materialized_views: "物化视图",
  views: "常规视图",
  indexes: "性能索引",
  trigger_groups: "触发器",
  routines: "过程与函数",
  auxiliary_indexes: "辅助索引",
};
const logical = (s: string) =>
  s
    ?.replace(/BIGSERIAL|SERIAL|BIGINT|SMALLINT|INT/, "整数")
    .replace(/VARCHAR\(\d+\)|TEXT/, "文本")
    .replace(/NUMERIC(\(.+\))?/, "数值")
    .replace("TIMESTAMPTZ", "时间戳")
    .replace("DATE", "日期")
    .replace("BOOLEAN", "布尔")
    .replace("JSONB", "结构化数据");
function sanitizeSvg(root: Element) {
  for (const el of [root, ...root.querySelectorAll("*")]) {
    if (/^(script|foreignObject|iframe|animate\w*|set)$/i.test(el.localName)) {
      el.remove();
      continue;
    }
    for (const attr of Array.from(el.attributes)) {
      if (
        /^on/i.test(attr.localName) ||
        (/^href$/i.test(attr.localName) && !attr.value.trim().startsWith("#"))
      )
        el.removeAttributeNode(attr);
    }
  }
}

function Inspector({ m, selected, choose, mode, focus }) {
  const [tab, set] = useState("tables");
  const all: Row[] = Object.keys(categories).flatMap((k) => m[k]);
  const item = all.find((o) => o.name === selected);
  useEffect(() => {
    const k = Object.keys(categories).find((k) =>
      m[k].some((o) => o.name === selected),
    );
    if (k) set(k);
  }, [selected]);
  return (
    <aside>
      <div className="between">
        <h2>
          <BookOpen size={19} />
          数据字典与 SQL
        </h2>
        {item && (
          <button onClick={() => choose("")} title="返回目录">
            <X size={18} />
          </button>
        )}
      </div>
      <div className="quick">
        {Object.entries(categories).map(([k, n]) => (
          <button
            key={k}
            className={tab === k ? "active" : ""}
            onClick={() => {
              choose("");
              set(k);
            }}
          >
            {n} {m[k].length}
          </button>
        ))}
      </div>
      {!item ? (
        m[tab].map((o) => (
          <button
            key={o.name}
            className="obj"
            onClick={() => {
              choose(o.name);
              focus(o.name);
            }}
          >
            <span>
              {o.title && (
                <b>
                  {o.title}
                  <br />
                </b>
              )}
              {o.name}
            </span>
            <ChevronRight size={15} />
          </button>
        ))
      ) : (
        <div className="dict">
          <h3>
            {item.title} {item.name}
          </h3>
          <p className="muted">{item.comment}</p>
          {item.columns?.map((c) => (
            <div className="field" key={c.name}>
              <b>{c.name}</b>{" "}
              <code>{mode === "LDM" ? logical(c.type) : c.type}</code>
              <div>
                {["pk", "fk", "uq", "required"]
                  .filter((k) => c[k])
                  .map((k) => (
                    <span className="badge" key={k}>
                      {k === "required" ? "NOT NULL" : k.toUpperCase()}
                    </span>
                  ))}
                {c.fk && (
                  <button
                    className="link"
                    onClick={() => {
                      choose(c.fk);
                      focus(c.fk);
                    }}
                  >
                    → {c.fk}.{c.ref}
                  </button>
                )}
              </div>
              {c.comment && <p>{c.comment}</p>}
              {c.sql.includes("CHECK") && (
                <code>{c.sql.slice(c.sql.indexOf("CHECK"))}</code>
              )}
            </div>
          ))}
          {item.checks?.length > 0 && (
            <details>
              <summary>CHECK 约束 ({item.checks.length})</summary>
              <pre>{item.checks.join("\n")}</pre>
            </details>
          )}
          {item.triggers?.map((t) => (
            <details key={t.name}>
              <summary>{t.name}</summary>
              <pre>{t.sql}</pre>
            </details>
          ))}
          <h3 className="mt-4">SQL 原文</h3>
          <pre>{item.sql}</pre>
        </div>
      )}
    </aside>
  );
}
export default function Modeling() {
  const m = useData("schema/model");
  const [mode, set] = useState("CDM"),
    [domain, filter] = useState(-1),
    [q, search] = useState(""),
    [selected, choose] = useState(""),
    [version, reset] = useState(0),
    [scale, zoom] = useState(1);
  const ref = useRef<HTMLDivElement>(null),
    view = useRef({ x: 0, y: 0, z: 1 }),
    drag = useRef<any>(null);
  const file = diagrams + files[mode === "CDM" ? 0 : 1];
  const svg = () => ref.current?.querySelector("svg");
  const node = (n: string) =>
    svg()?.querySelector<SVGGElement>('[data-node="' + CSS.escape(n) + '"]');
  function draw() {
    const s = svg(),
      { x, y, z } = view.current;
    if (s)
      s.style.transform = "translate(" + x + "px," + y + "px) scale(" + z + ")";
    zoom(z);
  }
  function fit() {
    const s = svg(),
      el = ref.current;
    if (!s || !el) return;
    const w = s.viewBox.baseVal.width,
      h = s.viewBox.baseVal.height;
    const z = Math.min(el.clientWidth / w, el.clientHeight / h);
    view.current = {
      x: (el.clientWidth - w * z) / 2,
      y: (el.clientHeight - h * z) / 2,
      z,
    };
    draw();
  }
  function focus(n: string) {
    const g = node(n),
      el = ref.current;
    if (!g || !el) return;
    const b = g.getBBox(),
      z = Math.min(
        1.2,
        el.clientWidth / (b.width + 40),
        el.clientHeight / (b.height + 60),
      );
    view.current = {
      x:
        el.clientWidth / 2 -
        (b.x + b.width / 2 + Number(g.dataset.dx || 0)) * z,
      y:
        el.clientHeight / 2 -
        (b.y + b.height / 2 + Number(g.dataset.dy || 0)) * z,
      z,
    };
    draw();
  }
  function magnify(
    f: number,
    x = ref.current!.clientWidth / 2,
    y = ref.current!.clientHeight / 2,
  ) {
    const v = view.current,
      z = Math.min(3, Math.max(0.06, v.z * f));
    v.x = x - ((x - v.x) * z) / v.z;
    v.y = y - ((y - v.y) * z) / v.z;
    v.z = z;
    draw();
  }
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    let alive = true;
    act(async () => {
      const res = await fetch(file + ".svg");
      if (!res.ok) throw Error("图纸加载失败 (HTTP " + res.status + ")");
      const src = await res.text();
      if (!alive) return;
      const s = new DOMParser().parseFromString(
        src,
        "image/svg+xml",
      ).documentElement;
      if (
        s.localName !== "svg" ||
        s.namespaceURI !== "http://www.w3.org/2000/svg"
      )
        throw Error("图纸加载失败");
      sanitizeSvg(s);
      if (mode === "LDM") {
        s.querySelector('[data-node="mv_student_profile_wide"]')?.remove();
        s.querySelectorAll('[data-node] text[text-anchor="end"]').forEach(
          (t) => {
            if (t.textContent) t.textContent = logical(t.textContent);
          },
        );
        s.querySelectorAll("text").forEach((t) => {
          if (t.textContent?.includes("物理数据模型"))
            t.textContent = "逻辑数据模型 / LDM";
          if (t.textContent?.includes("PostgreSQL 18"))
            t.textContent = "26 张逻辑表  /  47 条关系";
          if (t.textContent?.includes("物化视图"))
            t.textContent = "PK 主键    FK 外键    UQ 唯一键成员";
        });
      }
      const style = s.querySelector("style");
      if (style?.textContent)
        style.textContent = style.textContent.replace(
          "text{",
          "svg[data-plate] text{",
        );
      s.setAttribute("data-plate", "");
      el.replaceChildren(document.importNode(s, true));
      fit();
    });
    const wheel = (e: WheelEvent) => {
      e.preventDefault();
      const box = el.getBoundingClientRect();
      magnify(
        e.deltaY < 0 ? 1.16 : 1 / 1.16,
        e.clientX - box.left,
        e.clientY - box.top,
      );
    };
    el.addEventListener("wheel", wheel, { passive: false });
    const ro = new ResizeObserver(fit);
    ro.observe(el);
    return () => {
      alive = false;
      ro.disconnect();
      el.removeEventListener("wheel", wheel);
    };
  }, [mode, version, m]);
  const results = m
    ? [...m.tables, ...(mode === "PDM" ? m.materialized_views : [])].filter(
        (t) =>
          (domain < 0 || t.domain === domain) &&
          [t.name, t.title, ...t.columns.map((c) => c.name)].some((s) =>
            s.toLowerCase().includes(q.toLowerCase()),
          ),
      )
    : [];
  useEffect(() => {
    const names = new Set(results.map((r) => r.name));
    svg()
      ?.querySelectorAll<SVGGElement>("g[data-node],g[data-source]")
      .forEach((g) => {
        const { node: n, source: a, target: b } = g.dataset;
        g.style.opacity = (n ? names.has(n) : names.has(a!) && names.has(b!))
          ? "1"
          : ".09";
        g.classList.toggle("selected", !!n && n === selected);
      });
  }, [q, domain, selected, scale, version]);
  function start(e) {
    const g = e.target.closest("[data-node]");
    e.currentTarget.setPointerCapture(e.pointerId);
    drag.current = {
      g,
      x: e.clientX,
      y: e.clientY,
      dx: g ? Number(g.dataset.dx || 0) : view.current.x,
      dy: g ? Number(g.dataset.dy || 0) : view.current.y,
    };
    if (g) choose(g.dataset.node);
  }
  function move(e) {
    const d = drag.current;
    if (!d) return;
    const dx = e.clientX - d.x,
      dy = e.clientY - d.y;
    if (!d.g) {
      view.current.x = d.dx + dx;
      view.current.y = d.dy + dy;
      draw();
      return;
    }
    const x = d.dx + dx / view.current.z,
      y = d.dy + dy / view.current.z;
    Object.assign(d.g.dataset, { dx: x, dy: y });
    d.g.setAttribute("transform", "translate(" + x + "," + y + ")");
    const s = svg()!;
    s.querySelectorAll<SVGGElement>("g[data-source]").forEach((edge) => {
      const { source: a, target: b } = edge.dataset;
      if (a !== d.g.dataset.node && b !== d.g.dataset.node) return;
      const delta = (id: string) => [
        Number(node(id)!.dataset.dx || 0),
        Number(node(id)!.dataset.dy || 0),
      ];
      const A = delta(a!),
        B = delta(b!);
      const lines = edge.querySelectorAll("polyline");
      lines.forEach((line) => {
        const orig = (line.dataset.orig ??= line.getAttribute("points")!);
        const pts = orig.split(" ").map((x) => x.split(",").map(Number));
        const apply = (p: number[], offset: number[]) =>
          p.map((v, i) => v + offset[i]);
        const p = apply(pts[0], A),
          last = apply(pts.at(-1)!, B);
        const start = apply(pts[1], A),
          end = apply(pts.at(-2)!, B);
        const stub = (p: number[], q: number[]) =>
          p.map((v, i) => v + Math.sign(q[i] - v) * 45);
        const head = stub(p, start),
          tail = stub(last, end);
        const elbows =
          head[0] !== p[0] ? [[head[0], tail[1]]] : [[tail[0], head[1]]];
        const changed =
          a === b
            ? pts.map((t) => apply(t, A))
            : [p, head, ...elbows, tail, last];
        line.setAttribute("points", changed.map((t) => t.join(",")).join(" "));
      });
      const marks = Array.from(edge.children).filter(
        (t) => !["title", "polyline"].includes(t.localName),
      );
      marks.forEach((t, i) => {
        const off =
          (i < marks.length / 2 && marks.length !== 2) ||
          t.localName === "circle"
            ? A
            : B;
        t.setAttribute("transform", "translate(" + off.join(",") + ")");
      });
    });
  }
  async function download(ext: string) {
    if (mode !== "LDM") {
      const a = document.createElement("a");
      a.href = file + "." + ext;
      a.download = "";
      a.click();
      return;
    }
    const s = svg()!.cloneNode(true) as SVGSVGElement;
    s.removeAttribute("style");
    s.querySelectorAll("g").forEach((g) => g.removeAttribute("style"));
    const url = URL.createObjectURL(
      new Blob([new XMLSerializer().serializeToString(s)], {
        type: "image/svg+xml;charset=utf-8",
      }),
    );
    try {
      const a = document.createElement("a");
      a.download = "IEEE_Topic12_LDM." + ext;
      a.href = url;
      if (ext === "png") {
        const im = new Image();
        im.src = url;
        await im.decode();
        const c = document.createElement("canvas");
        c.width = im.width;
        c.height = im.height;
        c.getContext("2d")!.drawImage(im, 0, 0);
        a.href = c.toDataURL();
      }
      a.click();
    } finally {
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    }
  }
  if (!m) return <Loading />;
  function resetAll() {
    filter(-1);
    search("");
    choose("");
    reset((v) => v + 1);
  }
  return (
    <>
      <div className="between mb-4">
        <h1>建模与 ER 工作台</h1>
        <div className="actions">
          <a
            className="btn"
            href={diagrams + files[2] + ".svg"}
            target="_blank"
          >
            系统架构图
          </a>
          {["svg", "png"].map((ext) => (
            <button
              key={ext}
              className="btn"
              onClick={() => act(() => download(ext))}
            >
              <Download size={15} />
              导出高清 {ext.toUpperCase()}
            </button>
          ))}
        </div>
      </div>
      <section className="studio">
        <div className="between">
          <Tabs
            options={modes}
            style="seg"
            value={mode}
            onChange={(s) => {
              set(s);
              resetAll();
            }}
          />
          <span className="muted">
            {mode === "CDM"
              ? "26 实体（19 核心 + 7 关联实体）"
              : mode === "PDM"
                ? "26 物理表 + mv_student_profile_wide"
                : "26 逻辑表"}
          </span>
          <div className="finder">
            <Search size={16} />
            <input
              placeholder="搜索表名、字段或中文名"
              value={q}
              onChange={(e) => search(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter" && results[0]) {
                  choose(results[0].name);
                  focus(results[0].name);
                }
              }}
            />
            {q && (
              <div>
                {!results.length
                  ? "未找到匹配"
                  : results.map((t) => (
                      <button
                        key={t.name}
                        onClick={() => {
                          choose(t.name);
                          focus(t.name);
                          search("");
                        }}
                      >
                        {t.title} · {t.name}
                      </button>
                    ))}
              </div>
            )}
          </div>
        </div>
        <div className="filters">
          {["全部域", ...m.domains].map((n, i) => (
            <button
              key={n}
              onClick={() => filter(i - 1)}
              className={domain === i - 1 ? "active" : ""}
            >
              {!!i && <i style={{ background: m.colors[i - 1] }} />}
              {n}
            </button>
          ))}
        </div>
        <div className="workspace">
          <div className="relative min-w-0">
            <div
              className="canvas"
              ref={ref}
              onPointerDown={start}
              onPointerMove={move}
              onLostPointerCapture={() => (drag.current = null)}
            />
            <div className="ctrl">
              <button onClick={fit}>
                <Maximize size={15} />
                适配
              </button>
              <button title="缩小" onClick={() => magnify(0.8)}>
                <Minus size={16} />
              </button>
              {Math.round(scale * 100)}%
              <button title="放大" onClick={() => magnify(1.25)}>
                <Plus size={16} />
              </button>
              <button onClick={resetAll}>
                <RotateCcw size={15} />
                重置布局
              </button>
            </div>
          </div>
          <Inspector {...{ m, mode, selected, choose, focus }} />
        </div>
      </section>
    </>
  );
}
