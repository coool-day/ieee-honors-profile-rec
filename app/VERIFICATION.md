# 选题 12 验收记录

2026-12-24 在 Windows 本机复验标准构建、静态构建和四套测试，均以 0 退出。复现命令见 [运行指南](README.md)。PowerDesigner 只进行了静态检查，尚未在 GUI 内执行建模或反向工程。

schema 数组依次统计物理表、CDM 核心实体、关联、物化视图、常规视图、独立性能索引、触发器组、业务例程和外键。

隔离实库测试先在可回滚事务中复现原 03 的 CALL 参数错误，再通过 seed_pg.py 兼容执行全部验证段，最后重新初始化空实验库进行逐条对照和 API 测试。01 保持原样，更新后的 02 和 03 哈希见文末。

## 环境与静态检查

```text
Python 3.14.5
pip 26.1.1 from <repo>\app\.venv\Lib\site-packages\pip (python 3.14)
No broken requirements found.
All checks passed!
build_ieee_topic12_cdm.vbs ASCII PASS {'Sub': 3, 'Function': 2, 'If': 9}
19 entities + 7 associations, 47 relationships PASS
reverse_sql_to_pdm.vbs ASCII PASS {'Sub': 0, 'Function': 2, 'If': 10}
```

## 图纸生成与渲染检查

```text
01_cdm_er_diagram SVG + PNG 4608x2772 variance=3506.11 PASS
02_pdm_26tables_diagram SVG + PNG 5472x4320 variance=3500.88 PASS
03_system_db_architecture SVG + PNG 3330x1905 variance=6657.02 PASS
```

## 前端生产构建

```text
> build
> tsc --noEmit && node build.mjs

vite v7.3.8 building client environment for production...
transforming...
✓ 2332 modules transformed.
rendering chunks...
computing gzip size...
dist/index.html                   0.47 kB │ gzip:   0.35 kB
dist/assets/index-BIHFJr5X.css   19.77 kB │ gzip:   5.90 kB
dist/assets/index-wy0GtGvb.js   824.77 kB │ gzip: 277.41 kB
✓ built in 8.48s
dist/index.html PASS
```

## SQLite、API 与 Edge

```text
SQLite GPA/credits INSERT UPDATE DELETE PASS
demo GET / 200 HTML | schema [26, 19, 7, 1, 3, 6, 3, 4, 47]
radar {'course': 94.14, 'skill': 88.0, 'competition': 88.0, 'research': 86.0} snapshots=2
PENDING -> APPROVED verified=True | REJECTED | repeat=409 | refresh=6
DISMISS/FAVORITE ranks 1,2 -> 2,1 | scores 86.39 89.07
COURSE_GRADES=HIDDEN visible_gpa=[已隐藏] log +1 | priority PASS
snapshots=6 | weight recompute=24 PASS
Edge desktop + mobile | student / mentor / admin / CDM LDM PDM PASS
STOP 34821 listening=False
```

## 隔离 PostgreSQL 18 与兼容性验证

```text
PG 180006
03 unchanged: 0A000 cannot use subquery in CALL argument
03 (a) rows=[6]
03 (b) rows=[1]
03 (c) rows=[19, 6]
03 (d) rows=[8]
03 (e) rows=[12]
03 (f) rows=[3]
03 (g) rows=[1, 1, 1, 3]
12/12 snapshots match
72/72 demo and PostgreSQL scores, targets and ranks match
postgres GET / 200 HTML | schema [26, 19, 7, 1, 3, 6, 3, 4, 47]
radar {'course': 94.14, 'skill': 88.0, 'competition': 88.0, 'research': 86.0} snapshots=2
PENDING -> APPROVED verified=True | REJECTED | repeat=409 | refresh=6
DISMISS/FAVORITE ranks 1,2 -> 2,1 | scores 86.39 89.07
COURSE_GRADES=HIDDEN visible_gpa=[已隐藏] log +1 | priority PASS
snapshots=6 | weight recompute=24 PASS
postgres -> demo PASS
STOP 3599 listening=False
PG STOP 6928 listening=False
```

## 反馈、课程认证与隐私回归

- 同一组 24 条竞赛推荐，在两条推荐上产生 5 次反馈。原连接的平均分为 54.40，修复后为 50.16，与直接查询 `rec_result` 一致。重排测试中，6 次反馈对应 2 次曝光、1 次点击、1 次收藏、1 次投递、1 次忽略，平均分 50.11，点击率 50%，投递率 4.17%。
- 19 个标签覆盖课程 3、技能 5、竞赛 1、科研 10。两份课程认证已通过，保留两份待审批申请。课程标签不参与技能分回退计算。
- 陆明远春秋两期综合分为 68.10、89.34，技能分均为 88.00。六名学生的 12 份快照逐项比对 GPA、学分、综合分与四维分数和排名。
- 隐藏基础学籍后，导师列表和授权画像中的 `major_track` 均返回 `[已隐藏]`。

## 静态演示与报告插图

`export_static_snapshot.py` 导出 26 张表，JSON 往返校验通过。`static_parity.py` 的 98/98 个请求和 72/72 条推荐与 SQLite 一致。`static_smoke.py` 验证了整数排名刻度、四类标签、驳回时不提交分数、转化表列、隐私日志、26/26/27 个模型节点及导出和重置。控制台错误、页面错误、失败请求、HTTP 错误与 API 请求均为 0。

报告导出脚本校验了 11 张 PNG。图 9 与 CDM 原图逐字节一致。

## SQL 的 SHA-256

```text
01_schema_pgsql.sql  00C787A4A08F72E3F7E867ADF687C120CB10CF8443D1F8100C6537317B137218
02_objects_pgsql.sql  81DC19BEB1EEBBA37D5DD73E6D9A28D2D5195E31E5E6C3E9DD2A28C5E9FD1EE6
03_seed_and_verify_pgsql.sql  FABF5EB94A627E9BABC451448240FD9D15FC0FD400525742FC7117B416E625B1
```

