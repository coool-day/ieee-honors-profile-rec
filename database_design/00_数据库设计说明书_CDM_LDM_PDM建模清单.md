# 选题 12：IEEE 荣誉班学生画像与科研推荐系统 — 数据库设计说明书与 PowerDesigner 建模清单

> **目标数据库**：PostgreSQL 18  
> **建模工具**：SAP PowerDesigner 16.7  
> **交付文件目录**：`database_design/`  
> - [01_schema_pgsql.sql](01_schema_pgsql.sql)（26 张 3NF 规范化核心表与约束）  
> - [02_objects_pgsql.sql](02_objects_pgsql.sql)（物化视图、常规视图、非 PK/FK 索引、触发器、存储过程与隐私函数）  
> - [03_seed_and_verify_pgsql.sql](03_seed_and_verify_pgsql.sql)（IEEE 荣誉班测试数据与 7 项核心功能自动验收脚本）

---

## 0. 重要课程对齐提醒（PostgreSQL 18 vs 实验指导书 MySQL 说明）

1. 通用实验指导书 `Lab 04, Database Design Lab Guide (English).docx` 模板中要求 `Use MySQL as the database`；
2. 但 IEEE 特色班选题库 `数据库课程设计选题库_中文.pdf` 的 **选题 12** 明确将 **“画像宽表/物化视图”** 作为核心功能 01 与核心建模点。MySQL 8.0 并不原生支持 `CREATE MATERIALIZED VIEW`（仅支持普通视图或手工维护表），而 **PostgreSQL 原生支持物化视图（`MATERIALIZED VIEW`）、递归 CTE、窗口函数、`JSONB`、部分唯一索引**；
3. **建议**：在开始向老师汇报选题或提交中期文档前，**向任课老师/助教确认“因选题 12 原生要求物化视图，底层采用 PostgreSQL 18”**（同时 PowerDesigner 16.7 本身支持 PostgreSQL DBMS，完全兼容课程要求的 `CDM → LDM → PDM → SQL` 全流程）。

---

## 1. SAP PowerDesigner 16.7 建模设置与操作流程

### 1.1 必改的 3 个 PowerDesigner 全局/模型选项（严格对齐实验指导书 4.1 节）

进入 PowerDesigner 新建 **Conceptual Data Model (CDM)** 后，先执行以下三步，可避免后续 90% 的报错：

1. **开启 E/R+Merise 记法**（支持带属性的多对多 `Association` 与 `Association Link`）：  
   `Tools → Model Options → Model Settings → Notation` 选择 **`E/R+Merise`**。
2. **关闭 Name 与 Code 自动同步**（方便中文写 Name、规范英文 `snake_case` 写 Code）：  
   `Tools → General Options → Dialog` 取消勾选 **`Name to Code mirroring`**。
3. **关闭 Data Item 全局唯一编码**（避免不同实体都叫 `created_at` 或 `updated_at` 时互相覆盖类型）：  
   `Tools → Model Options → Data Item` 取消勾选 **`Unique code`**。

### 1.2 从 CDM 到 SQL 的标准操作链

1. **画 CDM**：按照第 2 节蓝图建立 **19 个实体 + 7 个多对多 Association（带属性联系） + 普通 1:1 / 1:N / 自关联联系**；完成后执行 `Tools → Check Model` 确保 0 Error。
2. **CDM → LDM**：`Tools → Generate Logical Data Model...`，若默认显示 Barker 记法，可在 `Model Options` 切换为 `Entity/Relationship`，检查各表外键名称与冗余列，执行 `Check Model`。
3. **LDM → PDM**：`Tools → Generate Physical Data Model...`，`DBMS` 选择 **`PostgreSQL 9.x / PostgreSQL`**（PowerDesigner 16.7 若无 18 选项，选最高版本 PostgreSQL 即可，生成的标准 DDL 与 PG 18 兼容）。
4. **PDM 补齐高级对象**：
   - 在 PDM 中按实验指导书 4.4 节补充至少 1 个视图（如 `v_tag_hierarchy`）、1 个非主外键索引（如 `idx_student_grade_major`）、1 个触发器（如 `trg_course_record_sync_gpa`）、1 个存储过程/函数（如 `sp_refresh_profile_wide`）；
   - 更复杂的物化视图、部分唯一索引、推荐存储过程与隐私脱敏函数建议以 `02_objects_pgsql.sql` 为准直接落地到 PostgreSQL 18（PowerDesigner 对 PG 物化视图与部分唯一索引语法支持较弱，在实验报告中可说明“基础模型由 PDM 导出，PG 高级特性由独立对象脚本补充”）。
5. **常见问题排查**：
   - **M:N 联系生成 PDM 时报外键重名**：展开 PDM 中生成的关联表 `References`，将两条同名约束改为 `fk_<表>_<目标1>`、`fk_<表>_<目标2>`。
   - **主键兼外键导致重复索引**：在表属性 `Indexes` 页删掉与主键重复的外键索引即可。
   - **快捷核对技巧**：你也可以在 PostgreSQL 中先执行 `01_schema_pgsql.sql`，然后通过 PowerDesigner 的 `File → Reverse Engineer → Database...` 逆向核对物理字段与约束是否完全一致。

---

## 2. CDM 概念模型蓝图（19 实体 + 7 带属性联系 → 自动展开为 26 物理表）

> **命名避坑**：全程避免使用 SQL 保留字（如 `user`、`role`、`rank`、`level`、`type`、`status`、`order`、`group`），统一采用语义明确的 `user_role`、`account_status`、`tag_level`、`rec_rank`、`output_type` 等命名。

### 2.1 CDM 核心实体清单（19 个实体）

| 序号 | 实体中文名 (Name) | 实体代码 (Code) | 主标识符 `#` (Primary Identifier) | 关键必填属性 `M` |
| :-: | :--- | :--- | :--- | :--- |
| E01 | 系统用户 | `sys_user` | `user_id` | `username`, `password_hash`, `user_role`, `email`, `account_status` |
| E02 | 学期 | `academic_term` | `term_id` | `term_code`, `term_name`, `start_date`, `end_date`, `is_current` |
| E03 | 学业管理员 | `academic_admin` | `admin_id` | `staff_no`, `full_name`, `office_name` |
| E04 | 荣誉班学生 | `student` | `student_id` | `student_no`, `full_name`, `grade_year`, `major_track`, `cumulative_gpa`, `total_credits` |
| E05 | 教师导师 | `mentor` | `mentor_id` | `staff_no`, `full_name`, `title`, `department`, `max_mentee_quota`, `is_accepting` |
| E06 | 课程 | `course` | `course_id` | `course_code`, `course_name`, `course_category`, `credits`, `department` |
| E07 | 学科竞赛 | `competition` | `competition_id` | `comp_code`, `comp_name`, `comp_tier`, `organizer`, `comp_status` |
| E08 | 科研课题 | `research_project` | `project_id` | `project_code`, `project_title`, `project_level`, `required_gpa`, `project_status` |
| E09 | 学生科研成果 | `student_research_output` | `output_id` | `output_type`, `output_title`, `author_order`, `quality_score` |
| E10 | 标签维度分类 | `tag_category` | `category_id` | `category_code`, `category_name`, `base_weight` |
| E11 | 标签定义 | `tag_definition` | `tag_id` | `tag_code`, `tag_name`, `tag_level`, `is_active` |
| E12 | 标签申报审核单 | `tag_audit_request` | `audit_id` | `claimed_score`, `evidence_desc`, `audit_status`, `submitted_at` |
| E13 | 画像学期快照 | `profile_snapshot` | `snapshot_id` | `gpa_at_snapshot`, `total_credits_at_snapshot`, `composite_score`, `top_tags_json` |
| E14 | 推荐权重配置 | `rec_weight_config` | `config_id` | `config_name`, `target_type`, `w_tag_match`, `w_academic_gpa`, `w_competition`, `w_research` |
| E15 | 推荐结果 | `rec_result` | `rec_id` | `target_type`, `total_score`, `rec_rank`, `score_breakdown`, `explain_reason` |
| E16 | 推荐反馈日志 | `rec_feedback_log` | `feedback_id` | `action_type`, `created_at` |
| E17 | 隐私权限域 | `privacy_scope` | `scope_id` | `scope_code`, `scope_name`, `default_level` |
| E18 | 学生隐私授权 | `student_privacy_grant` | `grant_id` | `grantee_type`, `visibility_level`, `is_active` |
| E19 | 画像访问日志 | `profile_access_log` | `access_log_id` | `accessed_scopes`, `effective_visibility`, `accessed_at` |

### 2.2 CDM 关系（Relationship）与带属性关联（Association）清单

#### A. 带属性的多对多 Association（在 LDM/PDM 中自动拆出 7 张物理关联表）

> 在 PowerDesigner CDM 中使用工具栏 **`Association`** + **`Association Link`** 绘制以下 7 个关联，转为 LDM/PDM 时会自动生成对应物理表：

| 关联中文名 | 物理表 Code | 参与实体与基数 | 关联自身属性（Attributes） |
| :--- | :--- | :--- | :--- |
| 选课成绩记录 | `student_course_record` | `student (0,n)` — `course (0,n)` — `academic_term (0,n)` | `record_id (#)`, `numeric_score`, `grade_point`, `is_passed` |
| 竞赛获奖记录 | `student_competition_award` | `student (0,n)` — `competition (0,n)` — `academic_term (0,n)` | `award_id (#)`, `award_tier`, `team_role`, `award_score`, `award_date`, `cert_url` |
| 学生持有标签 | `student_tag` | `student (0,n)` — `tag_definition (0,n)` | `student_tag_id (#)`, `source_type`, `proficiency_score`, `is_verified`, `verified_at`, `updated_at` |
| 导师研究标签 | `mentor_tag` | `mentor (0,n)` — `tag_definition (0,n)` | `tag_weight` |
| 课题技能标签 | `project_tag` | `research_project (0,n)` — `tag_definition (0,n)` | `tag_weight`, `is_mandatory` |
| 竞赛能力标签 | `competition_tag` | `competition (0,n)` — `tag_definition (0,n)` | `tag_weight` |
| 快照维度明细 | `profile_snapshot_dim` | `profile_snapshot (1,n)` — `tag_category (0,n)` | `snapshot_dim_id (#)`, `dim_score`, `grade_rank` |

*(注：若 PowerDesigner 三元 Association 转换不符合习惯，也可将 `student_course_record`、`student_competition_award` 直接在 CDM 中建为独立实体，通过两条 `1:N` 联系分别连接 `student`、`course/competition` 和 `academic_term`，语义完全等价且更易控制唯一约束！)*

#### B. 普通 1:1 与 1:N 联系清单

| 联系名称 | 实体 1 → 实体 2 | 基数（1→2 / 2→1） | 关键说明（Dominant Role / 外键落表） |
| :--- | :--- | :---: | :--- |
| 账号-管理员 | `sys_user` — `academic_admin` | `1:1` (`0,1` / `1,1`) | **`Dominant role` 选 `sys_user -> academic_admin`**，外键 `user_id` 落在 `academic_admin` |
| 账号-学生 | `sys_user` — `student` | `1:1` (`0,1` / `1,1`) | **`Dominant role` 选 `sys_user -> student`**，外键 `user_id` 落在 `student` |
| 账号-导师 | `sys_user` — `mentor` | `1:1` (`0,1` / `1,1`) | **`Dominant role` 选 `sys_user -> mentor`**，外键 `user_id` 落在 `mentor` |
| 导师负责课题 | `mentor` — `research_project` | `1:N` (`0,n` / `1,1`) | 外键 `mentor_id` 落在 `research_project` |
| 学生科研产出 | `student` — `student_research_output` | `1:N` (`0,n` / `1,1`) | 外键 `student_id` 落在 `student_research_output` |
| 课题产出关联 | `research_project` — `student_research_output` | `1:N` (`0,n` / `0,1`) | 允许独立科研产出不挂课题，外键 `project_id` 可空 |
| 学期产出归档 | `academic_term` — `student_research_output` | `1:N` (`0,n` / `1,1`) | 外键 `term_id` 落在 `student_research_output` |
| 导师核验产出 | `mentor` — `student_research_output` | `1:N` (`0,n` / `0,1`) | 外键 `verified_by` 落在 `student_research_output` |
| 管理员核验获奖 | `academic_admin` — `student_competition_award` | `1:N` (`0,n` / `0,1`) | 外键 `verified_by` 落在 `student_competition_award` |
| 分类包含标签 | `tag_category` — `tag_definition` | `1:N` (`0,n` / `1,1`) | 外键 `category_id` 落在 `tag_definition` |
| **标签自关联树** | `tag_definition` — `tag_definition` | `1:N` (`0,n` / `0,1`) | 自关联，外键 `parent_tag_id` 指向父标签 |
| 管理员建标签 | `academic_admin` — `tag_definition` | `1:N` (`0,n` / `0,1`) | 外键 `created_by` 落在 `tag_definition` |
| 学生发起申报 | `student` — `tag_audit_request` | `1:N` (`0,n` / `1,1`) | 外键 `student_id` 落在 `tag_audit_request` |
| 申报目标标签 | `tag_definition` — `tag_audit_request` | `1:N` (`0,n` / `1,1`) | 外键 `tag_id` 落在 `tag_audit_request` |
| 审核人处理申报 | `sys_user` — `tag_audit_request` | `1:N` (`0,n` / `0,1`) | 管理员或导师均可审核，外键 `reviewer_user_id` |
| 学生学期快照 | `student` — `profile_snapshot` | `1:N` (`0,n` / `1,1`) | 外键 `student_id` 落在 `profile_snapshot` |
| 快照所属学期 | `academic_term` — `profile_snapshot` | `1:N` (`0,n` / `1,1`) | 外键 `term_id` 落在 `profile_snapshot` |
| 管理员维护权重 | `academic_admin` — `rec_weight_config` | `1:N` (`0,n` / `0,1`) | 外键 `updated_by` 落在 `rec_weight_config` |
| 学生接收推荐 | `student` — `rec_result` | `1:N` (`0,n` / `1,1`) | 外键 `student_id` 落在 `rec_result` |
| 推荐所属学期 | `academic_term` — `rec_result` | `1:N` (`0,n` / `1,1`) | 外键 `term_id` 落在 `rec_result` |
| 推荐采用配置 | `rec_weight_config` — `rec_result` | `1:N` (`0,n` / `1,1`) | 外键 `config_id` 落在 `rec_result` |
| **推荐目标（排他弧）** | `mentor` / `research_project` / `competition` — `rec_result` | 三条 `1:N` (`0,n` / `0,1`) | `rec_result` 中 `target_mentor_id`、`target_project_id`、`target_competition_id` **有且仅有一个非空** |
| 推荐产生反馈 | `rec_result` — `rec_feedback_log` | `1:N` (`0,n` / `1,1`) | 外键 `rec_id` 落在 `rec_feedback_log` |
| 学生提交反馈 | `student` — `rec_feedback_log` | `1:N` (`0,n` / `1,1`) | 外键 `student_id` 落在 `rec_feedback_log` |
| 学生配置隐私 | `student` — `student_privacy_grant` | `1:N` (`0,n` / `1,1`) | 外键 `student_id` 落在 `student_privacy_grant` |
| 隐私域被授权 | `privacy_scope` — `student_privacy_grant` | `1:N` (`0,n` / `1,1`) | 外键 `scope_id` 落在 `student_privacy_grant` |
| 定向导师授权 | `mentor` — `student_privacy_grant` | `1:N` (`0,n` / `0,1`) | 当 `grantee_type='SPECIFIC_MENTOR'` 时非空 |
| 访问者审计 | `sys_user` — `profile_access_log` | `1:N` (`0,n` / `1,1`) | 外键 `viewer_user_id` 落在 `profile_access_log` |
| 被访问学生审计 | `student` — `profile_access_log` | `1:N` (`0,n` / `1,1`) | 外键 `student_id` 落在 `profile_access_log` |

---

## 3. PDM 26 张物理表数据字典总览

| 域 | 编号 | 物理表名 | 中文名称 | 主键 (PK) | 核心外键 (FK) | 关键约束与说明 |
| :--- | :---: | :--- | :--- | :--- | :--- | :--- |
| **用户与学期** | 01 | `sys_user` | 系统统一账号表 | `user_id` | — | `username`、`email` 唯一；`user_role` 限三类角色 |
| | 02 | `academic_term` | 学期字典表 | `term_id` | — | `term_code` 唯一；`end_date > start_date` |
| | 03 | `academic_admin` | 学业中心管理员表 | `admin_id` | `user_id` | `user_id`、`staff_no` 唯一（1:1 扩展） |
| | 04 | `student` | IEEE 荣誉班学生表 | `student_id` | `user_id` | `cumulative_gpa` / `total_credits` 由成绩触发器同步 |
| | 05 | `mentor` | 教师/导师表 | `mentor_id` | `user_id` | `current_mentee_count <= max_mentee_quota` |
| **四维事实** | 06 | `course` | 课程目录表 | `course_id` | — | `course_code` 唯一；`credits > 0` |
| | 07 | `student_course_record` | 学生课程成绩表 | `record_id` | `student_id`, `course_id`, `term_id` | `UNIQUE(student_id, course_id, term_id)` |
| | 08 | `competition` | 学科竞赛表 | `competition_id` | — | `comp_code` 唯一；`comp_tier` 分四级 |
| | 09 | `student_competition_award` | 学生竞赛获奖表 | `award_id` | `student_id`, `competition_id`, `term_id`, `verified_by` | `UNIQUE(student_id, competition_id, term_id)` |
| | 10 | `research_project` | 科研课题表 | `project_id` | `mentor_id` | `project_code` 唯一；`required_gpa` 约束 |
| | 11 | `student_research_output` | 学生科研产出表 | `output_id` | `student_id`, `project_id`, `term_id`, `verified_by` | `author_order >= 1`，支持论文/专利/开源等 |
| **标签与审核** | 12 | `tag_category` | 标签维度分类表 | `category_id` | — | `COURSE / SKILL / COMPETITION / RESEARCH` |
| | 13 | `tag_definition` | 标签定义树表 | `tag_id` | `category_id`, `parent_tag_id`, `created_by` | 自关联禁止 `parent_tag_id = tag_id` |
| | 14 | `student_tag` | 学生持有标签表 | `student_tag_id` | `student_id`, `tag_id` | `UNIQUE(student_id, tag_id)`，记录来源与认证 |
| | 15 | `tag_audit_request` | 标签申报审核单表 | `audit_id` | `student_id`, `tag_id`, `reviewer_user_id` | 状态机约束 + 审核通过自动写 `student_tag` |
| | 16 | `mentor_tag` | 导师方向标签表 | `(mentor_id, tag_id)` | `mentor_id`, `tag_id` | 复合主键，`tag_weight` 权重 `0.10..5.00` |
| | 17 | `project_tag` | 课题需求标签表 | `(project_id, tag_id)` | `project_id`, `tag_id` | 复合主键，含 `is_mandatory` |
| | 18 | `competition_tag` | 竞赛能力标签表 | `(competition_id, tag_id)` | `competition_id`, `tag_id` | 复合主键 |
| **画像快照** | 19 | `profile_snapshot` | 画像学期快照主表 | `snapshot_id` | `student_id`, `term_id` | `UNIQUE(student_id, term_id)`，含 `top_tags_json` |
| | 20 | `profile_snapshot_dim` | 快照四维明细表 | `snapshot_dim_id` | `snapshot_id`, `category_id` | `UNIQUE(snapshot_id, category_id)`，含 `grade_rank` |
| **推荐与反馈** | 21 | `rec_weight_config` | 推荐权重配置表 | `config_id` | `updated_by` | 权重非负且核心权重和 `> 0` |
| | 22 | `rec_result` | 推荐结果表 | `rec_id` | `student_id`, `term_id`, `config_id`, `target_*_id` | **排他弧 CHECK** + 3 个部分唯一索引支持 UPSERT |
| | 23 | `rec_feedback_log` | 推荐反馈日志表 | `feedback_id` | `rec_id`, `student_id` | 记录曝光/点击/收藏/投递/忽略 |
| **隐私与审计** | 24 | `privacy_scope` | 隐私数据域字典表 | `scope_id` | — | 定义 6 个隐私数据域与默认可见度 |
| | 25 | `student_privacy_grant` | 学生隐私授权表 | `grant_id` | `student_id`, `scope_id`, `grantee_mentor_id` | 2 个部分唯一索引处理 `NULL` 导师去重 |
| | 26 | `profile_access_log` | 画像访问审计日志表 | `access_log_id` | `viewer_user_id`, `student_id` | 每次导师调阅画像自动留痕 |

---

## 4. 架构设计亮点（可直接写入实验四报告）

1. **OLTP 3NF 规范化与 OLAP 物化宽表分层**：底层 26 张表全部消除传递依赖与多值冗余，保证写入一致性；上层通过物化视图 `mv_student_profile_wide` 将四维成绩/技能/竞赛/科研聚合成单行画像宽表，配合 GIN 索引与 `CONCURRENTLY` 刷新机制，既符合规范化理论又保障高并发读取性能。
2. **排他弧（Exclusive Arc）替代无外键多态关联**：传统推荐表常直接写 `(target_type, target_id)` 而放弃外键；本设计在 `rec_result` 上拆分为 `target_mentor_id / target_project_id / target_competition_id` 三个严格外键列，通过 `CHECK` 约束保证互斥唯一，并配合**部分唯一索引**实现重跑推荐时原地更新而不破坏历史 `rec_feedback_log` 外键引用。
3. **父子标签递归扩展与可解释推荐打分**：通过递归 CTE 视图 `v_tag_hierarchy` 展开多级标签路径，存储过程 `sp_generate_recommendations` 支持“精确命中 100% + 父子泛化命中 60%”的软匹配，并将各维度得分拆解写入 `score_breakdown (JSONB)` 与 `explain_reason` 文本，同时结合 `rec_feedback_log` 形成“推荐→反馈→再排序”闭环。
4. **数据库层细粒度隐私脱敏与审计留痕**：函数 `fn_get_mentor_visible_profile` 按 `指定导师授权 > ADMIN_ONLY > 全体导师授权 > 默认策略` 的优先级解析 6 个隐私域，在 SQL 层直接返回明文/脱敏/隐藏字段并同步写入 `profile_access_log`，即使绕过后端接口直连数据库查询视图 `v_mentor_student_public_card` 也不会泄露敏感信息。

---

## 5. 数据库高级对象清单（详见 `02_objects_pgsql.sql`）

- **物化视图（1 个）**：`mv_student_profile_wide`（含唯一索引 `uidx_mv_student_profile_wide_student_id` 与 GIN 索引 `idx_mv_profile_top_tags_gin`）
- **常规视图（3 个）**：`v_tag_hierarchy`（递归标签树）、`v_rec_performance_summary`（推荐转化漏斗）、`v_mentor_student_public_card`（导师视角脱敏画像卡片）
- **非主外键索引（6 个）**：`idx_student_grade_major`、`idx_tag_def_cat_parent`、`idx_tag_audit_pending`、`idx_rec_result_student_rank`、`idx_rec_feedback_result_action`、`idx_profile_access_student_time`
- **触发器（3 组）**：
  - `trg_*_updated_at`（自动维护时间戳）
  - `trg_course_record_sync_gpa`（成绩增删改自动重算学生加权 GPA 与学分）
  - `trg_tag_audit_before_update` + `trg_tag_audit_after_update`（审核状态机校验 + 审批通过自动认证写入 `student_tag`）
- **存储过程与函数（4 个）**：
  - `sp_refresh_profile_wide()`
  - `sp_create_term_snapshots(p_term_id)`
  - `sp_generate_recommendations(p_student_id, p_term_id, p_config_id)`
  - `fn_get_mentor_visible_profile(p_mentor_id, p_student_id, p_purpose)`

---

## 6. 本地 PostgreSQL 18 一键建库与运行验证指南

> ⚠️ **仅对新建的空实验库执行以下命令**：`01_schema_pgsql.sql` 包含 `DROP ... CASCADE`，会清空同名对象。以下命令默认在仓库根目录运行，请将 PostgreSQL 18 的 `bin` 目录加入 PATH 或设置 `IEEE_PG_BIN`（执行时会交互提示输入 `postgres` 密码）。

```powershell
$psql = if ($env:IEEE_PG_BIN) { Join-Path $env:IEEE_PG_BIN 'psql.exe' } else { 'psql.exe' }

# 1. 创建课程设计专用数据库（UTF8 编码）
& $psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -c "CREATE DATABASE ieee_profile_rec ENCODING 'UTF8';"

# 2. 按顺序导入表结构与高级对象
& $psql -h 127.0.0.1 -U postgres -d ieee_profile_rec -v ON_ERROR_STOP=1 -f .\database_design\01_schema_pgsql.sql
& $psql -h 127.0.0.1 -U postgres -d ieee_profile_rec -v ON_ERROR_STOP=1 -f .\database_design\02_objects_pgsql.sql

# 3. 导入测试数据（推荐：兼容 PostgreSQL 18.6 对 CALL 子查询参数的限制）
.\app\.venv\Scripts\python.exe .\app\seed_pg.py
```

> **PostgreSQL 18.6 兼容性说明**：原脚本 `03_seed_and_verify_pgsql.sql` 验证段 `(d)/(e)/(f)` 中直接把标量子查询放进 `CALL` 参数（如 `CALL sp_create_term_snapshots((SELECT ...))`），在 PostgreSQL 18.6 下会触发 `0A000 cannot use subquery in CALL argument`。为保持三份原始 SQL 不变，请使用 [seed_pg.py](../app/seed_pg.py)：
> - **初始化演示库**（保留 2 张待审申请并生成两期快照与全班当期推荐）：`.\app\.venv\Scripts\python.exe .\app\seed_pg.py`
> - **执行完整 7 组验证**（先求值整数 ID 再调用过程并打印验证结果，与上面命令二选一避免重复插入）：`.\app\.venv\Scripts\python.exe .\app\seed_pg.py --verify`
