# IEEE 荣誉班学生画像与科研推荐系统

**数据库系统课程设计 · 选题 12**　[打开 GitHub Pages 在线演示](https://coool-day.github.io/ieee-honors-profile-rec/)　[查看部署记录](https://github.com/coool-day/ieee-honors-profile-rec/actions/workflows/deploy-pages.yml)

[![学生端](https://img.shields.io/badge/学生端-画像与推荐-2258bf)](https://coool-day.github.io/ieee-honors-profile-rec/#/student)
[![导师端](https://img.shields.io/badge/导师端-授权调阅-008678)](https://coool-day.github.io/ieee-honors-profile-rec/#/mentor)
[![管理端](https://img.shields.io/badge/管理端-审核与统计-be6109)](https://coool-day.github.io/ieee-honors-profile-rec/#/admin)
[![评分透明](https://img.shields.io/badge/评分透明-逐项验算-265df0)](https://coool-day.github.io/ieee-honors-profile-rec/#/scoring)
[![建模工作台](https://img.shields.io/badge/建模工作台-CDM%20·%20LDM%20·%20PDM-7846b8)](https://coool-day.github.io/ieee-honors-profile-rec/#/modeling)

从学生的课程、技能、竞赛和科研记录生成四维画像，按学期观察变化，再为学生推荐导师、科研课题与学科竞赛。导师调阅画像时，系统依次解析六个隐私域的权限，并记录实际生效的可见范围。

> 在线演示使用公开的课程样例数据，所有修改仅保存在当前标签页内存中。请在同一页用顶部导航切换角色。刷新页面或点击顶部模式徽章中的「重置浏览器演示数据」即可复原。演示中的权限用于展示规则，任何访客都能下载完整样例。请勿输入真实个人信息或凭据。

## 试用路线

| 入口 | 可以验证的行为 |
| --- | --- |
| [学生端](https://coool-day.github.io/ieee-honors-profile-rec/#/student) | 查看从 2024 秋到 2026 春四个学期的维度分数和年级排名。在「学科竞赛」中对第一项点「不感兴趣」，收藏第二项，再点「重算推荐」。默认学生的两项排名会交换。 |
| [导师端](https://coool-day.github.io/ieee-honors-profile-rec/#/mentor) | 先在学生端将全体导师的课程成绩设为隐藏，再调阅该学生。成绩栏显示「[已隐藏]」，每次调阅追加一条访问日志。 |
| [管理端](https://coool-day.github.io/ieee-honors-profile-rec/#/admin) | 审批标签申请，刷新画像宽表，再回到学生端核对认证标签。还可生成学期快照、调整权重、查看转化率和访问日志。 |
| [评分透明](https://coool-day.github.io/ieee-honors-profile-rec/#/scoring) | 切换学生，逐条核对四维画像与综合分，再选择推荐目标查看基础权重、反馈调节和实际总分。 |
| [建模工作台](https://coool-day.github.io/ieee-honors-profile-rec/#/modeling) | 按业务域筛选图纸，搜索 `cumulative_gpa` 定位字段，点击节点查看约束和 SQL，导出 SVG 或 PNG。 |

## 数据库设计

- **规范化与约束**　19 个实体与 7 个带属性的联系映射为 26 张第三范式（3NF）表，包含 47 条外键。推荐结果通过 Exclusive Arc 互斥约束保证一条记录只指向一种目标，部分唯一索引支持按学生、学期和目标更新结果。
- **画像与快照**　物化视图 `mv_student_profile_wide` 汇总学分加权成绩、认证技能、竞赛级别与科研署名贡献，按 30%、25%、20%、25% 合成画像分。快照保存四维分数和年级排名，重新生成会覆盖所选学期的记录。
- **可解释推荐**　递归 CTE 构建标签树。优先精确匹配，子标签回退按 60% 计入。四项基础分按权重归一化，叠加点击、收藏、投递和忽略反馈，输出分项得分、命中标签与排序原因。
- **隐私与审计**　指定导师授权优先，其次为仅管理员、全体导师和系统默认。仅采用生效且未过期的授权。对导师而言，「仅管理员」表示隐藏。每次调阅都写入 `profile_access_log`。

### 图纸预览

点击预览打开可缩放的 SVG 原图。

[![CDM 概念模型，19 个实体与 7 个联系](database_design/diagrams/01_cdm_er_diagram.png)](database_design/diagrams/01_cdm_er_diagram.svg)

[![PDM 物理模型，26 张表与画像宽表](database_design/diagrams/02_pdm_26tables_diagram.png)](database_design/diagrams/02_pdm_26tables_diagram.svg)

[![系统与数据库架构](database_design/diagrams/03_system_db_architecture.png)](database_design/diagrams/03_system_db_architecture.svg)

## 项目结构

| 文件 | 用途 |
| --- | --- |
| [数据库设计说明书与建模清单](database_design/00_数据库设计说明书_CDM_LDM_PDM建模清单.md) | CDM、LDM、PDM 映射和数据字典 |
| [01_schema_pgsql.sql](database_design/01_schema_pgsql.sql) | 表、主外键和约束 |
| [02_objects_pgsql.sql](database_design/02_objects_pgsql.sql) | 索引、视图、触发器、存储过程与隐私函数 |
| [03_seed_and_verify_pgsql.sql](database_design/03_seed_and_verify_pgsql.sql) | 原始样例数据和七组验证 |
| [PowerDesigner 操作指南](database_design/powerdesigner/README_PowerDesigner操作指南.md) | [生成 CDM](database_design/powerdesigner/build_ieee_topic12_cdm.vbs) · [从 SQL 反向生成 PDM](database_design/powerdesigner/reverse_sql_to_pdm.vbs) |
| [本地运行指南](app/README.md) · [原始验收记录](app/VERIFICATION.md) | FastAPI、React、SQLite、PostgreSQL 18 与三份 SQL 校验值 |
| [导出脚本](app/scripts/export_static_snapshot.py) · [浏览器 API](app/frontend/src/staticApi.ts) · [部署工作流](.github/workflows/deploy-pages.yml) | 从内存演示库生成可复现的 JSON，推送到 main 后由 GitHub Actions 构建并部署 |

## Docker Compose 一键部署（推荐）

在仓库根目录启动 Docker，运行以下命令。

```sh
docker compose up -d --build
```

打开 [本地工作台](http://127.0.0.1:8000)，确认顶部显示「PostgreSQL 18 实库」。首次启动时，数据库在空卷中依次执行 01 和 02，应用确认 `student` 为空后才调用 `seed_pg.py`。运行 `docker compose down` 停止服务并保留数据。已有卷不会自动重放 SQL。

仅应用端口绑定到本机。默认口令公开，仅供本机课程演示。可在首次启动前通过环境变量 `POSTGRES_USER` 和 `POSTGRES_PASSWORD` 覆盖，切勿提交密钥或对外开放未鉴权的应用。

在管理端展开性能对比卡片，查看相同降序排序下的源表聚合与物化视图直查计划。`GET /api/admin/profile-benchmark` 在 PostgreSQL 18 中分别报告执行和规划时间，加速比只比较执行时间，不含宽表刷新开销。SQLite 模式显示 20 次查询的中位数，Pages 展示固定参考值。六人样例的结果仅用于说明本次查询。

## Gitee 双仓镜像同步步骤

实验四指南第 9 项要求提交仓库地址。先在 Gitee 创建同名空仓库，将下方 `<你的用户名>` 替换为实际账号，在仓库根目录执行。

```sh
git remote add gitee https://gitee.com/<你的用户名>/ieee-honors-profile-rec.git
git push gitee main
```

后续提交后分别执行 `git push origin main` 和 `git push gitee main`。用 `git ls-remote origin refs/heads/main` 和 `git ls-remote gitee refs/heads/main` 核对两端提交号，再将 Gitee 仓库链接填入报告。

选题 12 已确认采用 **PostgreSQL 18**。画像宽表使用原生物化视图及其刷新机制，MySQL 8.0 无法直接执行本项目的物化视图 DDL。

## 本地启动

在 Windows 安装 Python、Node.js 22.12+（Vite 7 要求 `^20.19.0 || >=22.12.0`）和 npm，在项目根目录打开 PowerShell。首次运行需联网安装依赖并构建前端。

```powershell
.\app\start_app.ps1
```

打开 [本地学生端](http://127.0.0.1:8000/student) 或 [API 文档](http://127.0.0.1:8000/docs)。未配置实库时默认使用 SQLite 内存镜像。按 Ctrl+C 停止服务。本地应用用于单机课程演示，未实施登录鉴权，请仅在本机使用。

### 初始化 PostgreSQL 18

**仅对新建的空实验库执行以下命令。** 01 脚本含 `DROP CASCADE`，会删除同名对象。已有完整实验库时直接使用顶部数据库徽章连接。先运行一次启动脚本创建 Python 环境，停止服务后将 PostgreSQL 18 的 `bin` 目录加入 PATH 或设置 `IEEE_PG_BIN`，在提示时交互输入密码。

```powershell
$psql = if ($env:IEEE_PG_BIN) { Join-Path $env:IEEE_PG_BIN 'psql.exe' } else { 'psql.exe' }
& $psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -c "CREATE DATABASE ieee_profile_rec ENCODING 'UTF8';"
if ($LASTEXITCODE -ne 0) { throw '请检查数据库名及权限，停止初始化' }
& $psql -h 127.0.0.1 -U postgres -d ieee_profile_rec -v ON_ERROR_STOP=1 -f .\database_design\01_schema_pgsql.sql
if ($LASTEXITCODE -ne 0) { throw '建表失败' }
& $psql -h 127.0.0.1 -U postgres -d ieee_profile_rec -v ON_ERROR_STOP=1 -f .\database_design\02_objects_pgsql.sql
if ($LASTEXITCODE -ne 0) { throw '创建数据库对象失败' }
.\app\.venv\Scripts\python.exe .\app\seed_pg.py
```

[seed_pg.py](app/seed_pg.py) 默认保留两份待审申请，按时间回放四组事实，生成 24 份学期快照和 72 条当前学期推荐。若需完整七组验证，请在空表上将最后一行替换为 `.\app\.venv\Scripts\python.exe .\app\seed_pg.py --verify`。验证模式会审批陆明远的申请，并写入示例反馈和隐私策略。两种方式只选一种，避免重复导入。完成后重新启动应用，点击顶部徽章切换到 PostgreSQL 18。

## 复现在线演示与验收

在已完成首次启动且安装 Microsoft Edge 的环境中执行。导出脚本强制使用 SQLite，固定初始化时间为 2026-12-18 00:00:00 UTC。修改样例或模型后需重新导出并提交快照。部署工作流直接使用已提交的 JSON。

```powershell
$py = '.\app\.venv\Scripts\python.exe'
& $py -m pip install -r .\app\requirements-test.txt
& $py .\app\scripts\export_static_snapshot.py
& $py .\app\tests\static_parity.py
& $py .\app\tests\static_smoke.py
& $py .\app\tests\smoke.py --browser
```

对照测试逐项比较浏览器模块与 SQLite 的响应。静态浏览器测试在临时目录构建站点，按项目子路径启动本地 HTTP 服务，完成后自动清理。隔离 PostgreSQL 验收步骤见[本地运行指南](app/README.md)。
