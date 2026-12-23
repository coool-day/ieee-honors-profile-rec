-- ============================================================================
-- 选题 12：IEEE 荣誉班学生画像与科研推荐系统
-- 文件：01_schema_pgsql.sql
-- 目标 DBMS：PostgreSQL 18
-- 说明：
--   1. 严格遵循第三范式（3NF），共 6 大业务域 26 张规范化物理表；
--   2. 严格使用外键、CHECK 约束、排他弧（Exclusive Arc）与部分唯一索引；
--   3. 避免 SQL/PostgreSQL/MySQL 保留字（不使用 user/role/rank/level/type/status/order/group 作为标识符）；
--   4. 本脚本幂等，可重复执行以重建表结构。
-- ============================================================================

-- 清理已有对象（按依赖倒序或 CASCADE）
DROP MATERIALIZED VIEW IF EXISTS mv_student_profile_wide CASCADE;
DROP VIEW IF EXISTS v_mentor_student_public_card CASCADE;
DROP VIEW IF EXISTS v_rec_performance_summary CASCADE;
DROP VIEW IF EXISTS v_tag_hierarchy CASCADE;

DROP TABLE IF EXISTS profile_access_log CASCADE;
DROP TABLE IF EXISTS student_privacy_grant CASCADE;
DROP TABLE IF EXISTS privacy_scope CASCADE;
DROP TABLE IF EXISTS rec_feedback_log CASCADE;
DROP TABLE IF EXISTS rec_result CASCADE;
DROP TABLE IF EXISTS rec_weight_config CASCADE;
DROP TABLE IF EXISTS profile_snapshot_dim CASCADE;
DROP TABLE IF EXISTS profile_snapshot CASCADE;
DROP TABLE IF EXISTS competition_tag CASCADE;
DROP TABLE IF EXISTS project_tag CASCADE;
DROP TABLE IF EXISTS mentor_tag CASCADE;
DROP TABLE IF EXISTS tag_audit_request CASCADE;
DROP TABLE IF EXISTS student_tag CASCADE;
DROP TABLE IF EXISTS tag_definition CASCADE;
DROP TABLE IF EXISTS tag_category CASCADE;
DROP TABLE IF EXISTS student_research_output CASCADE;
DROP TABLE IF EXISTS research_project CASCADE;
DROP TABLE IF EXISTS student_competition_award CASCADE;
DROP TABLE IF EXISTS competition CASCADE;
DROP TABLE IF EXISTS student_course_record CASCADE;
DROP TABLE IF EXISTS course CASCADE;
DROP TABLE IF EXISTS mentor CASCADE;
DROP TABLE IF EXISTS student CASCADE;
DROP TABLE IF EXISTS academic_admin CASCADE;
DROP TABLE IF EXISTS academic_term CASCADE;
DROP TABLE IF EXISTS sys_user CASCADE;

-- ============================================================================
-- 模块 1：用户与学期域（5 张表）
-- ============================================================================

-- 1. 系统统一账号表
CREATE TABLE sys_user (
    user_id        BIGSERIAL PRIMARY KEY,
    username       VARCHAR(50)  NOT NULL UNIQUE,
    password_hash  VARCHAR(255) NOT NULL,
    user_role      VARCHAR(20)  NOT NULL CHECK (user_role IN ('ADMIN', 'STUDENT', 'MENTOR')),
    email          VARCHAR(120) NOT NULL UNIQUE,
    phone          VARCHAR(30),
    account_status VARCHAR(20)  NOT NULL DEFAULT 'ACTIVE'
                   CHECK (account_status IN ('ACTIVE', 'FROZEN', 'DISABLED')),
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  sys_user IS '系统统一用户账号表（覆盖管理员、学生、教师/导师三类角色）';
COMMENT ON COLUMN sys_user.user_id IS '用户主键ID';
COMMENT ON COLUMN sys_user.username IS '登录用户名（唯一）';
COMMENT ON COLUMN sys_user.user_role IS '用户角色：ADMIN/STUDENT/MENTOR';
COMMENT ON COLUMN sys_user.account_status IS '账号状态：ACTIVE/FROZEN/DISABLED';

-- 2. 学期表
CREATE TABLE academic_term (
    term_id    SERIAL PRIMARY KEY,
    term_code  VARCHAR(20) NOT NULL UNIQUE,
    term_name  VARCHAR(60) NOT NULL,
    start_date DATE        NOT NULL,
    end_date   DATE        NOT NULL,
    is_current BOOLEAN     NOT NULL DEFAULT FALSE,
    CONSTRAINT chk_academic_term_dates CHECK (end_date > start_date)
);

COMMENT ON TABLE  academic_term IS '学期字典表（用于画像快照、推荐批次与成绩归档）';
COMMENT ON COLUMN academic_term.term_code IS '学期编码，如 2025-FALL';
COMMENT ON COLUMN academic_term.is_current IS '是否为当前活跃学期';

-- 3. 学业中心管理员表
CREATE TABLE academic_admin (
    admin_id       BIGSERIAL PRIMARY KEY,
    user_id        BIGINT       NOT NULL UNIQUE REFERENCES sys_user(user_id) ON DELETE CASCADE ON UPDATE CASCADE,
    staff_no       VARCHAR(30)  NOT NULL UNIQUE,
    full_name      VARCHAR(60)  NOT NULL,
    office_name    VARCHAR(80)  NOT NULL DEFAULT 'IEEE荣誉班学业发展中心',
    responsibility VARCHAR(120)
);

COMMENT ON TABLE  academic_admin IS '学业中心管理员档案表（第一类用户扩展表）';
COMMENT ON COLUMN academic_admin.staff_no IS '管理员职工号（唯一）';

-- 4. IEEE 荣誉班学生表
CREATE TABLE student (
    student_id     BIGSERIAL PRIMARY KEY,
    user_id        BIGINT        NOT NULL UNIQUE REFERENCES sys_user(user_id) ON DELETE CASCADE ON UPDATE CASCADE,
    student_no     VARCHAR(30)   NOT NULL UNIQUE,
    full_name      VARCHAR(60)   NOT NULL,
    grade_year     SMALLINT      NOT NULL CHECK (grade_year BETWEEN 2020 AND 2035),
    major_track    VARCHAR(60)   NOT NULL,
    class_name     VARCHAR(60)   NOT NULL DEFAULT 'IEEE荣誉班',
    cumulative_gpa NUMERIC(4,2)  NOT NULL DEFAULT 0.00 CHECK (cumulative_gpa BETWEEN 0.00 AND 5.00),
    total_credits  NUMERIC(5,1)  NOT NULL DEFAULT 0.0 CHECK (total_credits >= 0.0),
    bio            TEXT,
    created_at     TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  student IS 'IEEE荣誉班学生档案表（第二类用户扩展表）';
COMMENT ON COLUMN student.student_no IS '学号（唯一）';
COMMENT ON COLUMN student.cumulative_gpa IS '累计加权GPA（由成绩触发器自动同步）';
COMMENT ON COLUMN student.total_credits IS '累计已通过学分（由成绩触发器自动同步）';

-- 5. 教师/导师表
CREATE TABLE mentor (
    mentor_id            BIGSERIAL PRIMARY KEY,
    user_id              BIGINT       NOT NULL UNIQUE REFERENCES sys_user(user_id) ON DELETE CASCADE ON UPDATE CASCADE,
    staff_no             VARCHAR(30)  NOT NULL UNIQUE,
    full_name            VARCHAR(60)  NOT NULL,
    title                VARCHAR(40)  NOT NULL,
    department           VARCHAR(80)  NOT NULL,
    lab_name             VARCHAR(100),
    research_summary     TEXT,
    max_mentee_quota     SMALLINT     NOT NULL DEFAULT 5 CHECK (max_mentee_quota >= 0),
    current_mentee_count SMALLINT     NOT NULL DEFAULT 0,
    is_accepting         BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at           TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_mentor_quota CHECK (current_mentee_count >= 0 AND current_mentee_count <= max_mentee_quota)
);

COMMENT ON TABLE  mentor IS '教师与科研导师档案表（第三类用户扩展表）';
COMMENT ON COLUMN mentor.max_mentee_quota IS '最大可指导学生名额';
COMMENT ON COLUMN mentor.is_accepting IS '当前是否开放接收学生指导';

-- ============================================================================
-- 模块 2：四维学术事实域（6 张表）
-- ============================================================================

-- 6. 课程目录表
CREATE TABLE course (
    course_id       BIGSERIAL PRIMARY KEY,
    course_code     VARCHAR(30)  NOT NULL UNIQUE,
    course_name     VARCHAR(100) NOT NULL,
    course_category VARCHAR(20)  NOT NULL CHECK (course_category IN ('CORE', 'HONORS', 'ELECTIVE', 'PRACTICE')),
    credits         NUMERIC(3,1) NOT NULL CHECK (credits > 0.0),
    department      VARCHAR(80)  NOT NULL
);

COMMENT ON TABLE  course IS '课程基础信息表';
COMMENT ON COLUMN course.course_category IS '课程类别：CORE/HONORS/ELECTIVE/PRACTICE';

-- 7. 学生课程成绩记录表
CREATE TABLE student_course_record (
    record_id     BIGSERIAL PRIMARY KEY,
    student_id    BIGINT       NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    course_id     BIGINT       NOT NULL REFERENCES course(course_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    term_id       INT          NOT NULL REFERENCES academic_term(term_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    numeric_score NUMERIC(5,2) NOT NULL CHECK (numeric_score BETWEEN 0.00 AND 100.00),
    grade_point   NUMERIC(3,2) NOT NULL CHECK (grade_point BETWEEN 0.00 AND 5.00),
    is_passed     BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_student_course_term UNIQUE (student_id, course_id, term_id)
);

COMMENT ON TABLE  student_course_record IS '学生修课成绩记录表（支撑课程维度画像与GPA自动计算）';

-- 8. 学科竞赛字典表
CREATE TABLE competition (
    competition_id BIGSERIAL PRIMARY KEY,
    comp_code      VARCHAR(40)  NOT NULL UNIQUE,
    comp_name      VARCHAR(120) NOT NULL,
    comp_tier      VARCHAR(20)  NOT NULL CHECK (comp_tier IN ('INTERNATIONAL', 'NATIONAL', 'PROVINCIAL', 'SCHOOL')),
    organizer      VARCHAR(100) NOT NULL,
    min_grade_year SMALLINT     CHECK (min_grade_year IS NULL OR (min_grade_year BETWEEN 2020 AND 2035)),
    reg_deadline   DATE,
    comp_status    VARCHAR(20)  NOT NULL DEFAULT 'OPEN' CHECK (comp_status IN ('OPEN', 'ONGOING', 'CLOSED')),
    description    TEXT
);

COMMENT ON TABLE  competition IS '学科竞赛库与推荐候选目标表';
COMMENT ON COLUMN competition.comp_tier IS '竞赛级别：INTERNATIONAL/NATIONAL/PROVINCIAL/SCHOOL';

-- 9. 学生竞赛获奖事实表
CREATE TABLE student_competition_award (
    award_id       BIGSERIAL PRIMARY KEY,
    student_id     BIGINT       NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    competition_id BIGINT       NOT NULL REFERENCES competition(competition_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    term_id        INT          NOT NULL REFERENCES academic_term(term_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    award_tier     VARCHAR(20)  NOT NULL CHECK (award_tier IN ('GRAND', 'FIRST', 'SECOND', 'THIRD', 'PARTICIPATION')),
    team_role      VARCHAR(20)  NOT NULL DEFAULT 'CORE' CHECK (team_role IN ('CAPTAIN', 'CORE', 'MEMBER')),
    award_score    NUMERIC(5,2) NOT NULL CHECK (award_score BETWEEN 0.00 AND 100.00),
    award_date     DATE         NOT NULL,
    cert_url       VARCHAR(255),
    verified_by    BIGINT       REFERENCES academic_admin(admin_id) ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT uq_student_comp_term UNIQUE (student_id, competition_id, term_id)
);

COMMENT ON TABLE  student_competition_award IS '学生竞赛获奖记录表（支撑竞赛维度画像）';

-- 10. 科研课题表
CREATE TABLE research_project (
    project_id     BIGSERIAL PRIMARY KEY,
    project_code   VARCHAR(40)  NOT NULL UNIQUE,
    mentor_id      BIGINT       NOT NULL REFERENCES mentor(mentor_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    project_title  VARCHAR(150) NOT NULL,
    project_level  VARCHAR(20)  NOT NULL CHECK (project_level IN ('NATIONAL', 'PROVINCIAL', 'INDUSTRY', 'LAB_INTERNAL')),
    required_gpa   NUMERIC(4,2) NOT NULL DEFAULT 3.00 CHECK (required_gpa BETWEEN 0.00 AND 5.00),
    recruit_quota  SMALLINT     NOT NULL DEFAULT 2 CHECK (recruit_quota >= 0),
    project_status VARCHAR(20)  NOT NULL DEFAULT 'RECRUITING' CHECK (project_status IN ('RECRUITING', 'ACTIVE', 'COMPLETED', 'ARCHIVED')),
    start_date     DATE,
    end_date       DATE,
    summary        TEXT,
    CONSTRAINT chk_project_dates CHECK (end_date IS NULL OR start_date IS NULL OR end_date >= start_date)
);

COMMENT ON TABLE  research_project IS '导师科研课题表（既是科研事实来源也是推荐候选目标）';

-- 11. 学生科研经历与成果表
CREATE TABLE student_research_output (
    output_id     BIGSERIAL PRIMARY KEY,
    student_id    BIGINT       NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    project_id    BIGINT       REFERENCES research_project(project_id) ON DELETE SET NULL ON UPDATE CASCADE,
    term_id       INT          NOT NULL REFERENCES academic_term(term_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    output_type   VARCHAR(30)  NOT NULL CHECK (output_type IN ('PAPER', 'PATENT', 'SOFTWARE_COPYRIGHT', 'PROJECT_REPORT', 'OPEN_SOURCE')),
    output_title  VARCHAR(180) NOT NULL,
    venue_or_pub  VARCHAR(120),
    author_order  SMALLINT     NOT NULL DEFAULT 1 CHECK (author_order >= 1),
    quality_score NUMERIC(5,2) NOT NULL DEFAULT 60.00 CHECK (quality_score BETWEEN 0.00 AND 100.00),
    evidence_url  VARCHAR(255),
    verified_by   BIGINT       REFERENCES mentor(mentor_id) ON DELETE SET NULL ON UPDATE CASCADE
);

COMMENT ON TABLE  student_research_output IS '学生科研经历与学术成果表（支撑科研维度画像）';

-- ============================================================================
-- 模块 3：多维标签体系与审核工作流（7 张表）
-- ============================================================================

-- 12. 标签维度分类表
CREATE TABLE tag_category (
    category_id   SERIAL PRIMARY KEY,
    category_code VARCHAR(20)  NOT NULL UNIQUE CHECK (category_code IN ('COURSE', 'SKILL', 'COMPETITION', 'RESEARCH')),
    category_name VARCHAR(40)  NOT NULL,
    base_weight   NUMERIC(4,2) NOT NULL DEFAULT 1.00 CHECK (base_weight > 0.00),
    description   VARCHAR(200)
);

COMMENT ON TABLE  tag_category IS '画像标签四大一级维度字典表（课程/技能/竞赛/科研）';

-- 13. 标签定义树表（支持自关联层级）
CREATE TABLE tag_definition (
    tag_id        BIGSERIAL PRIMARY KEY,
    category_id   INT         NOT NULL REFERENCES tag_category(category_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    parent_tag_id BIGINT      REFERENCES tag_definition(tag_id) ON DELETE SET NULL ON UPDATE CASCADE,
    tag_code      VARCHAR(50) NOT NULL UNIQUE,
    tag_name      VARCHAR(80) NOT NULL,
    tag_level     SMALLINT    NOT NULL DEFAULT 1 CHECK (tag_level BETWEEN 1 AND 4),
    is_active     BOOLEAN     NOT NULL DEFAULT TRUE,
    created_by    BIGINT      REFERENCES academic_admin(admin_id) ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT chk_tag_not_self_parent CHECK (parent_tag_id IS NULL OR parent_tag_id <> tag_id)
);

COMMENT ON TABLE  tag_definition IS '层次化标签定义表（支持自关联父子标签树，用于递归展开与父标签匹配）';

-- 14. 学生持有标签表
CREATE TABLE student_tag (
    student_tag_id    BIGSERIAL PRIMARY KEY,
    student_id        BIGINT       NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    tag_id            BIGINT       NOT NULL REFERENCES tag_definition(tag_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    source_type       VARCHAR(25)  NOT NULL CHECK (source_type IN ('SYSTEM_DERIVED', 'SELF_APPLIED', 'MENTOR_ENDORSED', 'ADMIN_ASSIGNED')),
    proficiency_score NUMERIC(5,2) NOT NULL CHECK (proficiency_score BETWEEN 0.00 AND 100.00),
    is_verified       BOOLEAN      NOT NULL DEFAULT FALSE,
    verified_at       TIMESTAMPTZ,
    updated_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_student_tag UNIQUE (student_id, tag_id)
);

COMMENT ON TABLE  student_tag IS '学生当前生效的能力与兴趣标签表';

-- 15. 标签申报与审核单表
CREATE TABLE tag_audit_request (
    audit_id         BIGSERIAL PRIMARY KEY,
    student_id       BIGINT       NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    tag_id           BIGINT       NOT NULL REFERENCES tag_definition(tag_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    claimed_score    NUMERIC(5,2) NOT NULL CHECK (claimed_score BETWEEN 0.00 AND 100.00),
    evidence_desc    TEXT         NOT NULL,
    evidence_url     VARCHAR(255),
    audit_status     VARCHAR(20)  NOT NULL DEFAULT 'PENDING' CHECK (audit_status IN ('PENDING', 'APPROVED', 'REJECTED', 'WITHDRAWN')),
    reviewer_user_id BIGINT       REFERENCES sys_user(user_id) ON DELETE SET NULL ON UPDATE CASCADE,
    approved_score   NUMERIC(5,2) CHECK (approved_score IS NULL OR (approved_score BETWEEN 0.00 AND 100.00)),
    review_comment   TEXT,
    submitted_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    reviewed_at      TIMESTAMPTZ
);

COMMENT ON TABLE  tag_audit_request IS '学生标签申报与审核流转表（状态变更由触发器校验并自动写入student_tag）';

-- 16. 导师研究方向标签表
CREATE TABLE mentor_tag (
    mentor_id  BIGINT       NOT NULL REFERENCES mentor(mentor_id) ON DELETE CASCADE ON UPDATE CASCADE,
    tag_id     BIGINT       NOT NULL REFERENCES tag_definition(tag_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    tag_weight NUMERIC(4,2) NOT NULL DEFAULT 1.00 CHECK (tag_weight BETWEEN 0.10 AND 5.00),
    PRIMARY KEY (mentor_id, tag_id)
);

COMMENT ON TABLE  mentor_tag IS '导师研究方向与能力需求标签表';

-- 17. 课题需求标签表
CREATE TABLE project_tag (
    project_id   BIGINT       NOT NULL REFERENCES research_project(project_id) ON DELETE CASCADE ON UPDATE CASCADE,
    tag_id       BIGINT       NOT NULL REFERENCES tag_definition(tag_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    tag_weight   NUMERIC(4,2) NOT NULL DEFAULT 1.00 CHECK (tag_weight BETWEEN 0.10 AND 5.00),
    is_mandatory BOOLEAN      NOT NULL DEFAULT FALSE,
    PRIMARY KEY (project_id, tag_id)
);

COMMENT ON TABLE  project_tag IS '科研课题技能要求标签表';

-- 18. 竞赛能力标签表
CREATE TABLE competition_tag (
    competition_id BIGINT       NOT NULL REFERENCES competition(competition_id) ON DELETE CASCADE ON UPDATE CASCADE,
    tag_id         BIGINT       NOT NULL REFERENCES tag_definition(tag_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    tag_weight     NUMERIC(4,2) NOT NULL DEFAULT 1.00 CHECK (tag_weight BETWEEN 0.10 AND 5.00),
    PRIMARY KEY (competition_id, tag_id)
);

COMMENT ON TABLE  competition_tag IS '学科竞赛能力匹配标签表';

-- ============================================================================
-- 模块 4：画像快照域（2 张表 + 物化视图在 02_objects_pgsql.sql 定义）
-- ============================================================================

-- 19. 学生画像学期快照主表
CREATE TABLE profile_snapshot (
    snapshot_id               BIGSERIAL PRIMARY KEY,
    student_id                BIGINT       NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    term_id                   INT          NOT NULL REFERENCES academic_term(term_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    gpa_at_snapshot           NUMERIC(4,2) NOT NULL CHECK (gpa_at_snapshot BETWEEN 0.00 AND 5.00),
    total_credits_at_snapshot NUMERIC(5,1) NOT NULL CHECK (total_credits_at_snapshot >= 0.0),
    composite_score           NUMERIC(5,2) NOT NULL CHECK (composite_score BETWEEN 0.00 AND 100.00),
    top_tags_json             JSONB        NOT NULL DEFAULT '[]'::jsonb,
    created_at                TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_profile_snapshot_student_term UNIQUE (student_id, term_id)
);

COMMENT ON TABLE  profile_snapshot IS '学生画像学期快照主表（沉淀各学期成长演化历史）';

-- 20. 学生画像快照维度明细表
CREATE TABLE profile_snapshot_dim (
    snapshot_dim_id BIGSERIAL PRIMARY KEY,
    snapshot_id     BIGINT       NOT NULL REFERENCES profile_snapshot(snapshot_id) ON DELETE CASCADE ON UPDATE CASCADE,
    category_id     INT          NOT NULL REFERENCES tag_category(category_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    dim_score       NUMERIC(5,2) NOT NULL CHECK (dim_score BETWEEN 0.00 AND 100.00),
    grade_rank      INT          NOT NULL CHECK (grade_rank >= 1),
    CONSTRAINT uq_snapshot_dim_category UNIQUE (snapshot_id, category_id)
);

COMMENT ON TABLE  profile_snapshot_dim IS '学生画像快照四维得分与同年级排名明细表';

-- ============================================================================
-- 模块 5：科研推荐打分与反馈闭环域（3 张表）
-- ============================================================================

-- 21. 推荐打分权重配置表
CREATE TABLE rec_weight_config (
    config_id      SERIAL PRIMARY KEY,
    config_name    VARCHAR(80)  NOT NULL UNIQUE,
    target_type    VARCHAR(20)  NOT NULL CHECK (target_type IN ('MENTOR', 'PROJECT', 'COMPETITION')),
    w_tag_match    NUMERIC(4,2) NOT NULL CHECK (w_tag_match >= 0.00),
    w_academic_gpa NUMERIC(4,2) NOT NULL CHECK (w_academic_gpa >= 0.00),
    w_competition  NUMERIC(4,2) NOT NULL CHECK (w_competition >= 0.00),
    w_research     NUMERIC(4,2) NOT NULL CHECK (w_research >= 0.00),
    w_feedback_adj NUMERIC(4,2) NOT NULL DEFAULT 0.10 CHECK (w_feedback_adj >= 0.00),
    is_active      BOOLEAN      NOT NULL DEFAULT TRUE,
    updated_by     BIGINT       REFERENCES academic_admin(admin_id) ON DELETE SET NULL ON UPDATE CASCADE,
    updated_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_rec_weights_positive CHECK ((w_tag_match + w_academic_gpa + w_competition + w_research) > 0.00)
);

COMMENT ON TABLE  rec_weight_config IS '推荐引擎动态权重参数配置表（支持管理员在线调参）';

-- 22. 推荐打分结果表（排他弧 Exclusive Arc 严格外键设计）
CREATE TABLE rec_result (
    rec_id                BIGSERIAL PRIMARY KEY,
    student_id            BIGINT       NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    term_id               INT          NOT NULL REFERENCES academic_term(term_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    config_id             INT          NOT NULL REFERENCES rec_weight_config(config_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    target_type           VARCHAR(20)  NOT NULL CHECK (target_type IN ('MENTOR', 'PROJECT', 'COMPETITION')),
    target_mentor_id      BIGINT       REFERENCES mentor(mentor_id) ON DELETE CASCADE ON UPDATE CASCADE,
    target_project_id     BIGINT       REFERENCES research_project(project_id) ON DELETE CASCADE ON UPDATE CASCADE,
    target_competition_id BIGINT       REFERENCES competition(competition_id) ON DELETE CASCADE ON UPDATE CASCADE,
    total_score           NUMERIC(5,2) NOT NULL CHECK (total_score BETWEEN 0.00 AND 100.00),
    rec_rank              SMALLINT     NOT NULL CHECK (rec_rank >= 1),
    score_breakdown       JSONB        NOT NULL DEFAULT '{}'::jsonb,
    explain_reason        TEXT         NOT NULL,
    generated_at          TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_rec_result_exclusive_arc CHECK (
        (target_type = 'MENTOR'      AND target_mentor_id IS NOT NULL AND target_project_id IS NULL     AND target_competition_id IS NULL) OR
        (target_type = 'PROJECT'     AND target_mentor_id IS NULL     AND target_project_id IS NOT NULL AND target_competition_id IS NULL) OR
        (target_type = 'COMPETITION' AND target_mentor_id IS NULL     AND target_project_id IS NULL     AND target_competition_id IS NOT NULL)
    )
);

-- 三类推荐目标的部分唯一索引：重跑推荐打分时可原地 UPSERT 更新，不破坏已有关联的反馈日志外键
CREATE UNIQUE INDEX uidx_rec_result_mentor
    ON rec_result (student_id, term_id, target_mentor_id)
    WHERE target_type = 'MENTOR';

CREATE UNIQUE INDEX uidx_rec_result_project
    ON rec_result (student_id, term_id, target_project_id)
    WHERE target_type = 'PROJECT';

CREATE UNIQUE INDEX uidx_rec_result_competition
    ON rec_result (student_id, term_id, target_competition_id)
    WHERE target_type = 'COMPETITION';

COMMENT ON TABLE  rec_result IS '个性化科研推荐结果表（采用排他弧+部分唯一索引保障三类目标严格参照完整性）';

-- 23. 推荐反馈与点击行为日志表
CREATE TABLE rec_feedback_log (
    feedback_id   BIGSERIAL PRIMARY KEY,
    rec_id        BIGINT      NOT NULL REFERENCES rec_result(rec_id) ON DELETE CASCADE ON UPDATE CASCADE,
    student_id    BIGINT      NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    action_type   VARCHAR(20) NOT NULL CHECK (action_type IN ('IMPRESSION', 'CLICK', 'FAVORITE', 'APPLY', 'DISMISS')),
    dwell_seconds INT         CHECK (dwell_seconds IS NULL OR dwell_seconds >= 0),
    feedback_note VARCHAR(200),
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  rec_feedback_log IS '推荐曝光、点击、收藏、投递与忽略反馈日志表（反哺推荐排序）';

-- ============================================================================
-- 模块 6：隐私授权与访问审计域（3 张表）
-- ============================================================================

-- 24. 隐私数据范围字典表
CREATE TABLE privacy_scope (
    scope_id      SERIAL PRIMARY KEY,
    scope_code    VARCHAR(30)  NOT NULL UNIQUE
                  CHECK (scope_code IN ('BASIC_PROFILE', 'COURSE_GRADES', 'COMPETITION_AWARDS', 'RESEARCH_OUTPUTS', 'TAG_DETAILS', 'CONTACT_INFO')),
    scope_name    VARCHAR(60)  NOT NULL,
    default_level VARCHAR(20)  NOT NULL DEFAULT 'FULL' CHECK (default_level IN ('FULL', 'MASKED', 'HIDDEN')),
    description   VARCHAR(200)
);

COMMENT ON TABLE  privacy_scope IS '画像隐私权限维度字典表（定义6个可独立授权的数据域及默认可见等级）';

-- 25. 学生细粒度隐私授权表
CREATE TABLE student_privacy_grant (
    grant_id          BIGSERIAL PRIMARY KEY,
    student_id        BIGINT      NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    scope_id          INT         NOT NULL REFERENCES privacy_scope(scope_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    grantee_type      VARCHAR(20) NOT NULL CHECK (grantee_type IN ('ALL_MENTORS', 'SPECIFIC_MENTOR', 'ADMIN_ONLY')),
    grantee_mentor_id BIGINT      REFERENCES mentor(mentor_id) ON DELETE CASCADE ON UPDATE CASCADE,
    visibility_level  VARCHAR(20) NOT NULL CHECK (visibility_level IN ('FULL', 'MASKED', 'HIDDEN')),
    expires_at        TIMESTAMPTZ,
    is_active         BOOLEAN     NOT NULL DEFAULT TRUE,
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_privacy_grantee_target CHECK (
        (grantee_type = 'SPECIFIC_MENTOR' AND grantee_mentor_id IS NOT NULL) OR
        (grantee_type IN ('ALL_MENTORS', 'ADMIN_ONLY') AND grantee_mentor_id IS NULL)
    )
);

-- 两条部分唯一索引解决 NULL 不参与普通 UNIQUE 去重的问题
CREATE UNIQUE INDEX uidx_privacy_grant_general
    ON student_privacy_grant (student_id, scope_id, grantee_type)
    WHERE grantee_mentor_id IS NULL;

CREATE UNIQUE INDEX uidx_privacy_grant_specific_mentor
    ON student_privacy_grant (student_id, scope_id, grantee_type, grantee_mentor_id)
    WHERE grantee_mentor_id IS NOT NULL;

COMMENT ON TABLE  student_privacy_grant IS '学生隐私授权策略表（支持按全体导师或指定导师配置FULL/MASKED/HIDDEN及过期时间）';

-- 26. 画像访问审计日志表
CREATE TABLE profile_access_log (
    access_log_id        BIGSERIAL PRIMARY KEY,
    viewer_user_id       BIGINT       NOT NULL REFERENCES sys_user(user_id) ON DELETE CASCADE ON UPDATE CASCADE,
    student_id           BIGINT       NOT NULL REFERENCES student(student_id) ON DELETE CASCADE ON UPDATE CASCADE,
    accessed_scopes      VARCHAR(255) NOT NULL,
    effective_visibility VARCHAR(100) NOT NULL,
    access_purpose       VARCHAR(120),
    accessed_at          TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  profile_access_log IS '画像查看与隐私脱敏访问审计日志表';
