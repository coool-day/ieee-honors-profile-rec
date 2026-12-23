# 选题 12 验收记录

2026-12-18 于 Windows 本机串行运行，下列命令均以 0 退出。复现命令见 [运行指南](README.md)。PowerDesigner 只进行了静态检查，尚未在 GUI 内执行建模或反向工程。

schema 数组依次统计物理表、CDM 核心实体、关联、物化视图、常规视图、独立性能索引、触发器组、业务例程和外键。

隔离实库测试先在可回滚事务中复现原 03 的 CALL 参数错误，再通过 seed_pg.py 兼容执行全部验证段，最后重新初始化空实验库进行逐条对照和 API 测试。源文件哈希与开始前一致。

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
01_cdm_er_diagram SVG + PNG 4608x2772 variance=3504.94 PASS
02_pdm_26tables_diagram SVG + PNG 5472x4320 variance=3500.88 PASS
03_system_db_architecture SVG + PNG 3330x1905 variance=6657.02 PASS
```

## 前端生产构建

```text
src/main.tsx 102ms

> build
> tsc --noEmit && node build.mjs

vite v7.3.8 building client environment for production...
transforming...
✓ 2331 modules transformed.
rendering chunks...
computing gzip size...
dist/index.html                   0.44 kB │ gzip:   0.33 kB
dist/assets/index-Cz-Yrl5S.css   22.91 kB │ gzip:   6.38 kB
dist/assets/index-SLV0pYSS.js   820.45 kB │ gzip: 275.58 kB
✓ built in 6.51s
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
STOP 28678 listening=False
```

## 隔离 PostgreSQL 18 与兼容性验证

```text
PG 180006
03 unchanged: 0A000 cannot use subquery in CALL argument
03 (a) rows=[6]
03 (b) rows=[1]
03 (c) rows=[16, 6]
03 (d) rows=[8]
03 (e) rows=[12]
03 (f) rows=[3]
03 (g) rows=[1, 1, 1, 3]
72/72 demo and PostgreSQL scores, targets and ranks match
postgres GET / 200 HTML | schema [26, 19, 7, 1, 3, 6, 3, 4, 47]
radar {'course': 94.14, 'skill': 88.0, 'competition': 88.0, 'research': 86.0} snapshots=2
PENDING -> APPROVED verified=True | REJECTED | repeat=409 | refresh=6
DISMISS/FAVORITE ranks 1,2 -> 2,1 | scores 86.39 89.07
COURSE_GRADES=HIDDEN visible_gpa=[已隐藏] log +1 | priority PASS
snapshots=6 | weight recompute=24 PASS
postgres -> demo PASS
STOP 13631 listening=False
PG STOP 13612 listening=False
```

## 原 SQL 的 SHA-256

```text
01_schema_pgsql.sql  00C787A4A08F72E3F7E867ADF687C120CB10CF8443D1F8100C6537317B137218
02_objects_pgsql.sql  47224EE72DCCCC0812183199BAEBA23F933921308975C3A12324B279C0CDE31A
03_seed_and_verify_pgsql.sql  F285E88570579878D9ECE97635E74CAE87DD788D4EE68DA4041ADC70D80A59EF
```

