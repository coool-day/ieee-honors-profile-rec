import { useEffect, useState, memo } from "react";
import {
  BadgeCheck,
  BookOpen,
  IdCard,
  ChartNoAxesCombined,
  Radar,
  Compass,
  RefreshCw,
  Star,
  Send,
  ThumbsDown,
  ChevronRight,
  Tag,
  LockKeyhole,
  FolderOpen,
  ShieldCheck,
  FlaskConical,
  Trophy,
} from "lucide-react";
import {
  useData,
  PageLink,
  contributions,
  Row,
  api,
  Loading,
  act,
  Chart,
  Tabs,
  Heading,
  Table,
  labels,
  enumName,
  termName,
  levelNames,
  fmt,
  targets,
  notify,
  Modal,
} from "./common";

const Waves = memo(function Waves() {
  return (
    <svg
      className="waves"
      viewBox="0 0 1280 220"
      preserveAspectRatio="none"
      aria-hidden
    >
      <defs>
        <linearGradient id="wave">
          <stop stopColor="#79eaff" stopOpacity="0" />
          <stop offset=".32" stopColor="#83e1ff" />
          <stop offset=".7" stopColor="#61afff" />
          <stop offset="1" stopColor="#a0eeff" />
        </linearGradient>
        <pattern id="dots" width="20" height="20" patternUnits="userSpaceOnUse">
          <circle cx="5" cy="5" r=".9" fill="#a4dfff" opacity=".4" />
        </pattern>
      </defs>
      <rect width="1280" height="220" fill="url(#dots)" />
      {Array.from({ length: 36 }, (_, i) => (
        <path
          key={i}
          d={
            "M 220 " +
            (220 + i * 3) +
            " C 430 " +
            (245 - i * 6) +
            " 515 " +
            (8 + i * 7) +
            " 707 " +
            (155 + i * 2) +
            " S 1070 " +
            (280 - i * 4) +
            " 1310 " +
            (22 + i * 6)
          }
          stroke="url(#wave)"
          strokeWidth=".85"
          fill="none"
          opacity={0.5 - i * 0.009}
        />
      ))}
      <g stroke="#a2dfff" strokeWidth=".8" fill="none" opacity=".48">
        <path d="M403 0 508 64 606 37 660 102 740 0M508 64 478 156 660 102 606 37 630 0M1170 0 1202 89 1280 50M1202 89 1140 162 1280 210" />
      </g>
      {[
        [508, 64],
        [606, 37],
        [660, 102],
        [478, 156],
        [1202, 89],
        [1140, 162],
      ].map(([x, y]) => (
        <g key={x}>
          <circle cx={x} cy={y} r="8" fill="#adf8ff" opacity=".18" />
          <circle cx={x} cy={y} r="3" fill="#a4e9ff" />
        </g>
      ))}
    </svg>
  );
});
function Banner({ w }: { w: Row }) {
  return (
    <section className="hero">
      <Waves />
      <div className="relative min-w-0">
        <div className="flex items-center gap-3">
          <h1>{w.full_name}</h1>
          <span className="glass">
            <BadgeCheck size={15} />
            {w.class_name}
          </span>
        </div>
        <div className="bio">
          <IdCard />
          {w.student_no}
          <i />
          <BookOpen />
          {w.major_track}
        </div>
        <div className="chips">
          {w.top_tags_json.slice(0, 4).map((t) => (
            <span key={t.tag_id}>{t.tag_name}</span>
          ))}
        </div>
      </div>
      <div className="stats">
        {[
          ["综合画像分", fmt(w.composite_profile_score)],
          ["累计 GPA", fmt(w.cumulative_gpa)],
          ["已修学分", Number(w.total_credits).toFixed(1)],
          ["认证标签", w.verified_tag_count],
        ].map(([k, v]) => (
          <div key={k}>
            <strong>{v}</strong>
            <span>{k}</span>
          </div>
        ))}
      </div>
    </section>
  );
}
function Graphs({ p }: { p: Row }) {
  const [mode, set] = useState("dim_score"),
    rank = mode === "grade_rank";
  const scores = Object.keys(labels).map((k) =>
    Number(p.radar[k.toLowerCase()]),
  );
  const names = Object.values(labels);
  const radar = {
    tooltip: {},
    radar: {
      center: ["50%", "51%"],
      radius: "70%",
      splitNumber: 5,
      indicator: names.map((n, i) => ({
        name: n + "  " + fmt(scores[i]),
        max: 100,
      })),
      axisNameGap: 10,
      axisName: { color: "#344565", fontWeight: 600, fontSize: 13 },
      axisLine: { lineStyle: { color: "#d7e2f3" } },
      splitLine: { lineStyle: { color: "#cfdef5" } },
      splitArea: { areaStyle: { color: ["#f6f9ff", "#edf4ff"] } },
    },
    series: [
      {
        type: "radar",
        name: "能力分数",
        data: [{ value: scores, name: "当前画像" }],
        symbolSize: 7,
        lineStyle: { width: 2.5 },
        areaStyle: { color: "#407bff", opacity: 0.33 },
      },
    ],
  };
  const beforeEnrollment = (t: Row) => {
    const [year, season] = t.term_code.split("-");
    return Number(year) - (season === "SPRING" ? 1 : 0) < p.wide.grade_year;
  };
  const line = {
    tooltip: { trigger: "axis", confine: true },
    legend: {
      bottom: 0,
      icon: "circle",
      itemWidth: 9,
      itemGap: 22,
      textStyle: { color: "#526481" },
    },
    grid: { left: 41, right: 40, bottom: 64, top: 23 },
    xAxis: {
      type: "category",
      boundaryGap: false,
      data: p.snapshots.map((t) => termName(t.term_code)),
      axisTick: { show: false },
      axisLabel: { margin: 14, color: "#6b7992", interval: 0, fontSize: 11 },
      axisLine: { lineStyle: { color: "#dce4f2" } },
    },
    yAxis: {
      type: "value",
      inverse: rank,
      min: rank ? 1 : 0,
      max: rank ? ({ max }) => Math.max(2, Math.ceil(max)) : 100,
      minInterval: 1,
      axisLabel: { color: "#75839d" },
      splitLine: { lineStyle: { color: "#e1e8f2", type: "dashed" } },
    },
    series: Object.entries(labels).map(([k, n], i) => ({
      name: n,
      type: "line",
      symbol: ["circle", "rect", "diamond", "triangle"][i],
      symbolSize: 8,
      lineStyle: { width: 2.6, type: i === 1 ? "dashed" : "solid" },
      z: i === 1 ? 6 : 3,
      data: p.snapshots.map((t) =>
        rank && beforeEnrollment(t)
          ? null
          : Number(t.dimensions.find((d) => d.category_code === k)?.[mode]),
      ),
    })),
  };
  return (
    <div className="graphs">
      <section>
        <div className="between">
          <Heading icon={Radar}>四维能力画像</Heading>
          <PageLink page="scoring" className="score-link">
            公开算分规则 →
          </PageLink>
        </div>
        <Chart option={radar} />
      </section>
      <section>
        <div className="between">
          <Heading icon={ChartNoAxesCombined}>学期画像演化</Heading>
          <Tabs
            style="seg"
            value={mode}
            options={{ dim_score: "维度分数", grade_rank: "年级排名" }}
            onChange={set}
          />
        </div>
        {p.snapshots.length ? (
          <>
            <Chart option={line} />
            {p.snapshots.some(beforeEnrollment) && (
              <p className="muted">入学前的快照保留零分，不展示年级排名。</p>
            )}
          </>
        ) : (
          <p className="empty">请先由管理员生成学期快照</p>
        )}
      </section>
    </div>
  );
}
const reason = (text: string) =>
  text.replace(/（([A-Z_]+)）/g, (_, code) => "（" + enumName(code) + "）");
const actions = [
  ["FAVORITE", "收藏", Star],
  ["APPLY", "投递意向", Send],
  ["DISMISS", "不感兴趣", ThumbsDown],
] as const;
function Recommendations({
  base,
  reload,
}: {
  base: string;
  reload: () => void;
}) {
  const [kind, choose] = useState("MENTOR"),
    [v, update] = useState(0),
    [item, open] = useState<Row>(),
    [sent, mark] = useState<Row>({}),
    [busy, setBusy] = useState(false);
  const recs: Row[] = useData(base + "recommendations", v);
  const list = recs?.filter((r) => r.target_type === kind) || [];
  useEffect(() => {
    if (recs)
      act(() =>
        Promise.all(
          list.map((r) =>
            api("recommendations/" + r.rec_id + "/feedback", {
              action_type: "IMPRESSION",
            }),
          ),
        ),
      );
  }, [kind, recs]);
  function feedback(r: Row, action: string) {
    act(async () => {
      await api("recommendations/" + r.rec_id + "/feedback", {
        action_type: action,
      });
      if (action !== "CLICK") {
        mark((old) => ({ ...old, [r.rec_id]: action }));
        notify("反馈已记录，重算推荐后可查看排序变化");
      }
    });
  }
  return (
    <section>
      <div className="between">
        <div className="flex gap-3 flex-wrap">
          <Heading icon={Compass}>个性化科研推荐</Heading>
          <PageLink page="scoring" className="score-link">
            查看验算 →
          </PageLink>
        </div>
        <button
          className="primary"
          disabled={busy}
          onClick={() =>
            act(async () => {
              setBusy(true);
              try {
                await api(base + "recommendations/generate", {});
                update(v + 1);
                reload();
                notify("已根据最新画像与反馈重算推荐");
              } finally {
                setBusy(false);
              }
            })
          }
        >
          <RefreshCw size={15} />
          重算推荐
        </button>
      </div>
      <Tabs options={targets} value={kind} onChange={choose} style="subtabs" />
      {!list.length && <p className="empty">暂无结果，请点击重算推荐</p>}
      {list.map((r) => {
        const { items } = contributions(r);
        return (
          <article key={r.rec_id}>
            <div className="between">
              <button
                className="rec-name"
                onClick={() => {
                  open(r);
                  feedback(r, "CLICK");
                }}
              >
                <b className={"rank r" + r.rec_rank}>
                  {String(r.rec_rank).padStart(2, "0")}
                </b>
                {r.target_name}
                <ChevronRight size={16} />
              </button>
              <strong className="score">
                {fmt(r.total_score)} <small>分</small>
              </strong>
            </div>
            <p className="reason">{reason(r.explain_reason)}</p>
            <div className="recfoot">
              <div className="contrib">
                {items.map(({ name, score: s, weight: w, value: val }) => {
                  const n = name.slice(0, 2);
                  return (
                    <div key={n} title={n + "原始分 " + s + " · 权重 " + w}>
                      <span>
                        {n} <b>{val.toFixed(2)}</b>
                      </span>
                      <div>
                        <i
                          style={{
                            width: Math.min(100, Math.abs(val) * 2) + "%",
                            background: val < 0 ? "#dc5454" : undefined,
                          }}
                        />
                      </div>
                    </div>
                  );
                })}
              </div>
              <div className="actions">
                {actions.map(([code, txt, I]) => (
                  <button
                    className={sent[r.rec_id] === code ? "chosen" : ""}
                    key={code}
                    onClick={() => feedback(r, code)}
                    disabled={sent[r.rec_id] === code}
                  >
                    <I size={15} />
                    {sent[r.rec_id] === code ? "已记录" : txt}
                  </button>
                ))}
              </div>
            </div>
          </article>
        );
      })}
      {item && (
        <Modal title={item.target_name} close={() => open(undefined)}>
          <p>{item.summary}</p>
          <p className="note mt-4">{reason(item.explain_reason)}</p>
          {item.score_breakdown.meets_gpa_req !== undefined && (
            <p className="mt-3">
              {item.score_breakdown.meets_gpa_req
                ? "符合 GPA 要求"
                : "未达到 GPA 要求，学业项按 75% 计入"}
            </p>
          )}
        </Modal>
      )}
    </section>
  );
}
function Tags({ p, base, reload }) {
  const groups = Object.entries(labels).map(([code, name]) => ({
    code,
    name,
    tags: p.tag_tree.filter((t) => t.category_code === code && t.is_active),
  }));
  const [tag, set] = useState(
    () => groups.find((g) => g.tags.length)?.tags[0].tag_id,
  );
  const group = groups.find((g) => g.tags.some((t) => t.tag_id === tag));
  return (
    <div className="graphs">
      <section>
        <Heading icon={Tag}>能力标签树</Heading>
        <div className="seg mt-4">
          {groups.map(({ code, name, tags }) => (
            <button
              key={code}
              disabled={!tags.length}
              aria-pressed={group?.code === code}
              className={group?.code === code ? "active" : ""}
              onClick={() => set(tags[0].tag_id)}
            >
              {name} · {tags.length}
            </button>
          ))}
        </div>
        <div className="tree">
          {group?.tags.map((t) => (
            <button
              key={t.tag_id}
              className={tag === t.tag_id ? "active" : ""}
              style={{ marginLeft: (t.depth - 1) * 18 }}
              onClick={() => set(t.tag_id)}
            >
              {t.depth > 1 ? "└ " : ""}
              {t.tag_name}
              {p.tags.some((s) => s.tag_id === t.tag_id && s.is_verified) && (
                <BadgeCheck size={16} color="#009e80" />
              )}
            </button>
          ))}
        </div>
      </section>
      <div className="stack">
        <section>
          <Heading icon={BadgeCheck}>申报标签认证</Heading>
          <form
            onSubmit={(e) => {
              e.preventDefault();
              const form = e.currentTarget;
              act(async () => {
                await api(base + "tag-audit", {
                  ...Object.fromEntries(new FormData(form)),
                  tag_id: tag,
                });
                form.reset();
                reload();
                notify("申报成功，等待学业中心审核");
              });
            }}
          >
            <p className="note my-4">
              {p.tag_tree.find((t) => t.tag_id === tag)?.full_path}
            </p>
            <label>
              自评分数
              <input
                type="number"
                name="claimed_score"
                min="0"
                max="100"
                step=".01"
                required
                defaultValue="90"
              />
            </label>
            <label>
              申报依据
              <textarea name="evidence_desc" required rows={3} />
            </label>
            <label>
              证明链接（可选）
              <input name="evidence_url" type="url" maxLength={255} />
            </label>
            <button className="primary">提交申报</button>
          </form>
        </section>
        <section>
          <h2>我的申报</h2>
          <Table
            columns={{
              tag_name: "标签",
              claimed_score: "申报",
              state: "状态",
              approved_score: "核定",
              review_comment: "评语",
            }}
            rows={p.audits.map((a) => ({
              ...a,
              state: enumName(a.audit_status),
            }))}
          />
        </section>
      </div>
    </div>
  );
}
function Privacy({ base, mentors }) {
  const [v, update] = useState(0),
    [target, set] = useState("ALL_MENTORS");
  const privacy = useData(base + "privacy", v);
  if (!privacy) return <Loading />;
  const id = Number(target) || null;
  const type = id ? "SPECIFIC_MENTOR" : target;
  return (
    <section>
      <div className="between">
        <Heading icon={LockKeyhole}>隐私授权控制台</Heading>
        <select
          aria-label="授权对象"
          value={target}
          onChange={(e) => set(e.target.value)}
        >
          <option value="ALL_MENTORS">全体导师</option>
          <option value="ADMIN_ONLY">仅管理员</option>
          {mentors.map((m) => (
            <option key={m.mentor_id} value={m.mentor_id}>
              指定导师 · {m.full_name}
            </option>
          ))}
        </select>
      </div>
      <p className="note my-5">
        优先顺序为指定导师、仅管理员、全体导师、系统默认。选择“仅管理员”并启用后，对未单独授权的导师始终隐藏。
      </p>
      {privacy.scopes.map((s) => {
        const g = privacy.grants.find(
          (g) =>
            g.scope_code === s.scope_code &&
            g.grantee_type === type &&
            g.grantee_mentor_id === id &&
            g.is_active,
        );
        return (
          <div key={s.scope_id} className="between policy">
            <div>
              <h3>{s.scope_name}</h3>
              <p className="muted">
                {s.description} · 默认{enumName(s.default_level)}
              </p>
            </div>
            <Tabs
              style="seg"
              value={g?.visibility_level || "none"}
              options={{ none: "未启用", ...levelNames }}
              onChange={(val) =>
                act(async () => {
                  await api(
                    base + "privacy",
                    {
                      scope_code: s.scope_code,
                      grantee_type: type,
                      grantee_mentor_id: id,
                      visibility_level: val === "none" ? "HIDDEN" : val,
                      is_active: val !== "none",
                    },
                    "PUT",
                  );
                  update(v + 1);
                  notify("授权已更新");
                })
              }
            />
          </div>
        );
      })}
    </section>
  );
}
export default function Student({ sid, mentors }) {
  const [view, set] = useState("home"),
    [v, update] = useState(0);
  const base = "student/" + sid + "/",
    p = useData(base + "profile", v);
  const reload = () => update((n) => n + 1);
  if (!p) return <Loading />;
  return (
    <>
      <Banner w={p.wide} />
      <Tabs
        value={view}
        onChange={set}
        options={{
          home: (
            <>
              <Radar />
              画像总览
            </>
          ),
          records: (
            <>
              <FolderOpen />
              学业档案
            </>
          ),
          tags: (
            <>
              <Tag />
              标签申报
            </>
          ),
          privacy: (
            <>
              <ShieldCheck />
              隐私授权
            </>
          ),
        }}
      />
      {view === "home" ? (
        <div className="stack">
          <Graphs p={p} />
          <Recommendations base={base} reload={reload} />
        </div>
      ) : view === "records" ? (
        <div className="stack">
          <section>
            <Heading icon={BookOpen}>课程成绩</Heading>
            <Table
              rows={p.courses.map((c) => ({
                ...c,
                term_code: termName(c.term_code),
              }))}
              columns={{
                term_code: "学期",
                course_name: "课程",
                credits: "学分",
                numeric_score: "成绩",
                grade_point: "绩点",
              }}
            />
          </section>
          <section>
            <Heading icon={Trophy}>竞赛获奖</Heading>
            <Table
              rows={p.awards.map((a) => ({
                ...a,
                comp_tier: enumName(a.comp_tier),
                award_tier: enumName(a.award_tier),
                team_role: enumName(a.team_role),
              }))}
              columns={{
                comp_name: "竞赛",
                comp_tier: "级别",
                award_tier: "奖项",
                team_role: "团队角色",
                award_score: "分数",
              }}
            />
          </section>
          <section>
            <Heading icon={FlaskConical}>科研成果</Heading>
            <Table
              rows={p.research.map((a) => ({
                ...a,
                output_type: enumName(a.output_type),
              }))}
              columns={{
                output_title: "成果",
                output_type: "类型",
                venue_or_pub: "发布渠道",
                author_order: "署名",
                quality_score: "质量分",
              }}
            />
          </section>
        </div>
      ) : view === "tags" ? (
        <Tags {...{ p, base, reload }} />
      ) : (
        <Privacy {...{ base, mentors }} />
      )}
    </>
  );
}
