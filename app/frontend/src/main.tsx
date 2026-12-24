import { createRoot } from "react-dom/client";
import { useEffect, useState } from "react";
import {
  Calculator,
  Database,
  ChevronDown,
  GraduationCap,
  Network,
  BookOpenCheck,
  ShieldCheck,
  CheckCircle2,
  AlertCircle,
  ArrowRightLeft,
} from "lucide-react";
import {
  PageLink,
  useData,
  Row,
  api,
  Loading,
  Modal,
  act,
  IS_STATIC,
} from "./common";
import { resetStaticState } from "./staticApi";
import Scoring from "./Scoring";
import Student from "./Student";
import { Admin, Mentor } from "./Staff";
import Modeling from "./Modeling";
import "./style.css";

const pages = [
  ["student", "学生端", GraduationCap],
  ["mentor", "导师端", BookOpenCheck],
  ["admin", "管理端", ShieldCheck],
  ["scoring", "评分透明", Calculator],
  ["modeling", "建模工作台", Network],
] as const;
function Connection({ status, close }: { status: Row; close: () => void }) {
  const [busy, set] = useState(false),
    [error, setError] = useState(status.last_error);
  if (IS_STATIC)
    return (
      <Modal title="在线演示模式 (GitHub Pages)" close={close}>
        <p className="note mb-4">
          本页使用浏览器内存中的 26
          张演示表。切换角色可查看同一次操作的结果，刷新页面或关闭标签页会丢弃修改。
        </p>
        <p className="mb-4">
          如需连接 PostgreSQL 18，请在本地项目根目录运行{" "}
          <code>.\app\start_app.ps1</code>，打开本地页面后点击顶部数据库徽章。
        </p>
        <button
          className="primary"
          onClick={() =>
            act(async () => {
              await resetStaticState();
              sessionStorage.removeItem("sid");
              location.reload();
            })
          }
        >
          重置浏览器演示数据
        </button>
      </Modal>
    );
  async function connect(body: Row) {
    set(true);
    setError("");
    try {
      await api("system/db-connect", body);
      location.reload();
    } catch (e: any) {
      setError(e.message);
      set(false);
    }
  }
  return (
    <Modal title="数据库连接" close={close}>
      <p className="note mb-4">
        {status.mode === "demo"
          ? "演示模式 · SQLite 内存镜像"
          : status.host + " / " + status.name}
        　{status.table_count} 张表
      </p>
      <form
        onSubmit={(e) => {
          e.preventDefault();
          connect({
            ...Object.fromEntries(new FormData(e.currentTarget)),
            mode: "postgres",
          });
        }}
      >
        <div className="grid grid-cols-[2fr_1fr] gap-3">
          <label>
            主机
            <input name="host" defaultValue="127.0.0.1" required />
          </label>
          <label>
            端口
            <input type="number" name="port" defaultValue="5432" required />
          </label>
        </div>
        <label>
          数据库
          <input name="db" defaultValue="ieee_profile_rec" required />
        </label>
        <label>
          用户名
          <input name="user" defaultValue="postgres" required />
        </label>
        <label>
          密码
          <input name="password" type="password" autoComplete="off" required />
        </label>
        <p className="muted my-3">
          连接信息仅在本次服务运行期间使用。切换将影响本服务的所有页面。
        </p>
        {error && <p className="text-red-600 mb-3">{error}</p>}
        <div className="flex flex-wrap gap-2 justify-end">
          {status.mode !== "demo" && (
            <button
              className="btn"
              type="button"
              disabled={busy}
              onClick={() => connect({ mode: "demo" })}
            >
              切回演示模式
            </button>
          )}
          <button className="primary" disabled={busy}>
            {busy ? "连接中…" : "测试并切换至 PostgreSQL 18"}
          </button>
        </div>
      </form>
    </Modal>
  );
}
function Notice() {
  const [info, set] = useState<Row>();
  useEffect(() => {
    let t: number;
    const fn = (e: any) => {
      set(e.detail);
      clearTimeout(t);
      t = window.setTimeout(() => set(undefined), 3500);
    };
    window.addEventListener("notice", fn);
    return () => window.removeEventListener("notice", fn);
  }, []);
  return info ? (
    <div className="toast" role="status">
      {info.bad ? (
        <AlertCircle color="#ffb179" />
      ) : (
        <CheckCircle2 color="#5eead4" />
      )}
      {info.msg}
    </div>
  ) : null;
}
function currentPage() {
  if (!IS_STATIC) return location.pathname.slice(1) || "student";
  const slug = location.hash.slice(2);
  return pages.some(([key]) => key === slug) ? slug : "student";
}
function App() {
  const [page, change] = useState(currentPage),
    [db, setDb] = useState(false);
  const [sid, student] = useState(Number(sessionStorage.getItem("sid")) || 0),
    [mid, mentor] = useState(0);
  const studentPage = page === "student" || page === "scoring";
  const status = useData("system/status"),
    mentors = useData(
      page === "student" || page === "mentor" ? "mentor/list" : "",
    ),
    students = useData(studentPage ? "student/list" : "");
  useEffect(() => {
    const event = IS_STATIC ? "hashchange" : "popstate";
    const pop = () => {
      change(currentPage());
      if (IS_STATIC) scrollTo(0, 0);
    };
    window.addEventListener(event, pop);
    return () => window.removeEventListener(event, pop);
  }, []);
  const s =
    students?.find((r) => r.student_id === sid) ||
    students?.find((r) => r.student_no === "2024010001") ||
    students?.[0];
  const m = mentors?.find((r) => r.mentor_id === mid) || mentors?.[0];
  const person = studentPage ? s : page === "mentor" ? m : null;
  return (
    <>
      <Notice />
      <header>
        <div className="bar">
          <div className="brand">
            <div className="logo">
              <GraduationCap size={30} strokeWidth={1.9} />
            </div>
            <div>
              <strong>IEEE 荣誉班</strong>
              <small>学生画像与科研推荐系统</small>
            </div>
          </div>
          <nav>
            {pages.map(([key, title, Icon]) => (
              <PageLink
                key={key}
                page={key}
                className={page === key ? "active" : ""}
              >
                <Icon size={18} />
                {title}
              </PageLink>
            ))}
          </nav>
          <div className="tools">
            {status && (
              <button className="db" onClick={() => setDb(true)}>
                <Database size={15} />
                {IS_STATIC
                  ? "在线演示模式 (GitHub Pages)"
                  : status.mode === "demo"
                    ? "演示模式"
                    : "PostgreSQL 18 实库"}
                {status.mode === "demo" && <span> (SQLite 镜像)</span>}
                <ArrowRightLeft size={14} />
              </button>
            )}
            {person && (
              <div className="switch">
                <b>{person.full_name[0]}</b>
                {person.full_name}
                <ChevronDown size={15} />
                <select
                  aria-label={studentPage ? "切换学生" : "切换导师"}
                  value={studentPage ? s.student_id : m.mentor_id}
                  onChange={(e) => {
                    if (studentPage) {
                      student(+e.target.value);
                      sessionStorage.setItem("sid", e.target.value);
                    } else mentor(+e.target.value);
                  }}
                >
                  {(studentPage ? students : mentors).map((r) => (
                    <option
                      key={r.user_id || r.student_id}
                      value={r.student_id || r.mentor_id}
                    >
                      {r.full_name}　{r.student_no || r.lab_name}
                    </option>
                  ))}
                </select>
              </div>
            )}
          </div>
        </div>
      </header>
      <main className={page === "modeling" ? "work" : ""}>
        {page === "modeling" ? (
          <Modeling />
        ) : page === "admin" ? (
          <Admin />
        ) : page === "scoring" ? (
          !students ? (
            <Loading />
          ) : s ? (
            <Scoring key={s.student_id} sid={s.student_id} />
          ) : (
            <p className="empty">当前库暂无学生，请检查种子数据。</p>
          )
        ) : !mentors || (page === "student" && !students) ? (
          <Loading />
        ) : page === "mentor" ? (
          m ? (
            <Mentor key={m.mentor_id} mentor={m} />
          ) : (
            <p className="empty">当前库暂无导师，请检查种子数据。</p>
          )
        ) : s ? (
          <Student key={s.student_id} sid={s.student_id} mentors={mentors} />
        ) : (
          <p className="empty">当前库暂无学生，请检查种子数据。</p>
        )}
      </main>
      {db && <Connection status={status} close={() => setDb(false)} />}
    </>
  );
}
createRoot(document.getElementById("root")!).render(<App />);
