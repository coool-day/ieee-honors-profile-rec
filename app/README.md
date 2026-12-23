# IEEE 荣誉班学生画像与科研推荐系统

## 启动

在实验四根目录打开 PowerShell，执行以下命令。

```powershell
.\app\start_app.ps1
```

打开 [学生端](http://127.0.0.1:8000/student)、[导师端](http://127.0.0.1:8000/mentor)、[管理端](http://127.0.0.1:8000/admin)、[建模工作台](http://127.0.0.1:8000/modeling) 或 [OpenAPI 文档](http://127.0.0.1:8000/docs)。按 Ctrl+C 停止。服务只绑定本机，单个 Uvicorn 进程提供 API 和已构建的 React 应用。页面提供角色切换，未实施登录和身份鉴权，适合本机课程演示。请勿对外开放或接入真实个人信息。

从 GitHub 克隆后，首次运行会创建 Python 虚拟环境并构建 `frontend/dist`，请先安装 Python、Node.js 22 和 npm。请保留与 app 同级的 database_design 目录，其中的 SQL、设计清单和图纸是运行时依赖。在线演示和静态测试见[项目首页](../README.md)。

## 演示步骤

1. 默认打开陆明远（2024010001）的画像。切换“维度分数 / 年级排名”，在“学业档案”核对课程、获奖、成果。在“标签申报”选择标签并提交。在管理端审批，再刷新画像宽表。
2. 在学科竞赛中忽略第 1 项、收藏第 2 项，点击“重算推荐”。初始权重下这两项会交换排名。打开目标详情记录点击，展示列表记录曝光。管理员可改权重并比较重算前后的全班当期均分。
3. 在“隐私授权”设置全体导师的课程成绩为隐藏，到导师端查看生效级别，再查管理端的访问日志。指定导师优先，其次为仅管理员（对导师强制隐藏）、全体导师、默认规则。选择“未启用”停用当前范围的覆盖策略。
4. 建模工作台支持滚轮缩放、拖拽、按业务域过滤和字段搜索。点节点可查完整 DDL。CDM、PDM 下载的是排版好的报告图，LDM 由浏览器导出。视图旁的 6 个性能索引与 7 个辅助索引分列。

演示库为进程内 SQLite，重启会复位。它读取 03 的初始化段，保留两张待审单，预生成全班两期快照和当期推荐。首次春季快照按截至春季的成绩、获奖、科研记录重建，标签缺少所属学期，两期共用初始标签。其后两种模式的“生成学期快照”都依照原过程，把调用时的累计画像写到指定学期，重跑将覆盖该期快照。连续对两个学期执行可能得到相同分数。

## PostgreSQL 18

已有初始化完成的数据库可直接点击顶部模式徽章，输入主机、端口、库名、用户名和密码。连接参数只驻留当前服务内存，不落盘。切换对当前进程的所有页面生效，其他标签页请刷新。也支持读取自行管理的 `app/.env`，字段见 `.env.example`。未配置或启动连接失败时进入演示模式。运行中实库失联会返回错误，可手动切回演示模式。切换不会复制两库数据。请勿提交真实密码。

以下仅适用于**新建的空实验库**。01 含 DROP CASCADE，会清除同名对象。已存在的库请跳过建库和重建步骤。命令从实验四根目录运行，使用交互式密码提示。

```powershell
$psql = 'D:\PostgreSQL\bin\psql.exe'
& $psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -c "CREATE DATABASE ieee_profile_rec ENCODING 'UTF8';"
& $psql -h 127.0.0.1 -U postgres -d ieee_profile_rec -v ON_ERROR_STOP=1 -f .\database_design\01_schema_pgsql.sql
& $psql -h 127.0.0.1 -U postgres -d ieee_profile_rec -v ON_ERROR_STOP=1 -f .\database_design\02_objects_pgsql.sql
.\app\.venv\Scripts\python.exe .\app\seed_pg.py
```

**关于 03 的兼容性**　PostgreSQL 18.6 会对验证段 (d)、(e)、(f) 的 CALL 子查询参数返回 `0A000 cannot use subquery in CALL argument`。请在空表中选用以下一种方式，避免重复插入。两种方式都直接读取原文件，不改动源 SQL 或数据库对象。

- 默认的 `seed_pg.py` 只载入初始化段，保留两个待审申请，调用原过程生成两期累计快照和全班当期推荐。
- 如需执行 03 的完整七组验证，最后一行改为 `.\app\.venv\Scripts\python.exe .\app\seed_pg.py --verify`。工具在同一事务先求出 CALL 中的整数 ID，再调用原过程，并打印分组查询行数。此路径会审批一张申请、生成陆明远的推荐、写入示例反馈与访问日志并隐藏 GPA，对应原验证脚本的最终状态。

## 构建与验收

```powershell
Push-Location .\app\frontend
npm.cmd ci --no-audit --no-fund --maxsockets=4
npm.cmd run build
Pop-Location
$py = '.\app\.venv\Scripts\python.exe'
& $py -m pip install -r .\app\requirements-test.txt
& $py .\database_design\powerdesigner\build_scripts.py --check
& $py .\database_design\diagrams\generate_diagrams.py
& $py .\app\tests\smoke.py --browser
& $py .\app\tests\postgres_smoke.py
```

去掉 `--check` 可重建 ASCII VBS。图纸脚本加 `--check` 只验收已有文件。浏览器测试和图纸生成使用本机 Microsoft Edge。最后一项为 Windows 隔离测试，使用 `D:\PostgreSQL\bin`（可通过 IEEE_PG_BIN 指定），临时创建专用集群、随机端口与一次性账号，密码经内存管道传输，测试完毕关闭并清理。该测试包含原 03 兼容性复现、七组验证、72 条推荐对照和实库 API 冒烟。所有测试均跳过用户的 .env。

