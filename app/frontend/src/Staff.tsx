import { useState } from "react";
import {
  BookOpenCheck,
  ShieldCheck,
  SlidersHorizontal,
  RefreshCw,
  ChartColumn,
  ScrollText,
  Layers,
  ClipboardCheck,
  Users,
} from "lucide-react";
import {
  useData,
  Row,
  api,
  Loading,
  act,
  Chart,
  Tabs,
  Heading,
  Table,
  enumName,
  termName,
  targets,
  notify,
  Modal,
  date,
} from "./common";

export function Mentor({ mentor: m }) {
  const base = "mentor/" + m.mentor_id + "/";
  const students = useData(base + "students"),
    [sid, set] = useState(0),
    [v, update] = useState(0);
  const id = sid || students?.[0]?.student_id;
  return (
    <div className="stack">
      <section className="lab">
        <div className="between">
          <Heading icon={BookOpenCheck}>
            {m.full_name}　{m.lab_name}
          </Heading>
          <span className="badge">
            指导名额 {m.current_mentee_count} / {m.max_mentee_quota}
          </span>
        </div>
        <p className="my-3">{m.research_summary}</p>
        <div className="flex flex-wrap gap-2">
          {m.tags.map((t) => (
            <span className="badge" key={t.tag_id}>
              {t.tag_name}
            </span>
          ))}
        </div>
        {m.projects.map((t) => (
          <p className="mt-3" key={t.project_id}>
            {t.project_title}
            <span className="muted">
              　·　
              {enumName(t.project_status)}
              {t.project_status === "RECRUITING" &&
                " · " + t.recruit_quota + " 人"}
              　·　GPA ≥ {t.required_gpa}
            </span>
          </p>
        ))}
      </section>
      <div className="mentor-grid">
        <section>
          <Heading icon={Users}>候选学生</Heading>
          <div className="tree">
            {students?.map((s) => (
              <button
                className={s.student_id === id ? "active" : ""}
                onClick={() => set(s.student_id)}
                key={s.student_id}
              >
                {s.full_name}　{s.student_no}
              </button>
            ))}
          </div>
        </section>
        <section>
          <div className="between">
            <Heading icon={ShieldCheck}>授权画像</Heading>
            <button className="btn" onClick={() => update(v + 1)}>
              <RefreshCw size={15} />
              重新调阅
            </button>
          </div>
          <p className="muted mt-2">
            每次调阅都会记录访问人、访问时间与生效权限。
          </p>
          {id && (
            <Detail
              key={id}
              path={base + "student/" + id + "/profile"}
              version={v}
            />
          )}
        </section>
      </div>
    </div>
  );
}
function Detail({ path, version }) {
  const p = useData(path, version);
  if (!p) return <Loading />;
  const fields = {
    BASIC_PROFILE: [
      "基础学籍档案",
      [p.full_name, p.student_no, p.grade_year + " 级", p.major_track].join(
        "　",
      ),
    ],
    COURSE_GRADES: [
      "课程成绩与 GPA",
      "GPA " + p.visible_gpa + "　已修学分 " + p.visible_credits,
    ],
    COMPETITION_AWARDS: [
      "学科竞赛获奖",
      p.visible_awards.map((a) =>
        [
          a.comp_name,
          enumName(a.comp_tier),
          enumName(a.award_tier),
          enumName(a.team_role),
          a.award_date,
        ]
          .filter(Boolean)
          .join(" · "),
      ),
    ],
    RESEARCH_OUTPUTS: [
      "科研经历成果",
      p.visible_research.map((a) =>
        [
          a.output_title,
          enumName(a.output_type),
          a.venue_or_pub,
          "署名 " + a.author_order,
        ]
          .filter(Boolean)
          .join(" · "),
      ),
    ],
    TAG_DETAILS: [
      "能力标签明细",
      p.visible_tags.map((t) =>
        [t.tag_name, t.proficiency_score, t.is_verified ? "已认证" : "未认证"]
          .filter((x) => x != null)
          .join(" · "),
      ),
    ],
    CONTACT_INFO: ["个人联系方式", p.visible_email + "　" + p.visible_phone],
  };
  return Object.entries(fields).map(([k, [name, value]]) => {
    const l = p.effective_visibility[k];
    return (
      <div className="policy" key={k}>
        <div className="between">
          <h3>{name}</h3>
          <span className={"badge " + l}>{enumName(l)}</span>
        </div>
        <div className="mt-2 text-slate-600">
          {l === "HIDDEN"
            ? "[已隐藏]"
            : Array.isArray(value)
              ? value.length
                ? value.map((t, i) => <p key={i}>{t}</p>)
                : "暂无记录"
              : value}
        </div>
      </div>
    );
  });
}
function Weights({ config, reload }) {
  const [w, set] = useState(config),
    [diff, compare] = useState<Row>();
  const fields = {
    w_tag_match: "标签匹配",
    w_academic_gpa: "学业基础",
    w_competition: "竞赛表现",
    w_research: "科研素养",
    w_feedback_adj: "反馈调整",
  };
  return (
    <>
      <p className="muted my-4">{config.config_name}</p>
      {Object.entries(fields).map(([k, n]) => (
        <label className="slider" key={k}>
          {n}
          <input
            type="range"
            min="0"
            max={Math.max(1, config[k])}
            step=".01"
            value={w[k]}
            onChange={(e) => set({ ...w, [k]: +e.target.value })}
          />
          <b>{Number(w[k]).toFixed(2)}</b>
        </label>
      ))}
      <button
        className="primary mt-3"
        onClick={() =>
          act(async () => {
            const r = await api(
              "admin/weights/" + config.config_id,
              { ...w, recalculate: true },
              "PUT",
            );
            compare(r);
            reload();
            notify("已保存权重并重算全班当期推荐");
          })
        }
      >
        保存并重算
      </button>
      {diff && (
        <p className="note mt-3">
          当期平均分 {diff.before.mean ?? "—"} → {diff.after.mean}　共{" "}
          {diff.after.count} 条结果
        </p>
      )}
    </>
  );
}
function ProfileBenchmark() {
  const [version, rerun] = useState(0);
  const result = useData("admin/profile-benchmark", version);
  if (!result) return <Loading />;
  const planning = result.planning_source_ms != null;
  const mode = {
    postgres: "PostgreSQL 18 实测",
    demo: "SQLite 镜像实测",
    static: "静态参考数据",
  }[result.mode];
  const labels = ["源表多表聚合", "物化视图直查"];
  const chart = {
    animation: false,
    legend: { top: 0, icon: "roundRect", itemGap: 24 },
    tooltip: { trigger: "axis" },
    grid: { left: 106, right: 74, top: 32, bottom: 26 },
    xAxis: {
      type: "value",
      splitNumber: 4,
      splitLine: { lineStyle: { type: "dashed", color: "#e1e8f2" } },
    },
    yAxis: {
      type: "category",
      inverse: true,
      axisTick: { show: false },
      axisLine: { show: false },
      data: planning ? ["Execution Time", "Planning Time"] : ["查询耗时"],
    },
    series: ["source", "wide"].map((key, i) => ({
      name: labels[i] + " (ms)",
      type: "bar",
      data: [
        result[key + "_ms"],
        ...(planning ? [result["planning_" + key + "_ms"]] : []),
      ],
      barMaxWidth: 18,
      itemStyle: { borderRadius: [0, 4, 4, 0] },
      label: { show: true, position: "right", color: "#344563" },
    })),
  };
  return (
    <section className="benchmark">
      <div className="between">
        <Heading icon={ChartColumn}>
          物化视图 vs 源表联查性能对比（EXPLAIN ANALYZE）
        </Heading>
        <div className="actions flex-wrap">
          <span className={"badge " + (result.is_reference ? "MASKED" : "")}>
            {mode}
          </span>
          <strong className="badge FULL">
            {result.speedup == null
              ? "低于计时精度"
              : "加速 " + result.speedup.toFixed(2) + "×"}
          </strong>
          <button
            className="btn"
            disabled={result.is_reference}
            onClick={() => rerun((n) => n + 1)}
          >
            <RefreshCw size={15} />
            重新实测
          </button>
        </div>
      </div>
      <div className={planning ? "mt-4" : "mt-4 compact"}>
        <Chart option={chart} />
      </div>
      <p className="muted">
        宽表 {result.row_count} 行 · 加速比仅按执行耗时计算。{result.note}
      </p>
      <details className="mt-4">
        <summary className="font-semibold text-blue-700">
          {planning ? "EXPLAIN ANALYZE" : "EXPLAIN QUERY PLAN"} 执行计划
        </summary>
        <div className="plans">
          {["source", "wide"].map((key, i) => (
            <div className="min-w-0" key={key}>
              <h3>
                {labels[i]} · {result[key + "_plan_node"]}
              </h3>
              <pre>{result[key + "_plan_text"]}</pre>
            </div>
          ))}
        </div>
      </details>
    </section>
  );
}

const scopes = {
  BASIC: "学籍",
  GRADES: "成绩",
  AWARDS: "竞赛",
  RESEARCH: "科研",
  TAGS: "标签",
  CONTACT: "联系",
};
function visibility(text: string) {
  return text
    .split("|")
    .map((entry) => {
      const [scope, level] = entry.split(":");
      return level ? (scopes[scope] ?? scope) + " · " + enumName(level) : entry;
    })
    .join("　");
}

export function Admin() {
  const [v, update] = useState(0),
    [audit, review] = useState<Row>(),
    [term, choose] = useState(0),
    [kind, set] = useState("MENTOR"),
    [busy, run] = useState(""),
    [report, show] = useState("");
  const overview = useData("admin/overview", v),
    audits = useData("admin/audits", v),
    weights = useData("admin/weights", v),
    logs = useData("admin/access-logs", v),
    perf = useData("admin/rec-performance", v);
  const reload = () => update((x) => x + 1);
  if (!overview || !audits || !weights || !logs || !perf) return <Loading />;
  const current =
    overview.terms.find((t) => t.is_current)?.term_id ||
    overview.terms[0]?.term_id;
  const config = weights.find((w) => w.target_type === kind);
  function maintain(key) {
    act(async () => {
      run(key);
      try {
        const r = await api("admin/" + key, { term_id: term || current });
        show(
          (r.term_id ? "快照写入" : "画像刷新") +
            "完成 · " +
            r.count +
            " 人 · " +
            r.elapsed_ms +
            " ms",
        );
        reload();
      } finally {
        run("");
      }
    });
  }
  const chart = {
    color: ["#2563b8", "#008272", "#b86600", "#7c49b6", "#bf395a"],
    legend: { bottom: 0 },
    tooltip: { trigger: "axis" },
    grid: { top: 24, left: 36, right: 10, bottom: 65 },
    xAxis: { type: "category", data: perf.map((r) => targets[r.target_type]) },
    yAxis: { type: "value", minInterval: 1 },
    series: Object.entries({
      impression_cnt: "曝光",
      click_cnt: "点击",
      favorite_cnt: "收藏",
      apply_cnt: "投递",
      dismiss_cnt: "忽略",
    }).map(([k, name]) => ({
      type: "bar",
      name,
      data: perf.map((r) => r[k]),
      barMaxWidth: 22,
      itemStyle: { borderRadius: [4, 4, 0, 0] },
    })),
  };
  return (
    <div className="stack">
      <div className="between">
        <h1>学业发展中心</h1>
        <span>{overview.admin.full_name}　·　管理员</span>
      </div>
      <div className="tiles">
        {Object.entries({
          profiles: "学生画像",
          pending: "待审申报",
          snapshots: "学期快照",
          recommendations: "推荐结果",
        }).map(([k, n]) => (
          <section key={k}>
            {n}
            <strong>{overview[k]}</strong>
          </section>
        ))}
      </div>
      <section>
        <div className="between">
          <Heading icon={Layers}>画像维护</Heading>
          <div className="actions">
            <button
              disabled={!!busy}
              className="btn"
              onClick={() => maintain("profile-wide/refresh")}
            >
              <RefreshCw size={15} />
              刷新画像宽表
            </button>
            <select
              aria-label="快照学期"
              value={term || current}
              onChange={(e) => choose(+e.target.value)}
            >
              {overview.terms.map((t) => (
                <option value={t.term_id} key={t.term_id}>
                  {termName(t.term_code)}
                </option>
              ))}
            </select>
            <button
              className="primary"
              disabled={!!busy}
              onClick={() => maintain("snapshots/create")}
            >
              生成学期快照
            </button>
          </div>
        </div>
        <p className="muted mt-3">
          {busy
            ? "正在处理…"
            : report || "最近刷新 " + date(overview.refreshed_at)}
          {"　·　"}生成快照会用当前累计画像覆盖所选学期的记录。
        </p>
      </section>
      <section>
        <Heading icon={ClipboardCheck}>待审核标签申请</Heading>
        <Table
          columns={{
            full_name: "申请人",
            tag_name: "标签",
            claimed_score: "自评",
            evidence_desc: "申报依据",
            action: "操作",
          }}
          rows={audits
            .filter((a) => a.audit_status === "PENDING")
            .map((a) => ({
              ...a,
              action: (
                <button
                  className="btn"
                  onClick={() => review({ ...a, audit_status: "APPROVED" })}
                >
                  审批
                </button>
              ),
            }))}
        />
      </section>
      <ProfileBenchmark />
      <div className="graphs">
        <section>
          <Heading icon={SlidersHorizontal}>推荐权重</Heading>
          <Tabs style="subtabs" options={targets} value={kind} onChange={set} />
          {config && (
            <Weights key={config.config_id} config={config} reload={reload} />
          )}
        </section>
        <section>
          <Heading icon={ChartColumn}>推荐转化效果</Heading>
          <Chart option={chart} />
          <Table
            rows={perf.map((p) => ({
              ...p,
              kind: targets[p.target_type],
              ctr: p.ctr_pct == null ? "—" : p.ctr_pct + "%",
              rate: (p.apply_rate_pct ?? 0) + "%",
            }))}
            columns={{
              kind: "方向",
              avg_total_score: "平均分",
              impression_cnt: "曝光",
              click_cnt: "点击",
              ctr: "点击率",
              rate: "投递率",
            }}
          />
        </section>
      </div>
      <section>
        <Heading icon={ScrollText}>画像访问审计日志</Heading>
        <Table
          columns={{
            access_log_id: "编号",
            viewer_name: "访问导师",
            full_name: "学生",
            effective_visibility: "生效权限",
            access_purpose: "用途",
            time: "访问时间",
          }}
          rows={logs.map((l) => ({
            ...l,
            effective_visibility: visibility(l.effective_visibility),
            time: date(l.accessed_at),
          }))}
        />
      </section>
      {audit && (
        <Modal
          title={"标签审批 · " + audit.full_name}
          close={() => review(undefined)}
        >
          <p className="note">
            {audit.tag_name}　{audit.evidence_desc}
          </p>
          <p className="muted my-2 break-all">{audit.evidence_url}</p>
          <form
            onSubmit={(e) => {
              e.preventDefault();
              const data = Object.fromEntries(new FormData(e.currentTarget));
              act(async () => {
                await api("admin/audits/" + audit.audit_id + "/review", data);
                review(undefined);
                reload();
                notify("审批完成，请刷新宽表以更新综合画像");
              });
            }}
          >
            <label>
              审核结果
              <select
                name="audit_status"
                value={audit.audit_status}
                onChange={(e) =>
                  review({ ...audit, audit_status: e.target.value })
                }
              >
                <option value="APPROVED">通过</option>
                <option value="REJECTED">驳回</option>
              </select>
            </label>
            <label>
              核定分数
              <input
                type="number"
                name="approved_score"
                disabled={audit.audit_status === "REJECTED"}
                min="0"
                max="100"
                step=".01"
                required
                defaultValue={audit.claimed_score}
              />
            </label>
            <label>
              评语
              <textarea name="review_comment" rows={3} />
            </label>
            <button className="primary">确认审批</button>
          </form>
        </Modal>
      )}
    </div>
  );
}
