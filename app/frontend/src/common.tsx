import { useState, useEffect, useRef, ReactNode } from "react";
import * as echarts from "echarts/core";
import { RadarChart, LineChart, BarChart } from "echarts/charts";
import {
  RadarComponent,
  TooltipComponent,
  GridComponent,
  LegendComponent,
} from "echarts/components";
import { CanvasRenderer } from "echarts/renderers";
import { X, LoaderCircle } from "lucide-react";
import { staticApi } from "./staticApi";
export const IS_STATIC = import.meta.env.VITE_STATIC_MODE === "1";
echarts.use([
  RadarChart,
  LineChart,
  BarChart,
  RadarComponent,
  TooltipComponent,
  GridComponent,
  LegendComponent,
  CanvasRenderer,
]);
export type Row = Record<string, any>;
export const targets = {
  MENTOR: "导师",
  PROJECT: "科研课题",
  COMPETITION: "学科竞赛",
};
export const labels = {
  COURSE: "课程",
  SKILL: "技能",
  COMPETITION: "竞赛",
  RESEARCH: "科研",
};
export const levelNames = { FULL: "完整可见", MASKED: "脱敏", HIDDEN: "隐藏" };
const enumNames: Record<string, string> = {
  INTERNATIONAL: "国际级",
  NATIONAL: "国家级",
  PROVINCIAL: "省级",
  SCHOOL: "校级",
  GRAND: "特等奖",
  FIRST: "一等奖",
  SECOND: "二等奖",
  THIRD: "三等奖",
  PARTICIPATION: "参与奖",
  CAPTAIN: "队长",
  CORE: "核心成员",
  MEMBER: "队员",
  PAPER: "论文",
  PATENT: "专利",
  SOFTWARE_COPYRIGHT: "软件著作权",
  PROJECT_REPORT: "项目报告",
  OPEN_SOURCE: "开源成果",
  ACTIVE: "进行中",
  RECRUITING: "招募中",
  COMPLETED: "已结项",
  ARCHIVED: "已归档",
  PENDING: "待审",
  APPROVED: "通过",
  REJECTED: "驳回",
  WITHDRAWN: "已撤回",
  ...levelNames,
};
export const enumName = (value: string) => enumNames[value] ?? value;
export const termName = (code: string) =>
  code.replace(/-SPRING$/, " 春季").replace(/-FALL$/, " 秋季");
export const fmt = (n: any) => Number(n).toFixed(2);
export const colors = ["#265df0", "#0eaf98", "#f49b27", "#8656e4"];
export const date = (s: string) => s?.replace("T", " ").slice(0, 19);
export function PageLink({
  page,
  children,
  className,
}: {
  page: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <a
      className={className}
      href={(IS_STATIC ? "#/" : "/") + page}
      onClick={(e) => {
        if (IS_STATIC || e.ctrlKey || e.metaKey || e.shiftKey || e.altKey)
          return;
        e.preventDefault();
        history.pushState({}, "", e.currentTarget.href);
        window.dispatchEvent(new PopStateEvent("popstate"));
        scrollTo(0, 0);
      }}
    >
      {children}
    </a>
  );
}

export function contributions(r: Row) {
  const b = r.score_breakdown;
  const parts = [
    ["标签匹配", b.tag_match_score, r.w_tag_match],
    ["学业基础", b.academic_score, r.w_academic_gpa],
    ["竞赛表现", b.competition_score, r.w_competition],
    ["科研素养", b.research_score, r.w_research],
    ["反馈调节", b.feedback_adj_raw, r.w_feedback_adj],
  ] as const;
  const sum = parts
    .slice(0, 4)
    .reduce((total, [, , weight]) => total + Number(weight), 0);
  return {
    sum,
    items: parts.map(([name, score, weight], i) => ({
      name,
      score: Number(score),
      weight: Number(weight),
      value: (Number(score) * Number(weight)) / (i === 4 ? 1 : sum),
    })),
  };
}

export function notify(msg: string, bad = false) {
  window.dispatchEvent(new CustomEvent("notice", { detail: { msg, bad } }));
}
export async function api(
  path: string,
  body?: any,
  method = body !== undefined ? "POST" : "GET",
) {
  if (IS_STATIC) return staticApi(path, body, method);
  const res = await fetch("/api/" + path, {
    method,
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw Error((await res.json()).detail || "请求失败");
  return res.json();
}
export async function act(fn: () => Promise<any>) {
  try {
    await fn();
  } catch (e: any) {
    notify(e.message, true);
  }
}
export function useData(path: string, version = 0) {
  const [item, set] = useState<{ path: string; value: any }>();
  useEffect(() => {
    if (!path) return;
    let alive = true;
    act(async () => {
      const value = await api(path);
      if (alive) set({ path, value });
    });
    return () => {
      alive = false;
    };
  }, [path, version]);
  return item?.path === path ? item.value : null;
}
export function Chart({ option }: { option: any }) {
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const graph = echarts.init(ref.current!);
    graph.setOption({
      color: colors,
      textStyle: { fontFamily: "Microsoft YaHei, sans-serif" },
      ...option,
    });
    const ro = new ResizeObserver(() => graph.resize());
    ro.observe(ref.current!);
    return () => {
      ro.disconnect();
      graph.dispose();
    };
  }, [option]);
  return <div ref={ref} className="chart" />;
}
export function Loading() {
  return (
    <div className="p-12 flex justify-center text-blue-600">
      <LoaderCircle className="animate-spin" />
    </div>
  );
}
export function Tabs({
  options,
  value,
  onChange,
  style = "tabs",
}: {
  options: Row;
  value: string;
  onChange: (s: string) => void;
  style?: string;
}) {
  return (
    <div className={style}>
      {Object.entries(options).map(([k, v]) => (
        <button
          key={k}
          className={value === k ? "active" : ""}
          onClick={() => onChange(k)}
        >
          {v}
        </button>
      ))}
    </div>
  );
}
export function Modal({
  title,
  close,
  children,
}: {
  title: string;
  close: () => void;
  children: ReactNode;
}) {
  useEffect(() => {
    const fn = (e: KeyboardEvent) => {
      if (e.key === "Escape") close();
    };
    window.addEventListener("keydown", fn);
    return () => window.removeEventListener("keydown", fn);
  }, [close]);
  return (
    <div
      className="veil"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) close();
      }}
    >
      <section className="dialog" role="dialog" aria-label={title}>
        <div className="between mb-5">
          <h2>{title}</h2>
          <button onClick={close} aria-label="关闭">
            <X />
          </button>
        </div>
        {children}
      </section>
    </div>
  );
}
export function Table({ columns, rows }: { columns: Row; rows: Row[] }) {
  return (
    <div className="overflow-auto">
      <table>
        <thead>
          <tr>
            {Object.values(columns).map((v, i) => (
              <th key={i}>{v}</th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((r, i) => (
            <tr key={i}>
              {Object.keys(columns).map((k) => (
                <td key={k}>{r[k] ?? "—"}</td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
      {!rows.length && <p className="empty">暂无记录</p>}
    </div>
  );
}
export function Heading({
  icon: Icon,
  children,
}: {
  icon: any;
  children: ReactNode;
}) {
  return (
    <h2>
      <Icon size={21} />
      {children}
    </h2>
  );
}
