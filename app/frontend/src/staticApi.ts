import type { Row } from "./common";

type Seed = {
  schema: Row;
  tables: Record<string, Row[]>;
  v_tag_hierarchy: Row[];
  mv_student_profile_wide: Row[];
};

let initial: Promise<Seed> | undefined;
let state: Seed;
function seed(): Promise<Seed> {
  return (initial ??= fetch(`${import.meta.env.BASE_URL}static-seed.json`).then(
    async (response) => {
      if (!response.ok) throw Error("在线演示数据加载失败，请刷新重试");
      return response.json();
    },
  ));
}
export async function resetStaticState() {
  state = structuredClone(await seed());
}

const now = () => new Date().toISOString().slice(0, 19).replace("T", " ");
const pick = (r: Row, fields: string) =>
  Object.fromEntries(fields.split(" ").map((k) => [k, r[k]]));
const by = (k: string) => (a: Row, b: Row) => a[k] - b[k];
const sum = (rows: Row[], value: (r: Row) => number) =>
  rows.reduce((n, r) => n + value(r), 0);
// Like demo.numeric_round, remove floating-point noise before half-up rounding.
// All scores, elapsed times and percentages passed here are non-negative.
const round = (n: number) =>
  Math.round(Number((n * 100).toPrecision(14))) / 100;
const score = (n: number) => round(Math.max(0, Math.min(n, 100)));
const mean = (rows: Row[]) =>
  rows.length ? round(sum(rows, (r) => r.total_score) / rows.length) : null;
function one(rows: Row[], key: string, id: number | string): Row {
  const row = rows.find((r) => r[key] === id);
  if (!row) throw Error("未找到记录，请核对编号或先刷新画像宽表");
  return row;
}
function upsert(rows: Row[], id: string, keys: Row, values: Row) {
  let row = rows.find((r) => Object.keys(keys).every((k) => r[k] === keys[k]));
  if (!row) {
    row = { [id]: 1 + rows.reduce((n, r) => Math.max(n, r[id]), 0), ...keys };
    rows.push(row);
  }
  return Object.assign(row, values);
}
const owned = (rows: Row[], sid: number) =>
  rows.filter((r) => r.student_id === sid);
function join(rows: Row[], right: Row[], key: string) {
  return rows.map((r): Row => ({ ...one(right, key, r[key]), ...r }));
}
function facts(sid: number) {
  const t = state.tables;
  return {
    courses: join(
      join(owned(t.student_course_record, sid), t.course, "course_id"),
      t.academic_term,
      "term_id",
    ).sort(by("course_id")),
    awards: join(
      owned(t.student_competition_award, sid),
      t.competition,
      "competition_id",
    ).sort(by("competition_id")),
    research: owned(t.student_research_output, sid).map((r): Row => ({
      ...Object.fromEntries(
        Object.keys(t.research_project[0]).map((k) => [k, null]),
      ),
      ...t.research_project.find((p) => p.project_id === r.project_id),
      ...r,
    })),
    tags: join(owned(t.student_tag, sid), t.tag_definition, "tag_id").sort(
      by("tag_id"),
    ),
  };
}
const dimensions = ["course", "skill", "competition", "research"];
function profile(sid: number) {
  const t = state.tables;
  const w = one(state.mv_student_profile_wide, "student_id", sid);
  const snapshots = join(
    owned(t.profile_snapshot, sid),
    t.academic_term,
    "term_id",
  )
    .sort((a, b) => a.start_date.localeCompare(b.start_date))
    .map(({ term_name, start_date, end_date, is_current, ...s }) => ({
      ...s,
      dimensions: join(
        t.profile_snapshot_dim.filter((d) => d.snapshot_id === s.snapshot_id),
        t.tag_category,
        "category_id",
      )
        .sort(by("category_id"))
        .map((d) => pick(d, "category_code dim_score grade_rank")),
    }));
  return {
    wide: { ...w, bio: one(t.student, "student_id", sid).bio },
    radar: Object.fromEntries(dimensions.map((d) => [d, w[d + "_dim_score"]])),
    ...facts(sid),
    audits: join(owned(t.tag_audit_request, sid), t.tag_definition, "tag_id"),
    tag_tree: state.v_tag_hierarchy,
    snapshots,
  };
}

const cardFields =
  "student_id student_no full_name major_track grade_year class_name";
function refresh() {
  const t = state.tables,
    refreshed_at = now();
  const tiers: Row = { INTERNATIONAL: 1, NATIONAL: 0.85, PROVINCIAL: 0.65 };
  state.mv_student_profile_wide = t.student
    .filter(
      (s) => one(t.sys_user, "user_id", s.user_id).account_status === "ACTIVE",
    )
    .map((s) => {
      const { courses, awards, research, tags } = facts(s.student_id);
      const all = tags.map(
        (r) =>
          ({
            ...r,
            category_code: one(t.tag_category, "category_id", r.category_id)
              .category_code,
          }) as Row,
      );
      const verified = all.filter((r) => r.is_verified);
      const skills = verified.filter((r) => r.category_code === "SKILL");
      const pool = skills.length
        ? skills
        : verified.filter((r) => r.category_code !== "COURSE");
      const course = score(
        sum(courses, (r) => r.numeric_score * r.credits) /
          (sum(courses, (r) => r.credits) || 1),
      );
      const skill = round(
        sum(pool, (r) => r.proficiency_score) / (pool.length || 1),
      );
      const competition = score(
        sum(awards, (r) => r.award_score * (tiers[r.comp_tier] ?? 0.45)),
      );
      const output = score(
        sum(
          research,
          (r) =>
            r.quality_score *
            (r.author_order === 1 ? 1 : r.author_order === 2 ? 0.75 : 0.5),
        ),
      );
      return {
        ...pick(s, cardFields + " cumulative_gpa total_credits"),
        course_count: courses.length,
        passed_course_count: courses.filter((r) => r.is_passed).length,
        verified_tag_count: verified.length,
        award_count: awards.length,
        research_output_count: research.length,
        course_dim_score: course,
        skill_dim_score: skill,
        competition_dim_score: competition,
        research_dim_score: output,
        composite_profile_score: round(
          0.3 * course + 0.25 * skill + 0.2 * competition + 0.25 * output,
        ),
        top_tags_json: all
          .filter((r) => r.is_active)
          .sort(
            (a, b) =>
              b.is_verified - a.is_verified ||
              b.proficiency_score - a.proficiency_score ||
              a.tag_id - b.tag_id,
          )
          .slice(0, 6)
          .map((r) =>
            pick(
              r,
              "tag_id tag_code tag_name category_code proficiency_score is_verified",
            ),
          ),
        refreshed_at,
      };
    });
}
function capture(term_id: number) {
  const t = state.tables;
  one(t.academic_term, "term_id", term_id);
  refresh();
  const wide = state.mv_student_profile_wide;
  for (const s of wide) {
    const { snapshot_id } = upsert(
      t.profile_snapshot,
      "snapshot_id",
      { student_id: s.student_id, term_id },
      {
        gpa_at_snapshot: s.cumulative_gpa,
        total_credits_at_snapshot: s.total_credits,
        composite_score: s.composite_profile_score,
        top_tags_json: s.top_tags_json,
        created_at: s.refreshed_at,
      },
    );
    for (const d of dimensions) {
      const { category_id } = one(
        t.tag_category,
        "category_code",
        d.toUpperCase(),
      );
      const key = d + "_dim_score";
      // The student_id tie-breaker makes each DENSE_RANK tuple unique.
      const peers = wide.filter((p) => p.grade_year === s.grade_year);
      const grade_rank =
        1 +
        peers.filter(
          (p) =>
            p[key] > s[key] ||
            (p[key] === s[key] && p.student_id < s.student_id),
        ).length;
      upsert(
        t.profile_snapshot_dim,
        "snapshot_dim_id",
        { snapshot_id, category_id },
        { dim_score: s[key], grade_rank },
      );
    }
  }
}

const core = ["w_tag_match", "w_academic_gpa", "w_competition", "w_research"];
const weights = [...core, "w_feedback_adj"];
const actions: Row = {
  APPLY: 12,
  FAVORITE: 8,
  CLICK: 2,
  DISMISS: -15,
  IMPRESSION: 0,
};
const coreSum = (c: Row) => core.reduce((n, k) => n + c[k], 0);
const targetKinds = [
  {
    kind: "MENTOR",
    table: "mentor",
    name: "full_name",
    summary: "research_summary",
    eligible: (r: Row) =>
      r.is_accepting && r.current_mentee_count < r.max_mentee_quota,
  },
  {
    kind: "PROJECT",
    table: "research_project",
    name: "project_title",
    summary: "summary",
    eligible: (r: Row) =>
      r.project_status === "RECRUITING" && r.recruit_quota > 0,
  },
  {
    kind: "COMPETITION",
    table: "competition",
    name: "comp_name",
    summary: "description",
    eligible: (r: Row, s: Row) =>
      r.comp_status === "OPEN" &&
      (r.min_grade_year == null || s.grade_year <= r.min_grade_year),
  },
];

function recommendations(sid: number, term: number) {
  const t = state.tables;
  return owned(t.rec_result, sid)
    .filter((r) => r.term_id === term)
    .sort(
      (a, b) =>
        a.target_type.localeCompare(b.target_type) || a.rec_rank - b.rec_rank,
    )
    .map((r) => {
      const target = targetKinds.find((x) => x.kind === r.target_type)!;
      const key = target.kind.toLowerCase() + "_id";
      const row = one(t[target.table], key, r["target_" + key]);
      return {
        ...r,
        target_name: row[target.name],
        summary: row[target.summary],
        ...pick(
          one(t.rec_weight_config, "config_id", r.config_id),
          weights.join(" "),
        ),
      };
    });
}

// Python's SQLite FORMAT adapter retains ".0" on whole REAL values.
const real = (n: number) => (Number.isInteger(n) ? n.toFixed(1) : String(n));
function explain(kind: string, r: Row, s: Row, b: Row, names: string[]) {
  const tag = real(b.tag_match_score),
    match = names.join("、") || "暂无直接重合标签";
  if (kind === "MENTOR")
    return `导师【${r.full_name}（${r.lab_name ?? "荣誉班导师组"}）】标签匹配度 ${tag} 分；命中方向：[${names.length ? match : match + "，综合学业匹配"}]；学业基础 ${real(b.academic_score)} 分、科研素养 ${real(b.research_score)} 分。`;
  if (kind === "PROJECT")
    return `课题《${r.project_title}》技能匹配 ${tag} 分；命中标签：[${match}]；GPA要求 ${real(r.required_gpa)}（当前 ${real(s.cumulative_gpa)}）。`;
  return `竞赛【${r.comp_name}（${r.comp_tier}）】能力契合度 ${tag} 分；核心匹配技能：[${match}]；竞赛积分表现 ${real(b.competition_score)} 分。`;
}

function generate(s: Row, term_id: number, config?: number) {
  const t = state.tables,
    student_id = s.student_id;
  const tags = join(
    owned(t.student_tag, student_id),
    t.tag_definition,
    "tag_id",
  );
  const effective = (r: Row) => r.proficiency_score * (r.is_verified ? 1 : 0.7);
  // Feedback follows the target across terms, including after a configuration change.
  const feedback = new Map<number, number>();
  for (const f of owned(t.rec_feedback_log, student_id))
    feedback.set(
      f.rec_id,
      (feedback.get(f.rec_id) ?? 0) + actions[f.action_type],
    );
  const history = owned(t.rec_result, student_id);
  for (const { kind, table, eligible } of targetKinds) {
    const c = t.rec_weight_config
      .filter(
        (r) =>
          r.is_active &&
          r.target_type === kind &&
          (config == null || config === r.config_id),
      )
      .sort(by("config_id"))
      .at(-1);
    if (!c) continue;
    const prefix = kind.toLowerCase(),
      id = prefix + "_id",
      key = "target_" + id;
    const ranked = t[table]
      .filter((r) => eligible(r, s))
      .map((r) => {
        const needs = t[prefix + "_tag"]
          .filter((n) => n[id] === r[id])
          .sort(by("tag_id"));
        const names: string[] = [];
        const points = sum(needs, (n) => {
          const exact = tags.find((a) => a.tag_id === n.tag_id);
          const children = tags.filter((a) => a.parent_tag_id === n.tag_id);
          if (exact || children.length)
            names.push(one(t.tag_definition, "tag_id", n.tag_id).tag_name);
          const value = exact
            ? effective(exact)
            : 0.6 * Math.max(0, ...children.map(effective));
          return n.tag_weight * value;
        });
        const tag_match_score = score(
          points / (sum(needs, (n) => n.tag_weight) || 1),
        );
        const raw = sum(
          history.filter((a) => a[key] === r[id]),
          (a) => feedback.get(a.rec_id) ?? 0,
        );
        const meets = kind !== "PROJECT" || s.cumulative_gpa >= r.required_gpa;
        const b = {
          tag_match_score,
          academic_score: meets
            ? s.course_dim_score
            : round(0.75 * s.course_dim_score),
          competition_score: s.competition_dim_score,
          research_score: s.research_dim_score,
          feedback_adj_raw: Math.min(20, Math.max(-20, raw)),
          ...(kind === "PROJECT" ? { meets_gpa_req: meets } : {}),
        };
        const base =
          (c.w_tag_match * b.tag_match_score +
            c.w_academic_gpa * b.academic_score +
            c.w_competition * b.competition_score +
            c.w_research * b.research_score) /
          coreSum(c);
        return {
          target: r[id],
          total_score: score(base + c.w_feedback_adj * b.feedback_adj_raw),
          score_breakdown: b,
          explain_reason: explain(kind, r, s, b, names),
        };
      });
    ranked.sort(
      (a, b) =>
        b.total_score - a.total_score ||
        b.score_breakdown.tag_match_score - a.score_breakdown.tag_match_score ||
        a.target - b.target,
    );
    // target_id is unique, so sorted positions equal DENSE_RANK over all three keys.
    ranked.forEach(({ target, ...result }, i) => {
      upsert(
        t.rec_result,
        "rec_id",
        { student_id, term_id, target_type: kind, [key]: target },
        {
          target_mentor_id: null,
          target_competition_id: null,
          target_project_id: null,
          [key]: target,
          config_id: c.config_id,
          ...result,
          rec_rank: i + 1,
          generated_at: s.refreshed_at,
        },
      );
    });
  }
}

const hidden = "[已隐藏]";
const grantees = ["SPECIFIC_MENTOR", "ADMIN_ONLY", "ALL_MENTORS"];
function unexpired(value: string | null) {
  if (value == null) return true;
  // SQLite uses UTC with a space separator. Preserve explicit ISO time zones.
  const utc = /(?:Z|[+-]\d\d:\d\d)$/i.test(value)
    ? value
    : value.replace(" ", "T") + "Z";
  return Date.parse(utc) > Date.now();
}
function levels(mid: number, sid: number) {
  const t = state.tables;
  const active = owned(t.student_privacy_grant, sid)
    .filter(
      (g) =>
        g.is_active &&
        (g.grantee_mentor_id == null || g.grantee_mentor_id === mid) &&
        unexpired(g.expires_at),
    )
    .sort(
      (a, b) =>
        grantees.indexOf(a.grantee_type) - grantees.indexOf(b.grantee_type),
    );
  return Object.fromEntries(
    t.privacy_scope.map((p) => {
      const g = active.find((g) => g.scope_id === p.scope_id);
      return [
        p.scope_code,
        g?.grantee_type === "ADMIN_ONLY"
          ? "HIDDEN"
          : (g?.visibility_level ?? p.default_level),
      ];
    }),
  );
}
function basic(s: Row, level: string) {
  if (level === "FULL") return pick(s, "full_name student_no");
  return level === "MASKED"
    ? {
        full_name: s.full_name[0] + "**",
        student_no: s.student_no.slice(0, 4) + "****",
      }
    : { full_name: "[匿名学生]", student_no: hidden, major_track: hidden };
}
function visible(mid: number, sid: number) {
  const t = state.tables,
    s = one(t.student, "student_id", sid);
  const viewer = one(t.mentor, "mentor_id", mid);
  const u = one(t.sys_user, "user_id", s.user_id),
    phone = u.phone || "未填写";
  const l = levels(mid, sid),
    { awards, research, tags } = facts(sid);
  const show = (k: string, value: string, mask: string) =>
    l[k] === "FULL" ? value : l[k] === "MASKED" ? mask : hidden;
  const details = (k: string, rows: Row[], full: string, mask: string) =>
    l[k] === "HIDDEN"
      ? []
      : rows.map((r) => pick(r, l[k] === "FULL" ? full : mask));
  const gpa = s.cumulative_gpa;
  const summary: Row = {
    BASIC: "BASIC_PROFILE",
    GRADES: "COURSE_GRADES",
    AWARDS: "COMPETITION_AWARDS",
    RESEARCH: "RESEARCH_OUTPUTS",
    TAGS: "TAG_DETAILS",
    CONTACT: "CONTACT_INFO",
  };
  insert(t.profile_access_log, "access_log_id", {
    student_id: sid,
    viewer_user_id: viewer.user_id,
    accessed_scopes: Object.keys(l).join(","),
    effective_visibility: Object.keys(summary)
      .map((k) => k + ":" + l[summary[k]])
      .join("|"),
    access_purpose: "导师浏览学生画像",
    accessed_at: now(),
  });
  return {
    ...pick(s, "student_id grade_year major_track"),
    ...basic(s, l.BASIC_PROFILE),
    visible_gpa: show(
      "COURSE_GRADES",
      gpa.toFixed(2),
      (gpa >= 3.7 ? "GPA>=3.70" : "GPA<3.70") + " (脱敏分段)",
    ),
    visible_credits: show(
      "COURSE_GRADES",
      s.total_credits.toFixed(1),
      "[已脱敏]",
    ),
    visible_awards: details(
      "COMPETITION_AWARDS",
      awards,
      "comp_name comp_tier award_tier team_role award_date",
      "comp_tier award_tier",
    ),
    visible_research: details(
      "RESEARCH_OUTPUTS",
      research,
      "output_type output_title venue_or_pub author_order",
      "output_type author_order",
    ),
    visible_tags: details(
      "TAG_DETAILS",
      tags,
      "tag_code tag_name proficiency_score is_verified",
      "tag_name is_verified",
    ),
    visible_email: show(
      "CONTACT_INFO",
      u.email,
      u.email.replace(/(^.).*(@.*$)/, "$1***$2"),
    ),
    visible_phone: show(
      "CONTACT_INFO",
      phone,
      phone.replace(/(\d{3})\d{4}(\d{4})/, "$1****$2"),
    ),
    effective_visibility: l,
  };
}

function validate(ok: boolean, msg = "请检查必填字段、参数类型和分数范围") {
  if (!ok) throw Error(msg);
}
function numeric(x: unknown, max = 100) {
  validate(typeof x === "number" || (typeof x === "string" && !!x.trim()));
  const n = Number(x);
  validate(Number.isFinite(n) && n >= 0 && n <= max);
  return n;
}
function integer(x: unknown) {
  const n = numeric(x, Number.MAX_SAFE_INTEGER);
  validate(Number.isInteger(n));
  return n;
}
function flag(x: unknown, defaultValue: boolean) {
  if (x === undefined) return defaultValue;
  const value = typeof x === "string" ? x.toLowerCase() : x;
  if (
    [true, 1, "1", "true", "yes", "on", "y", "t"].some(
      (option) => option === value,
    )
  )
    return true;
  validate(
    [false, 0, "0", "false", "no", "off", "n", "f"].some(
      (option) => option === value,
    ),
  );
  return false;
}
function optionalText(x: unknown, max: number) {
  validate(x == null || (typeof x === "string" && x.length <= max));
  return x ?? null;
}
function grant(sid: number, b: Row) {
  const t = state.tables;
  one(t.student, "student_id", sid);
  const { scope_id } = one(t.privacy_scope, "scope_code", b.scope_code);
  const { grantee_type, visibility_level } = b;
  validate(
    grantees.includes(grantee_type) &&
      ["FULL", "MASKED", "HIDDEN"].includes(visibility_level),
  );
  const mid = b.grantee_mentor_id == null ? null : integer(b.grantee_mentor_id);
  validate(
    (grantee_type === "SPECIFIC_MENTOR") === (mid != null),
    "请核对指定导师",
  );
  if (mid != null) one(t.mentor, "mentor_id", mid);
  return upsert(
    t.student_privacy_grant,
    "grant_id",
    { student_id: sid, scope_id, grantee_type, grantee_mentor_id: mid },
    {
      visibility_level,
      is_active: flag(b.is_active, true),
      expires_at: null,
      updated_at: now(),
    },
  );
}

function insert(rows: Row[], id: string, data: Row) {
  const row = { ...data, [id]: (rows.at(-1)?.[id] ?? 0) + 1 };
  rows.push(row);
  return row;
}
function claim(sid: number, b: Row) {
  const t = state.tables;
  one(t.student, "student_id", sid);
  const tag_id = integer(b.tag_id);
  one(t.tag_definition, "tag_id", tag_id);
  validate(
    typeof b.evidence_desc === "string" && !!b.evidence_desc.trim(),
    "请填写申报依据",
  );
  return insert(t.tag_audit_request, "audit_id", {
    student_id: sid,
    tag_id,
    claimed_score: numeric(b.claimed_score),
    evidence_desc: b.evidence_desc,
    evidence_url: optionalText(b.evidence_url, 255),
    audit_status: "PENDING",
    reviewer_user_id: null,
    approved_score: null,
    review_comment: null,
    submitted_at: now(),
    reviewed_at: null,
  });
}

function review(id: number, b: Row) {
  const t = state.tables;
  const a = t.tag_audit_request.find((r) => r.audit_id === id);
  if (!a || a.audit_status !== "PENDING") throw Error("申请不存在或已处理");
  const { audit_status, review_comment = "" } = b;
  validate(
    ["APPROVED", "REJECTED"].includes(audit_status) &&
      typeof review_comment === "string",
  );
  const value =
    b.approved_score == null ? a.claimed_score : numeric(b.approved_score);
  const approved_score = audit_status === "APPROVED" ? value : null;
  const reviewed_at = now();
  Object.assign(a, {
    audit_status,
    review_comment,
    approved_score,
    reviewed_at,
    reviewer_user_id: t.academic_admin[0].user_id,
  });
  if (approved_score != null) {
    const { student_id, tag_id } = a;
    const old = t.student_tag.find(
      (r) => r.student_id === student_id && r.tag_id === tag_id,
    );
    upsert(
      t.student_tag,
      "student_tag_id",
      { student_id, tag_id },
      {
        source_type: "ADMIN_ASSIGNED",
        proficiency_score: Math.max(
          old?.proficiency_score ?? 0,
          approved_score,
        ),
        is_verified: true,
        verified_at: reviewed_at,
        updated_at: reviewed_at,
      },
    );
  }
  return a;
}

function tune(id: number, b: Row, term: number) {
  const t = state.tables;
  const config = one(t.rec_weight_config, "config_id", id);
  const changes = Object.fromEntries(
    weights.map((k) => [k, numeric(b[k], 99.99)]),
  );
  validate(coreSum(changes) > 0, "四项基础权重之和必须大于 0");
  const recalculate = flag(b.recalculate, false);
  function stats() {
    const rows = t.rec_result.filter(
      (r) => r.config_id === id && r.term_id === term,
    );
    return { count: rows.length, mean: mean(rows) };
  }
  const before = stats();
  Object.assign(config, changes, {
    updated_by: t.academic_admin[0].admin_id,
    updated_at: now(),
  });
  if (recalculate) {
    refresh();
    for (const s of state.mv_student_profile_wide) generate(s, term, id);
  }
  return { config, before, after: stats() };
}

function performanceSummary() {
  const t = state.tables;
  const counts = new Map<number, Row>();
  for (const f of t.rec_feedback_log) {
    const events = counts.get(f.rec_id) ?? {};
    const key = f.action_type.toLowerCase() + "_cnt";
    events[key] = (events[key] ?? 0) + 1;
    counts.set(f.rec_id, events);
  }
  const groups = new Map<string, Row>();
  for (const r of t.rec_result) {
    const { config_name } = one(t.rec_weight_config, "config_id", r.config_id);
    const key = r.target_type + ":" + config_name;
    if (!groups.has(key))
      groups.set(key, {
        target_type: r.target_type,
        config_name,
        total_recommendations: 0,
        points: 0,
        impression_cnt: 0,
        click_cnt: 0,
        favorite_cnt: 0,
        apply_cnt: 0,
        dismiss_cnt: 0,
      });
    const g = groups.get(key)!;
    g.total_recommendations++;
    g.points += r.total_score;
    for (const [key, count] of Object.entries(counts.get(r.rec_id) ?? {}))
      g[key] += count;
  }
  return [...groups.values()]
    .sort((a, b) => a.target_type.localeCompare(b.target_type))
    .map(({ points, ...g }) => ({
      ...g,
      avg_total_score: round(points / g.total_recommendations),
      ctr_pct: g.impression_cnt
        ? round((100 * g.click_cnt) / g.impression_cnt)
        : null,
      apply_rate_pct: round((100 * g.apply_cnt) / g.total_recommendations),
    }));
}

function dispatch(path: string, b: Row, method: string) {
  const [route, query] = path.split("?");
  const ids: number[] = [];
  const pattern = route.replace(/\/(\d+)(?=\/|$)/g, (_, id) => {
    ids.push(integer(id));
    return "/:id";
  });
  const [id, sid] = ids;
  const t = state.tables,
    wide = state.mv_student_profile_wide;
  const terms = [...t.academic_term].sort((a, b) =>
    b.start_date.localeCompare(a.start_date),
  );
  const current = (terms.find((r) => r.is_current) ?? terms[0]).term_id;
  const term = (x: unknown) => (x == null ? current : integer(x) || current);
  const start = performance.now();
  const elapsed = () => round(performance.now() - start);
  switch (method + " " + pattern) {
    case "GET system/status":
      return {
        mode: "static",
        host: "GitHub Pages 在线演示",
        name: "浏览器内存镜像",
        table_count: Object.keys(t).length,
        last_error: null,
        port: null,
        counts: Object.fromEntries(
          Object.entries(t).map(([k, rows]) => [k, rows.length]),
        ),
      };
    case "POST system/db-connect":
      throw Error(
        "GitHub Pages 在线演示仅使用浏览器内存。请在本地运行 .\\app\\start_app.ps1 连接 PostgreSQL 18。",
      );
    case "GET schema/model":
      return state.schema;
    case "GET student/list":
      return t.student.map((s) =>
        pick(s, "student_id student_no full_name major_track class_name"),
      );
    case "GET student/:id/profile":
      return profile(id);
    case "POST student/:id/tag-audit":
      return claim(id, b);
    case "GET student/:id/recommendations":
      return recommendations(
        id,
        term(new URLSearchParams(query).get("term_id")),
      );
    case "POST student/:id/recommendations/generate": {
      const term_id = term(b.term_id);
      const config = b.config_id == null ? undefined : integer(b.config_id);
      one(t.student, "student_id", id);
      one(t.academic_term, "term_id", term_id);
      refresh();
      generate(
        one(state.mv_student_profile_wide, "student_id", id),
        term_id,
        config,
      );
      return recommendations(id, term_id);
    }
    case "POST recommendations/:id/feedback": {
      const { student_id } = one(t.rec_result, "rec_id", id);
      validate(
        typeof b.action_type === "string" &&
          Object.hasOwn(actions, b.action_type),
      );
      return insert(t.rec_feedback_log, "feedback_id", {
        rec_id: id,
        student_id,
        action_type: b.action_type,
        dwell_seconds:
          b.dwell_seconds == null ? null : integer(b.dwell_seconds),
        feedback_note: optionalText(b.feedback_note, 200),
        created_at: now(),
      });
    }
    case "GET student/:id/privacy":
      return {
        scopes: t.privacy_scope,
        grants: join(
          owned(t.student_privacy_grant, id),
          t.privacy_scope,
          "scope_id",
        ),
      };
    case "PUT student/:id/privacy":
      return grant(id, b);
    case "GET mentor/list":
      return t.mentor.map((m) => ({
        ...m,
        tags: join(
          t.mentor_tag.filter((r) => r.mentor_id === m.mentor_id),
          t.tag_definition,
          "tag_id",
        ).sort(by("tag_id")),
        projects: t.research_project.filter((r) => r.mentor_id === m.mentor_id),
      }));
    case "GET mentor/:id/students":
      one(t.mentor, "mentor_id", id);
      return wide.map((s) => ({
        ...pick(s, cardFields),
        ...basic(s, levels(id, s.student_id).BASIC_PROFILE),
      }));
    case "GET mentor/:id/student/:id/profile":
      return visible(id, sid);
    case "GET admin/profile-benchmark":
      // One PostgreSQL 18.6 run on the six-student seed, with plan excerpts.
      return {
        mode: "static",
        is_reference: true,
        source_ms: 1.506,
        wide_ms: 0.045,
        planning_source_ms: 16.85,
        planning_wide_ms: 2.588,
        speedup: 33.47,
        row_count: 6,
        source_plan_node: "Sort",
        wide_plan_node: "Sort",
        source_plan_text:
          "参考计划节选\nSort  (cost=260.31..260.31 rows=2 width=746)\n  Sort Method: quicksort  Memory: 27kB\n  Buffers: shared hit=29\n  ->  Merge Left Join  (cost=236.79..260.30 rows=2 width=746)",
        wide_plan_text:
          "参考计划节选\nSort  (cost=1.14..1.15 rows=6 width=746)\n  Sort Key: composite_profile_score DESC\n  Sort Method: quicksort  Memory: 27kB\n  ->  Seq Scan on mv_student_profile_wide  (cost=0.00..1.06 rows=6 width=746)",
        note: "当前为 GitHub Pages 静态演示参考数据；在本地启动并连接 PostgreSQL 18 实库即可执行真实 EXPLAIN (ANALYZE, FORMAT JSON) 对比。",
      };
    case "GET admin/overview":
      return {
        terms,
        admin: t.academic_admin[0],
        profiles: wide.length,
        refreshed_at:
          wide
            .map((r) => r.refreshed_at)
            .sort()
            .at(-1) ?? null,
        pending: t.tag_audit_request.filter((a) => a.audit_status === "PENDING")
          .length,
        snapshots: t.profile_snapshot.length,
        recommendations: t.rec_result.length,
      };
    case "GET admin/audits":
      return [...t.tag_audit_request].reverse().map((a) => ({
        ...a,
        ...pick(
          one(t.student, "student_id", a.student_id),
          "full_name student_no",
        ),
        tag_name: one(t.tag_definition, "tag_id", a.tag_id).tag_name,
      }));
    case "POST admin/audits/:id/review":
      return review(id, b);
    case "POST admin/profile-wide/refresh":
      refresh();
      return {
        elapsed_ms: elapsed(),
        count: state.mv_student_profile_wide.length,
      };
    case "POST admin/snapshots/create": {
      const term_id = term(b.term_id);
      capture(term_id);
      return {
        term_id,
        elapsed_ms: elapsed(),
        count: t.profile_snapshot.filter((p) => p.term_id === term_id).length,
      };
    }
    case "GET admin/weights":
      return t.rec_weight_config;
    case "PUT admin/weights/:id":
      return tune(id, b, current);
    case "GET admin/access-logs":
      return [...t.profile_access_log].reverse().map((a) => ({
        ...a,
        ...pick(
          one(t.student, "student_id", a.student_id),
          "full_name student_no",
        ),
        viewer_username: one(t.sys_user, "user_id", a.viewer_user_id).username,
        viewer_name:
          t.mentor.find((m) => m.user_id === a.viewer_user_id)?.full_name ??
          null,
      }));
    case "GET admin/rec-performance":
      return performanceSummary();
    default:
      throw Error("未找到接口");
  }
}

export async function staticApi(
  path: string,
  body?: Row,
  method = body === undefined ? "GET" : "POST",
): Promise<any> {
  const snapshot = await seed();
  state ??= structuredClone(snapshot);
  // Like a JSON response, callers get independent values, never mutable table references.
  return structuredClone(dispatch(path, body ?? {}, method));
}
