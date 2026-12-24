import { useState } from "react";
import {
  BookOpen,
  CodeXml,
  Trophy,
  FlaskConical,
  Calculator,
  CircleCheck,
  CircleAlert,
  Network,
  ChartBar,
  Workflow,
  SlidersHorizontal,
  MessagesSquare,
  Database,
  ArrowUpRight,
  Layers3,
} from "lucide-react";
import {
  Chart,
  colors,
  contributions,
  enumName,
  fmt,
  Heading,
  labels,
  Loading,
  PageLink,
  Row,
  Tabs,
  targets,
  useData,
} from "./common";

const tiers = {
  INTERNATIONAL: 1,
  NATIONAL: 0.85,
  PROVINCIAL: 0.65,
  SCHOOL: 0.45,
};
const authors = [1, 0.75, 0.5];
const weights = [0.3, 0.25, 0.2, 0.25];
const sum = (values: number[]) => values.reduce((a, b) => a + b, 0);
// NUMERIC rounds a positive half-cent up. Strip binary noise before rounding.
const round = (n: number) =>
  (Math.sign(n) * Math.round(Number((Math.abs(n) * 100).toPrecision(14)))) /
  100;
const clamp = (n: number) => round(Math.max(0, Math.min(100, n)));
type Entry = { name: string; score: number; factor?: number };

function dimensions(p: Row) {
  const category = new Map(
    p.tag_tree.map((t: Row) => [t.tag_id, t.category_code]),
  );
  const verified = p.tags.filter((t: Row) => t.is_verified);
  const skills = verified.filter(
    (t: Row) => category.get(t.tag_id) === "SKILL",
  );
  const pool = skills.length
    ? skills
    : verified.filter((t: Row) => category.get(t.tag_id) !== "COURSE");
  const courses = [...p.courses].sort((a, b) =>
    a.start_date.localeCompare(b.start_date),
  );
  const cards = [
    {
      icon: BookOpen,
      formula: "Σ(成绩 × 学分) ÷ Σ学分",
      chips: ["学分加权", "上限 100"],
      rows: courses.map((c) => ({
        name: c.course_name,
        score: +c.numeric_score,
        factor: +c.credits,
      })),
      divisor: sum(courses.map((c) => +c.credits)),
      source: "student_course_record ⋈ course",
      trigger: "trg_course_record_sync_gpa",
    },
    {
      icon: CodeXml,
      formula: "Σ已认证技能熟练度 ÷ 标签数",
      chips: [
        skills.length ? "已认证 SKILL" : "回退至非课程认证标签",
        "排除 COURSE",
      ],
      rows: pool.map((t: Row) => ({
        name: t.tag_name,
        score: +t.proficiency_score,
      })),
      divisor: pool.length,
      help: "没有已认证的 SKILL 标签时，取其他已认证标签的均值，排除 COURSE。仍无记录时计 0 分。",
      source: "student_tag ⋈ tag_definition ⋈ tag_category",
      trigger: "trg_tag_audit_after_update",
    },
    {
      icon: Trophy,
      formula: "min(100, Σ(获奖分 × 级别系数))",
      chips: Object.entries(tiers).map(
        ([key, value]) => enumName(key) + " " + fmt(value),
      ),
      rows: p.awards.map((a: Row) => ({
        name: a.comp_name,
        score: +a.award_score,
        factor: tiers[a.comp_tier],
      })),
      source: "student_competition_award ⋈ competition",
    },
    {
      icon: FlaskConical,
      formula: "min(100, Σ(质量分 × 署名系数))",
      chips: ["一作", "二作", "三作及以后"].map(
        (role, i) => role + " " + fmt(authors[i]),
      ),
      rows: p.research.map((r: Row) => ({
        name: r.output_title,
        score: +r.quality_score,
        factor: authors[Math.min(3, r.author_order) - 1],
      })),
      source: "student_research_output",
    },
  ];
  return Object.entries(labels).map(([key, name], i) => {
    const card = cards[i];
    const rows: Entry[] = card.rows;
    const products = rows.map((r) => r.score * (r.factor ?? 1));
    const total = sum(products);
    const value = clamp(total / (card.divisor || 1));
    return {
      ...card,
      rows,
      name,
      value,
      calculation: card.divisor
        ? Number(total.toFixed(4)) + " ÷ " + card.divisor
        : products.map((n) => Number(n.toFixed(4))).join(" + "),
      capped: !card.divisor && total > 100,
      weight: weights[i],
      color: colors[i],
      measured: Number(p.wide[key.toLowerCase() + "_dim_score"]),
    };
  });
}

function Comparison({
  value,
  measured,
  recommendation = false,
}: {
  value: number;
  measured: number;
  recommendation?: boolean;
}) {
  const ok =
    Math.abs(Math.round(value * 100) - Math.round(measured * 100)) <= 1;
  const Icon = ok ? CircleCheck : CircleAlert;
  return (
    <div className="math-check" data-match={ok}>
      <span>
        {recommendation ? "验算总分" : "前端验算值"} <b>{fmt(value)}</b>
      </span>
      <span>
        {recommendation ? "rec_result.total_score" : "物化视图实测值"}{" "}
        <b>{fmt(measured)}</b>
      </span>
      <strong>
        <Icon size={15} />
        {ok ? "一致" : "有差异"}
      </strong>
    </div>
  );
}

function ProfileMath({ profile }: { profile: Row }) {
  const cards = dimensions(profile);
  const total = round(sum(cards.map((c) => c.weight * c.value)));
  const bar = {
    animation: false,
    tooltip: {
      trigger: "item",
      confine: true,
      valueFormatter: (n: number) => fmt(round(n)),
    },
    grid: { top: 2, bottom: 2, left: 0, right: 0 },
    xAxis: { type: "value", show: false, max: 100 },
    yAxis: { type: "category", data: ["综合画像分"], show: false },
    series: cards.map((c) => ({
      name: c.name,
      type: "bar",
      stack: "profile",
      barWidth: 30,
      itemStyle: { color: c.color },
      data: [Number((c.weight * c.value).toFixed(4))],
      label: {
        show: true,
        position: "inside",
        color: "#fff",
        fontWeight: 600,
        formatter:
          c.weight * c.value >= 15 ? fmt(round(c.weight * c.value)) : "",
      },
    })),
  };
  return (
    <>
      <div className="between">
        <Heading icon={Calculator}>四维画像算分</Heading>
        <span className="muted">
          与 mv_student_profile_wide 对照 · 误差 ≤ 0.01 计为一致
        </span>
      </div>
      <div className="formula-grid">
        {cards.map(({ icon: Icon, ...card }) => (
          <section key={card.name} className="formula-card">
            <div className="between">
              <h3>
                <Icon size={19} color={card.color} />
                {card.name}
              </h3>
              <b className="equation">{card.formula}</b>
            </div>
            <div className="coefficients">
              {card.chips.map((c) => (
                <span key={c}>{c}</span>
              ))}
            </div>
            {card.help && <p className="muted">{card.help}</p>}
            <div className="ledger">
              {card.rows.map(({ name, score, factor }, i) => (
                <div key={i}>
                  <span>{name}</span>
                  <b>
                    {fmt(score)}
                    {factor !== undefined && " × " + fmt(factor)}
                  </b>
                </div>
              ))}
              {!card.rows.length ? (
                <p className="muted">暂无计分记录，按 0 分计算</p>
              ) : (
                <div>
                  <span>
                    {card.divisor
                      ? card.name === "技能"
                        ? "均值"
                        : "加权均值"
                      : "累计贡献"}
                  </span>
                  <b>
                    {card.calculation}
                    {card.capped ? " → 封顶 " : " = "}
                    {fmt(card.value)}
                  </b>
                </div>
              )}
            </div>
            <Comparison value={card.value} measured={card.measured} />
            <div className="sources">
              <Database size={13} />
              <code>{card.source}</code>
              {card.trigger && <code>{card.trigger}</code>}
            </div>
          </section>
        ))}
      </div>
      <section className="math-split composite">
        <div>
          <Heading icon={Layers3}>综合画像分构成</Heading>
          <div className="weight-key">
            {cards.map((c) => (
              <span key={c.name}>
                <i style={{ background: c.color }} />
                {c.name} {c.weight * 100}%
              </span>
            ))}
          </div>
          <Chart option={bar} />
          <p className="equation">
            {cards.map((c) => fmt(c.weight) + " × " + fmt(c.value)).join(" + ")}{" "}
            = {fmt(total)}
          </p>
          <Comparison
            value={total}
            measured={Number(profile.wide.composite_profile_score)}
          />
        </div>
        <div className="snapshot-note">
          <h3>从综合分到学期排名</h3>
          <p>
            物化视图 mv_student_profile_wide
            保存四组事实的汇总结果。sp_create_term_snapshots
            先刷新画像，再写入学期快照。各维度先保留两位小数，综合分
            composite_profile_score 按加权和四舍五入。
          </p>
          <code>
            DENSE_RANK() OVER (PARTITION BY grade_year, category_code ORDER BY
            dim_score DESC, student_id ASC)
          </code>
          <p>同年级按维度分别排名。同分时，学生 ID 较小者排在前面。</p>
        </div>
      </section>
    </>
  );
}

function RecommendationMath({ rows }: { rows: Row[] }) {
  const [kind, setKind] = useState("MENTOR");
  const [id, select] = useState<number>();
  const list = rows.filter((r) => r.target_type === kind);
  const r = list.find((row) => row.rec_id === id) ?? list[0];
  return (
    <section className="rec-math">
      <div className="between">
        <Heading icon={ChartBar}>科研推荐与反馈重排</Heading>
        <Tabs
          style="seg"
          options={targets}
          value={kind}
          onChange={(k) => {
            setKind(k);
            select(undefined);
          }}
        />
      </div>
      {r ? (
        <Breakdown row={r} list={list} select={select} />
      ) : (
        <p className="empty">该类别暂无推荐，请在学生端重算推荐。</p>
      )}
    </section>
  );
}

function Breakdown({
  row: r,
  list,
  select,
}: {
  row: Row;
  list: Row[];
  select: (id: number) => void;
}) {
  const { sum: denominator, items } = contributions(r);
  const base = items.slice(0, 4);
  const feedback = items[4];
  const total = clamp(sum(items.map((i) => i.value)));
  const chart = {
    animation: false,
    tooltip: {
      trigger: "axis",
      confine: true,
      valueFormatter: (n: number) => fmt(round(n)),
    },
    grid: { left: 66, right: 50, top: 6, bottom: 12 },
    xAxis: { type: "value", show: false },
    yAxis: {
      type: "category",
      inverse: true,
      data: items.map((i) => i.name),
      axisLine: { show: false },
      axisTick: { show: false },
      axisLabel: { color: "#415477" },
    },
    series: [
      {
        type: "bar",
        barWidth: 16,
        showBackground: true,
        backgroundStyle: { color: "#f3f6fb", borderRadius: 4 },
        data: items.map((item, i) => ({
          value: item.value,
          itemStyle: {
            borderRadius: 4,
            color: item.value < 0 ? "#d94c56" : (colors[i] ?? "#537396"),
          },
          label: {
            show: true,
            position: "right",
            formatter: fmt(round(item.value)),
            color: "#243855",
            fontWeight: 600,
          },
        })),
      },
    ],
  };
  return (
    <>
      <div className="rule-grid">
        <div>
          <h3>
            <Workflow />
            层级标签匹配
          </h3>
          <p>
            熟练度按已认证 × 1.0、未认证 × 0.7 折算。优先精确命中
            100%，否则取直接子标签最高有效分的 60%，未命中计 0。
          </p>
          <p>
            按目标 tag_weight 加权平均，得到 tag_match_score。父级由
            tag_definition.parent_tag_id 指定。
          </p>
        </div>
        <div>
          <h3>
            <SlidersHorizontal />
            多维加权与门槛
          </h3>
          <p>
            基础分 = Σ(分项得分 × 权重) ÷ Σ权重。学业项取课程分。课题要求 GPA
            高于学生累计 GPA 时，学业项 × 0.75。
          </p>
          <p className="equation">
            {base
              .map((i) => i.name.slice(0, 2) + " " + fmt(i.weight))
              .join(" + ")}{" "}
            = {fmt(denominator)}
          </p>
        </div>
        <div>
          <h3>
            <MessagesSquare />
            反馈闭环重排
          </h3>
          <p>
            投递 +12、收藏 +8、点击 +2、忽略 −15、曝光 0。rec_feedback_log
            按学生与目标跨学期累加，截断至 [−20, +20]。
          </p>
          <p>
            重算时乘以 w_feedback_adj = {fmt(feedback.weight)}
            ，加到基础分上，再限制在 0 至 100 分。
          </p>
        </div>
      </div>
      <div className="between">
        <h3>实时推荐验算器</h3>
        <select
          aria-label="验算推荐对象"
          value={r.rec_id}
          onChange={(e) => select(+e.target.value)}
        >
          {list.map((row) => (
            <option key={row.rec_id} value={row.rec_id}>
              #{row.rec_rank}　{row.target_name}
            </option>
          ))}
        </select>
      </div>
      <div className="math-split">
        <Chart option={chart} />
        <div className="rec-arithmetic">
          <p className="muted">
            rec_weight_config · 当前权重 × 推荐分项
            {r.score_breakdown.meets_gpa_req === false
              ? " · 学业分已按 75% 计入"
              : ""}
          </p>
          <p className="equation">
            ({base.map((i) => fmt(i.weight) + " × " + fmt(i.score)).join(" + ")}
            ) ÷ {fmt(denominator)} + {fmt(feedback.weight)} × (
            {fmt(feedback.score)})
          </p>
          <Comparison
            recommendation
            value={total}
            measured={Number(r.total_score)}
          />
          <p>{r.explain_reason}</p>
          {Math.abs(total - Number(r.total_score)) > 0.010001 && (
            <p className="muted">
              当前权重与上次计算结果存在差异，请在学生端重算推荐。
            </p>
          )}
        </div>
      </div>
    </>
  );
}

const lineage = [
  [
    "3NF 四组事实关联表",
    "student_course_record / student_tag / student_competition_award / student_research_output → mv_student_profile_wide",
    "先独立聚合再按学生连接，避免多张明细表相乘导致重复计分。",
  ],
  [
    "独立时间维度与学期快照",
    "academic_term → profile_snapshot / profile_snapshot_dim · sp_create_term_snapshots · DENSE_RANK()",
    "日常刷新不改变历史分数与名次。显式重跑同一学期会覆盖该期快照。",
  ],
  [
    "标签自引用与递归联系",
    "tag_definition.parent_tag_id → v_tag_hierarchy",
    "递归视图展开层级，推荐允许直接子标签按 60% 向父级匹配。",
  ],
  [
    "四路 M:N 带权标签桥接",
    "student_tag ↔ mentor_tag / project_tag / competition_tag",
    "学生侧记录熟练度和认证状态，三个目标侧分别设置标签权重。",
  ],
  [
    "推荐结果互斥弧 (Exclusive Arc)",
    "rec_result · CHECK → rec_feedback_log → v_rec_performance_summary",
    "三个目标外键必须且只能选一个，三类推荐共用反馈日志与转化统计。",
  ],
];

export default function Scoring({ sid }: { sid: number }) {
  const base = "student/" + sid + "/";
  const profile = useData(base + "profile");
  const rows = useData(base + "recommendations");
  if (!profile || !rows) return <Loading />;
  const w = profile.wide;
  return (
    <div className="stack scoring">
      <section className="between score-banner">
        <div>
          <h1>评分透明</h1>
          <p>
            {w.full_name}　{w.student_no}　{w.class_name}
          </p>
        </div>
        <span className="glass">
          <Database size={15} />
          公式来源：02_objects_pgsql.sql
        </span>
      </section>
      <ProfileMath profile={profile} />
      <RecommendationMath rows={rows} />
      <section className="lineage">
        <div className="between">
          <Heading icon={Network}>E-R 建模与数据库对象血缘</Heading>
          <div className="actions">
            {[
              ["modeling", "建模工作台"],
              ["admin", "管理端"],
            ].map(([page, title]) => (
              <PageLink key={page} page={page} className="btn">
                {title}
                <ArrowUpRight size={14} />
              </PageLink>
            ))}
          </div>
        </div>
        <table>
          <thead>
            <tr>
              <th>设计决策</th>
              <th>数据库对象</th>
              <th>作用</th>
            </tr>
          </thead>
          <tbody>
            {lineage.map(([design, objects, why]) => (
              <tr key={design}>
                <td>
                  <b>{design}</b>
                </td>
                <td>
                  <code>{objects}</code>
                </td>
                <td>{why}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </section>
    </div>
  );
}
