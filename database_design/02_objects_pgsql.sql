-- ============================================================================
-- 选题 12：IEEE 荣誉班学生画像与科研推荐系统
-- 文件：02_objects_pgsql.sql
-- 目标 DBMS：PostgreSQL 18
-- 内容：
--   1. 非主外键性能索引（6 个以上，含部分索引与 GIN 索引）
--   2. 画像宽表物化视图 mv_student_profile_wide（核心亮点）
--   3. 业务视图（递归标签树 v_tag_hierarchy、推荐效果 v_rec_performance_summary、导师脱敏卡片视图）
--   4. 业务触发器（updated_at 维护、GPA 自动同步、标签审核状态机与自动入库）
--   5. 存储过程与函数（物化视图刷新、学期快照生成、多维加权推荐打分引擎、隐私授权动态查询与审计）
-- ============================================================================

-- ============================================================================
-- 1. 非主外键性能索引（满足实验要求：独立于 PK/FK 的查询优化索引）
-- ============================================================================

CREATE INDEX IF NOT EXISTS idx_student_grade_major
    ON student (grade_year, major_track);

CREATE INDEX IF NOT EXISTS idx_tag_def_cat_parent
    ON tag_definition (category_id, parent_tag_id)
    WHERE is_active = TRUE;

CREATE INDEX IF NOT EXISTS idx_tag_audit_pending
    ON tag_audit_request (audit_status, submitted_at DESC)
    WHERE audit_status = 'PENDING';

CREATE INDEX IF NOT EXISTS idx_rec_result_student_rank
    ON rec_result (student_id, term_id, target_type, total_score DESC);

CREATE INDEX IF NOT EXISTS idx_rec_feedback_result_action
    ON rec_feedback_log (rec_id, action_type, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_profile_access_student_time
    ON profile_access_log (student_id, accessed_at DESC);

-- ============================================================================
-- 2. 画像宽表物化视图（核心建模点：OLTP 规范化源表 -> OLAP 画像宽表）
-- ============================================================================

DROP MATERIALIZED VIEW IF EXISTS mv_student_profile_wide CASCADE;

CREATE MATERIALIZED VIEW mv_student_profile_wide AS
WITH course_agg AS (
    SELECT
        scr.student_id,
        COUNT(*)::INT AS course_count,
        COUNT(*) FILTER (WHERE scr.is_passed)::INT AS passed_course_count,
        ROUND(
            LEAST(
                100.00,
                COALESCE(SUM(scr.numeric_score * c.credits) / NULLIF(SUM(c.credits), 0), 0.00)
            ),
            2
        ) AS course_dim_score
    FROM student_course_record scr
    JOIN course c ON c.course_id = scr.course_id
    GROUP BY scr.student_id
),
skill_agg AS (
    SELECT
        st.student_id,
        COUNT(*) FILTER (WHERE st.is_verified)::INT AS verified_tag_count,
        ROUND(
            COALESCE(
                AVG(st.proficiency_score) FILTER (WHERE tc.category_code = 'SKILL' AND st.is_verified),
                -- 课程成绩已有独立维度，不作为缺少技能标签时的替代分数。
                AVG(st.proficiency_score) FILTER (WHERE st.is_verified AND tc.category_code <> 'COURSE'),
                0.00
            ),
            2
        ) AS skill_dim_score
    FROM student_tag st
    JOIN tag_definition td ON td.tag_id = st.tag_id
    JOIN tag_category tc ON tc.category_id = td.category_id
    GROUP BY st.student_id
),
comp_agg AS (
    SELECT
        sca.student_id,
        COUNT(*)::INT AS award_count,
        ROUND(
            LEAST(
                100.00,
                COALESCE(
                    SUM(
                        sca.award_score * CASE comp.comp_tier
                            WHEN 'INTERNATIONAL' THEN 1.00
                            WHEN 'NATIONAL'      THEN 0.85
                            WHEN 'PROVINCIAL'    THEN 0.65
                            ELSE 0.45
                        END
                    ),
                    0.00
                )
            ),
            2
        ) AS competition_dim_score
    FROM student_competition_award sca
    JOIN competition comp ON comp.competition_id = sca.competition_id
    GROUP BY sca.student_id
),
research_agg AS (
    SELECT
        sro.student_id,
        COUNT(*)::INT AS research_output_count,
        ROUND(
            LEAST(
                100.00,
                COALESCE(
                    SUM(
                        sro.quality_score * CASE sro.author_order
                            WHEN 1 THEN 1.00
                            WHEN 2 THEN 0.75
                            ELSE 0.50
                        END
                    ),
                    0.00
                )
            ),
            2
        ) AS research_dim_score
    FROM student_research_output sro
    GROUP BY sro.student_id
),
top_tags_agg AS (
    SELECT
        ranked.student_id,
        COALESCE(
            JSONB_AGG(
                JSONB_BUILD_OBJECT(
                    'tag_id', ranked.tag_id,
                    'tag_code', ranked.tag_code,
                    'tag_name', ranked.tag_name,
                    'category_code', ranked.category_code,
                    'proficiency_score', ranked.proficiency_score,
                    'is_verified', ranked.is_verified
                )
                ORDER BY ranked.rn
            ),
            '[]'::jsonb
        ) AS top_tags_json
    FROM (
        SELECT
            st.student_id,
            td.tag_id,
            td.tag_code,
            td.tag_name,
            tc.category_code,
            st.proficiency_score,
            st.is_verified,
            ROW_NUMBER() OVER (
                PARTITION BY st.student_id
                ORDER BY st.is_verified DESC, st.proficiency_score DESC, td.tag_id ASC
            ) AS rn
        FROM student_tag st
        JOIN tag_definition td ON td.tag_id = st.tag_id
        JOIN tag_category tc ON tc.category_id = td.category_id
        WHERE td.is_active = TRUE
    ) ranked
    WHERE ranked.rn <= 6
    GROUP BY ranked.student_id
)
SELECT
    s.student_id,
    s.student_no,
    s.full_name,
    s.grade_year,
    s.major_track,
    s.class_name,
    s.cumulative_gpa,
    s.total_credits,
    COALESCE(ca.course_count, 0)           AS course_count,
    COALESCE(ca.passed_course_count, 0)    AS passed_course_count,
    COALESCE(sa.verified_tag_count, 0)     AS verified_tag_count,
    COALESCE(cma.award_count, 0)           AS award_count,
    COALESCE(ra.research_output_count, 0)  AS research_output_count,
    COALESCE(ca.course_dim_score, 0.00)    AS course_dim_score,
    COALESCE(sa.skill_dim_score, 0.00)     AS skill_dim_score,
    COALESCE(cma.competition_dim_score, 0.00) AS competition_dim_score,
    COALESCE(ra.research_dim_score, 0.00)  AS research_dim_score,
    ROUND(
        0.30 * COALESCE(ca.course_dim_score, 0.00) +
        0.25 * COALESCE(sa.skill_dim_score, 0.00) +
        0.20 * COALESCE(cma.competition_dim_score, 0.00) +
        0.25 * COALESCE(ra.research_dim_score, 0.00),
        2
    ) AS composite_profile_score,
    COALESCE(tta.top_tags_json, '[]'::jsonb) AS top_tags_json,
    NOW() AS refreshed_at
FROM student s
JOIN sys_user u ON u.user_id = s.user_id
LEFT JOIN course_agg   ca  ON ca.student_id  = s.student_id
LEFT JOIN skill_agg    sa  ON sa.student_id  = s.student_id
LEFT JOIN comp_agg     cma ON cma.student_id = s.student_id
LEFT JOIN research_agg ra  ON ra.student_id  = s.student_id
LEFT JOIN top_tags_agg tta ON tta.student_id = s.student_id
WHERE u.account_status = 'ACTIVE';

-- 唯一索引使外部会话可执行 REFRESH MATERIALIZED VIEW CONCURRENTLY mv_student_profile_wide;
CREATE UNIQUE INDEX uidx_mv_student_profile_wide_student_id
    ON mv_student_profile_wide (student_id);

CREATE INDEX idx_mv_profile_top_tags_gin
    ON mv_student_profile_wide USING GIN (top_tags_json);

-- ============================================================================
-- 3. 常规业务视图（3 个）
-- ============================================================================

-- 视图 1：递归标签层级视图（支持标签树展示与父子标签扩展匹配）
CREATE OR REPLACE VIEW v_tag_hierarchy AS
WITH RECURSIVE tag_tree AS (
    SELECT
        td.tag_id,
        td.category_id,
        td.parent_tag_id,
        td.tag_id AS root_tag_id,
        td.tag_code,
        td.tag_name,
        td.tag_level,
        td.is_active,
        1 AS depth,
        td.tag_name::TEXT AS full_path
    FROM tag_definition td
    WHERE td.parent_tag_id IS NULL
    UNION ALL
    SELECT
        c.tag_id,
        c.category_id,
        c.parent_tag_id,
        p.root_tag_id,
        c.tag_code,
        c.tag_name,
        c.tag_level,
        c.is_active,
        p.depth + 1 AS depth,
        (p.full_path || ' / ' || c.tag_name) AS full_path
    FROM tag_definition c
    JOIN tag_tree p ON p.tag_id = c.parent_tag_id
    WHERE p.depth < 6
)
SELECT
    tt.tag_id,
    tc.category_code,
    tc.category_name,
    tt.parent_tag_id,
    tt.root_tag_id,
    tt.tag_code,
    tt.tag_name,
    tt.tag_level,
    tt.depth,
    tt.full_path,
    tt.is_active
FROM tag_tree tt
JOIN tag_category tc ON tc.category_id = tt.category_id;

-- 视图 2：推荐效果转化分析视图（按目标类型与权重配置统计曝光/点击/收藏/投递/忽略率）
CREATE OR REPLACE VIEW v_rec_performance_summary AS
WITH feedback AS (
    SELECT
        rec_id,
        COUNT(*) FILTER (WHERE action_type = 'IMPRESSION') AS impression_cnt,
        COUNT(*) FILTER (WHERE action_type = 'CLICK')      AS click_cnt,
        COUNT(*) FILTER (WHERE action_type = 'FAVORITE')   AS favorite_cnt,
        COUNT(*) FILTER (WHERE action_type = 'APPLY')      AS apply_cnt,
        COUNT(*) FILTER (WHERE action_type = 'DISMISS')    AS dismiss_cnt
    FROM rec_feedback_log
    GROUP BY rec_id
),
summary AS (
    SELECT
        rr.target_type,
        rwc.config_name,
        COUNT(DISTINCT rr.rec_id) AS total_recommendations,
        ROUND(AVG(rr.total_score), 2) AS avg_total_score,
        CAST(COALESCE(SUM(f.impression_cnt), 0) AS BIGINT) AS impression_cnt,
        CAST(COALESCE(SUM(f.click_cnt), 0) AS BIGINT)      AS click_cnt,
        CAST(COALESCE(SUM(f.favorite_cnt), 0) AS BIGINT)   AS favorite_cnt,
        CAST(COALESCE(SUM(f.apply_cnt), 0) AS BIGINT)      AS apply_cnt,
        CAST(COALESCE(SUM(f.dismiss_cnt), 0) AS BIGINT)    AS dismiss_cnt
    FROM rec_result rr
    JOIN rec_weight_config rwc ON rwc.config_id = rr.config_id
    LEFT JOIN feedback f ON f.rec_id = rr.rec_id
    GROUP BY rr.target_type, rwc.config_name
)
SELECT
    target_type,
    config_name,
    total_recommendations,
    avg_total_score,
    impression_cnt,
    click_cnt,
    favorite_cnt,
    apply_cnt,
    dismiss_cnt,
    ROUND(100.0 * click_cnt / NULLIF(impression_cnt, 0), 2) AS ctr_pct,
    ROUND(100.0 * apply_cnt / NULLIF(total_recommendations, 0), 2) AS apply_rate_pct
FROM summary;

-- 视图 3：导师视角的学生公开画像卡片视图（依据 ALL_MENTORS 与默认权限自动脱敏/隐藏）
CREATE OR REPLACE VIEW v_mentor_student_public_card AS
WITH scope_defaults AS (
    SELECT
        MAX(CASE WHEN scope_code = 'COURSE_GRADES'    THEN default_level END) AS def_grades,
        MAX(CASE WHEN scope_code = 'CONTACT_INFO'     THEN default_level END) AS def_contact,
        MAX(CASE WHEN scope_code = 'TAG_DETAILS'      THEN default_level END) AS def_tags
    FROM privacy_scope
),
general_grants AS (
    SELECT
        spg.student_id,
        MAX(CASE WHEN ps.scope_code = 'COURSE_GRADES' AND spg.grantee_type = 'ADMIN_ONLY' THEN 'HIDDEN'
                 WHEN ps.scope_code = 'COURSE_GRADES' AND spg.grantee_type = 'ALL_MENTORS' THEN spg.visibility_level END) AS g_grades,
        MAX(CASE WHEN ps.scope_code = 'CONTACT_INFO'  AND spg.grantee_type = 'ADMIN_ONLY' THEN 'HIDDEN'
                 WHEN ps.scope_code = 'CONTACT_INFO'  AND spg.grantee_type = 'ALL_MENTORS' THEN spg.visibility_level END) AS g_contact,
        MAX(CASE WHEN ps.scope_code = 'TAG_DETAILS'   AND spg.grantee_type = 'ADMIN_ONLY' THEN 'HIDDEN'
                 WHEN ps.scope_code = 'TAG_DETAILS'   AND spg.grantee_type = 'ALL_MENTORS' THEN spg.visibility_level END) AS g_tags
    FROM student_privacy_grant spg
    JOIN privacy_scope ps ON ps.scope_id = spg.scope_id
    WHERE spg.grantee_mentor_id IS NULL
      AND spg.is_active = TRUE
      AND (spg.expires_at IS NULL OR spg.expires_at > NOW())
    GROUP BY spg.student_id
)
SELECT
    w.student_id,
    w.student_no,
    w.full_name,
    w.grade_year,
    w.major_track,
    w.class_name,
    CASE COALESCE(gg.g_grades, sd.def_grades, 'FULL')
        WHEN 'FULL'   THEN TO_CHAR(w.cumulative_gpa, 'FM90.00')
        WHEN 'MASKED' THEN CASE WHEN w.cumulative_gpa >= 3.70 THEN 'Top 20% (已脱敏)' ELSE '良好 (已脱敏)' END
        ELSE '[已隐藏]'
    END AS visible_gpa,
    CASE COALESCE(gg.g_tags, sd.def_tags, 'FULL')
        WHEN 'HIDDEN' THEN '[]'::jsonb
        ELSE w.top_tags_json
    END AS visible_top_tags,
    CASE COALESCE(gg.g_contact, sd.def_contact, 'MASKED')
        WHEN 'FULL'   THEN u.email
        WHEN 'MASKED' THEN REGEXP_REPLACE(u.email, '(^.).*(@.*$)', '\1***\2')
        ELSE '[已隐藏]'
    END AS visible_email,
    CASE COALESCE(gg.g_contact, sd.def_contact, 'MASKED')
        WHEN 'FULL'   THEN COALESCE(u.phone, '未填写')
        WHEN 'MASKED' THEN CASE WHEN u.phone IS NULL THEN '未填写' ELSE REGEXP_REPLACE(u.phone, '(\d{3})\d{4}(\d{4})', '\1****\2') END
        ELSE '[已隐藏]'
    END AS visible_phone,
    w.composite_profile_score,
    w.refreshed_at
FROM mv_student_profile_wide w
JOIN student s ON s.student_id = w.student_id
JOIN sys_user u ON u.user_id = s.user_id
CROSS JOIN scope_defaults sd
LEFT JOIN general_grants gg ON gg.student_id = w.student_id;

-- ============================================================================
-- 4. 触发器函数与触发器绑定（3 组）
-- ============================================================================

-- 4.1 通用 updated_at 自动更新触发器
CREATE OR REPLACE FUNCTION fn_trg_touch_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sys_user_updated_at ON sys_user;
CREATE TRIGGER trg_sys_user_updated_at
    BEFORE UPDATE ON sys_user
    FOR EACH ROW EXECUTE FUNCTION fn_trg_touch_updated_at();

DROP TRIGGER IF EXISTS trg_student_tag_updated_at ON student_tag;
CREATE TRIGGER trg_student_tag_updated_at
    BEFORE UPDATE ON student_tag
    FOR EACH ROW EXECUTE FUNCTION fn_trg_touch_updated_at();

DROP TRIGGER IF EXISTS trg_privacy_grant_updated_at ON student_privacy_grant;
CREATE TRIGGER trg_privacy_grant_updated_at
    BEFORE UPDATE ON student_privacy_grant
    FOR EACH ROW EXECUTE FUNCTION fn_trg_touch_updated_at();

DROP TRIGGER IF EXISTS trg_rec_weight_updated_at ON rec_weight_config;
CREATE TRIGGER trg_rec_weight_updated_at
    BEFORE UPDATE ON rec_weight_config
    FOR EACH ROW EXECUTE FUNCTION fn_trg_touch_updated_at();

-- 4.2 成绩录入/修改/删除自动同步学生累计 GPA 与已修学分
CREATE OR REPLACE FUNCTION fn_trg_course_record_sync_gpa()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_target_student_id BIGINT;
BEGIN
    -- 先处理新记录对应的学生（INSERT / UPDATE）
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        v_target_student_id := NEW.student_id;
        UPDATE student s
        SET
            cumulative_gpa = COALESCE(
                (
                    SELECT ROUND(SUM(scr.grade_point * c.credits) / NULLIF(SUM(c.credits), 0), 2)
                    FROM student_course_record scr
                    JOIN course c ON c.course_id = scr.course_id
                    WHERE scr.student_id = v_target_student_id
                ),
                0.00
            ),
            total_credits = COALESCE(
                (
                    SELECT ROUND(SUM(c.credits) FILTER (WHERE scr.is_passed), 1)
                    FROM student_course_record scr
                    JOIN course c ON c.course_id = scr.course_id
                    WHERE scr.student_id = v_target_student_id
                ),
                0.0
            )
        WHERE s.student_id = v_target_student_id;
    END IF;

    -- 处理删除或更换 student_id 时的原学生记录
    IF TG_OP = 'DELETE' OR (TG_OP = 'UPDATE' AND OLD.student_id <> NEW.student_id) THEN
        v_target_student_id := OLD.student_id;
        UPDATE student s
        SET
            cumulative_gpa = COALESCE(
                (
                    SELECT ROUND(SUM(scr.grade_point * c.credits) / NULLIF(SUM(c.credits), 0), 2)
                    FROM student_course_record scr
                    JOIN course c ON c.course_id = scr.course_id
                    WHERE scr.student_id = v_target_student_id
                ),
                0.00
            ),
            total_credits = COALESCE(
                (
                    SELECT ROUND(SUM(c.credits) FILTER (WHERE scr.is_passed), 1)
                    FROM student_course_record scr
                    JOIN course c ON c.course_id = scr.course_id
                    WHERE scr.student_id = v_target_student_id
                ),
                0.0
            )
        WHERE s.student_id = v_target_student_id;
    END IF;

    RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_course_record_sync_gpa ON student_course_record;
CREATE TRIGGER trg_course_record_sync_gpa
    AFTER INSERT OR UPDATE OR DELETE ON student_course_record
    FOR EACH ROW EXECUTE FUNCTION fn_trg_course_record_sync_gpa();

-- 4.3 标签申报审核状态机约束 + 审核通过自动写入/认证 student_tag
CREATE OR REPLACE FUNCTION fn_trg_tag_audit_before_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.audit_status IS DISTINCT FROM OLD.audit_status THEN
        IF OLD.audit_status <> 'PENDING' THEN
            RAISE EXCEPTION '标签审核单(%)当前状态为 %，仅 PENDING 状态允许流转', OLD.audit_id, OLD.audit_status;
        END IF;

        IF NEW.audit_status IN ('APPROVED', 'REJECTED') THEN
            NEW.reviewed_at := COALESCE(NEW.reviewed_at, NOW());
        END IF;

        IF NEW.audit_status = 'APPROVED' THEN
            NEW.approved_score := COALESCE(NEW.approved_score, NEW.claimed_score);
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION fn_trg_tag_audit_after_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_reviewer_role VARCHAR(20);
    v_source_type   VARCHAR(25);
BEGIN
    IF OLD.audit_status = 'PENDING' AND NEW.audit_status = 'APPROVED' THEN
        SELECT user_role INTO v_reviewer_role
        FROM sys_user
        WHERE user_id = NEW.reviewer_user_id;

        v_source_type := CASE v_reviewer_role
            WHEN 'MENTOR' THEN 'MENTOR_ENDORSED'
            ELSE 'ADMIN_ASSIGNED'
        END;

        INSERT INTO student_tag (
            student_id,
            tag_id,
            source_type,
            proficiency_score,
            is_verified,
            verified_at,
            updated_at
        )
        VALUES (
            NEW.student_id,
            NEW.tag_id,
            v_source_type,
            COALESCE(NEW.approved_score, NEW.claimed_score),
            TRUE,
            NOW(),
            NOW()
        )
        ON CONFLICT (student_id, tag_id) DO UPDATE
        SET
            source_type       = EXCLUDED.source_type,
            proficiency_score = GREATEST(student_tag.proficiency_score, EXCLUDED.proficiency_score),
            is_verified       = TRUE,
            verified_at       = NOW(),
            updated_at        = NOW();
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_tag_audit_before_update ON tag_audit_request;
CREATE TRIGGER trg_tag_audit_before_update
    BEFORE UPDATE ON tag_audit_request
    FOR EACH ROW EXECUTE FUNCTION fn_trg_tag_audit_before_update();

DROP TRIGGER IF EXISTS trg_tag_audit_after_update ON tag_audit_request;
CREATE TRIGGER trg_tag_audit_after_update
    AFTER UPDATE ON tag_audit_request
    FOR EACH ROW EXECUTE FUNCTION fn_trg_tag_audit_after_update();

-- ============================================================================
-- 5. 存储过程与核心业务函数（4 个）
-- ============================================================================

-- 5.1 刷新画像宽表物化视图
-- 注意：PostgreSQL 不允许在事务/存储过程内部执行 REFRESH MATERIALIZED VIEW CONCURRENTLY，
--       因此过程内使用非并发刷新；在外部独立事务中可直接执行：
--       REFRESH MATERIALIZED VIEW CONCURRENTLY mv_student_profile_wide;
CREATE OR REPLACE PROCEDURE sp_refresh_profile_wide()
LANGUAGE plpgsql
AS $$
BEGIN
    REFRESH MATERIALIZED VIEW mv_student_profile_wide;
END;
$$;

-- 5.2 批量生成全班指定学期的画像快照与年级排名
CREATE OR REPLACE PROCEDURE sp_create_term_snapshots(p_term_id INT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_term_exists BOOLEAN;
BEGIN
    SELECT EXISTS(SELECT 1 FROM academic_term WHERE term_id = p_term_id) INTO v_term_exists;
    IF NOT v_term_exists THEN
        RAISE EXCEPTION '学期 ID=% 不存在', p_term_id;
    END IF;

    -- 先刷新画像宽表确保数据最新
    REFRESH MATERIALIZED VIEW mv_student_profile_wide;

    -- 写入或更新主快照表
    INSERT INTO profile_snapshot (
        student_id,
        term_id,
        gpa_at_snapshot,
        total_credits_at_snapshot,
        composite_score,
        top_tags_json,
        created_at
    )
    SELECT
        w.student_id,
        p_term_id,
        w.cumulative_gpa,
        w.total_credits,
        w.composite_profile_score,
        w.top_tags_json,
        NOW()
    FROM mv_student_profile_wide w
    ON CONFLICT (student_id, term_id) DO UPDATE
    SET
        gpa_at_snapshot           = EXCLUDED.gpa_at_snapshot,
        total_credits_at_snapshot = EXCLUDED.total_credits_at_snapshot,
        composite_score           = EXCLUDED.composite_score,
        top_tags_json             = EXCLUDED.top_tags_json,
        created_at                = NOW();

    -- 写入或更新四维明细与同年级排名（窗口函数 DENSE_RANK）
    INSERT INTO profile_snapshot_dim (
        snapshot_id,
        category_id,
        dim_score,
        grade_rank
    )
    SELECT
        ranked.snapshot_id,
        ranked.category_id,
        ranked.dim_score,
        ranked.grade_rank
    FROM (
        SELECT
            ps.snapshot_id,
            tc.category_id,
            dim_vals.dim_score,
            DENSE_RANK() OVER (
                PARTITION BY w.grade_year, tc.category_code
                ORDER BY dim_vals.dim_score DESC, w.student_id ASC
            )::INT AS grade_rank
        FROM profile_snapshot ps
        JOIN mv_student_profile_wide w ON w.student_id = ps.student_id
        CROSS JOIN LATERAL (
            VALUES
                ('COURSE',      w.course_dim_score),
                ('SKILL',       w.skill_dim_score),
                ('COMPETITION', w.competition_dim_score),
                ('RESEARCH',    w.research_dim_score)
        ) AS dim_vals(category_code, dim_score)
        JOIN tag_category tc ON tc.category_code = dim_vals.category_code
        WHERE ps.term_id = p_term_id
    ) ranked
    ON CONFLICT (snapshot_id, category_id) DO UPDATE
    SET
        dim_score  = EXCLUDED.dim_score,
        grade_rank = EXCLUDED.grade_rank;
END;
$$;

-- 5.3 个性化科研推荐打分引擎（支持导师、科研课题、竞赛三类目标 + 反馈闭环调节）
CREATE OR REPLACE PROCEDURE sp_generate_recommendations(
    p_student_id BIGINT,
    p_term_id    INT,
    p_config_id  INT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_student_exists BOOLEAN;
    v_term_exists    BOOLEAN;
    v_cfg            RECORD;
BEGIN
    SELECT EXISTS(SELECT 1 FROM student WHERE student_id = p_student_id) INTO v_student_exists;
    IF NOT v_student_exists THEN
        RAISE EXCEPTION '学生 ID=% 不存在', p_student_id;
    END IF;

    SELECT EXISTS(SELECT 1 FROM academic_term WHERE term_id = p_term_id) INTO v_term_exists;
    IF NOT v_term_exists THEN
        RAISE EXCEPTION '学期 ID=% 不存在', p_term_id;
    END IF;

    -- 确保宽表数据可用
    REFRESH MATERIALIZED VIEW mv_student_profile_wide;

    -- ------------------------------------------------------------------------
    -- (A) 为 MENTOR 生成/更新推荐结果
    -- ------------------------------------------------------------------------
    SELECT * INTO v_cfg
    FROM rec_weight_config
    WHERE target_type = 'MENTOR'
      AND is_active = TRUE
      AND (p_config_id IS NULL OR config_id = p_config_id)
    ORDER BY config_id DESC
    LIMIT 1;

    IF FOUND THEN
        WITH stu AS (
            SELECT * FROM mv_student_profile_wide WHERE student_id = p_student_id
        ),
        stu_tags AS (
            SELECT
                st.tag_id,
                td.parent_tag_id,
                st.proficiency_score * CASE WHEN st.is_verified THEN 1.00 ELSE 0.70 END AS eff_score
            FROM student_tag st
            JOIN tag_definition td ON td.tag_id = st.tag_id
            WHERE st.student_id = p_student_id
        ),
        fb AS (
            SELECT
                rr.target_mentor_id AS mentor_id,
                LEAST(20.0, GREATEST(-20.0, COALESCE(SUM(
                    CASE rfl.action_type
                        WHEN 'APPLY'    THEN 12.0
                        WHEN 'FAVORITE' THEN 8.0
                        WHEN 'CLICK'    THEN 2.0
                        WHEN 'DISMISS'  THEN -15.0
                        ELSE 0.0
                    END
                ), 0.0))) AS fb_raw
            FROM rec_result rr
            JOIN rec_feedback_log rfl ON rfl.rec_id = rr.rec_id
            WHERE rr.student_id = p_student_id AND rr.target_type = 'MENTOR'
            GROUP BY rr.target_mentor_id
        ),
        scored AS (
            SELECT
                m.mentor_id,
                m.full_name,
                m.lab_name,
                ROUND(LEAST(100.00, COALESCE(
                    SUM(
                        mt.tag_weight * COALESCE(
                            (SELECT MAX(st.eff_score) FROM stu_tags st WHERE st.tag_id = mt.tag_id),
                            (SELECT MAX(st.eff_score) * 0.60 FROM stu_tags st WHERE st.parent_tag_id = mt.tag_id),
                            0.0
                        )
                    ) / NULLIF(SUM(mt.tag_weight), 0),
                    0.00
                )), 2) AS tag_match_score,
                STRING_AGG(
                    CASE WHEN EXISTS (SELECT 1 FROM stu_tags st WHERE st.tag_id = mt.tag_id OR st.parent_tag_id = mt.tag_id)
                         THEN td.tag_name END,
                    '、'
                ) AS matched_tags_str,
                stu.course_dim_score      AS academic_score,
                stu.competition_dim_score AS comp_score,
                stu.research_dim_score    AS res_score,
                ROUND(COALESCE(fb.fb_raw, 0.0), 2) AS feedback_adj_raw
            FROM mentor m
            CROSS JOIN stu
            LEFT JOIN mentor_tag mt ON mt.mentor_id = m.mentor_id
            LEFT JOIN tag_definition td ON td.tag_id = mt.tag_id
            LEFT JOIN fb ON fb.mentor_id = m.mentor_id
            WHERE m.is_accepting = TRUE AND m.current_mentee_count < m.max_mentee_quota
            GROUP BY m.mentor_id, m.full_name, m.lab_name, stu.course_dim_score, stu.competition_dim_score, stu.research_dim_score, fb.fb_raw
        ),
        ranked AS (
            SELECT
                sc.*,
                ROUND(LEAST(100.00, GREATEST(0.00,
                    (
                        v_cfg.w_tag_match    * sc.tag_match_score +
                        v_cfg.w_academic_gpa * sc.academic_score +
                        v_cfg.w_competition  * sc.comp_score +
                        v_cfg.w_research     * sc.res_score
                    ) / (v_cfg.w_tag_match + v_cfg.w_academic_gpa + v_cfg.w_competition + v_cfg.w_research)
                    + v_cfg.w_feedback_adj * sc.feedback_adj_raw
                )), 2) AS final_score
            FROM scored sc
        )
        INSERT INTO rec_result (
            student_id, term_id, config_id, target_type, target_mentor_id,
            total_score, rec_rank, score_breakdown, explain_reason, generated_at
        )
        SELECT
            p_student_id,
            p_term_id,
            v_cfg.config_id,
            'MENTOR',
            rk.mentor_id,
            rk.final_score,
            DENSE_RANK() OVER (ORDER BY rk.final_score DESC, rk.tag_match_score DESC, rk.mentor_id ASC)::SMALLINT,
            JSONB_BUILD_OBJECT(
                'tag_match_score', rk.tag_match_score,
                'academic_score',  rk.academic_score,
                'competition_score', rk.comp_score,
                'research_score',  rk.res_score,
                'feedback_adj_raw', rk.feedback_adj_raw
            ),
            FORMAT(
                '导师【%s（%s）】标签匹配度 %s 分；命中方向：[%s]；学业基础 %s 分、科研素养 %s 分。',
                rk.full_name,
                COALESCE(rk.lab_name, '荣誉班导师组'),
                rk.tag_match_score,
                COALESCE(rk.matched_tags_str, '暂无直接重合标签，综合学业匹配'),
                rk.academic_score,
                rk.res_score
            ),
            NOW()
        FROM ranked rk
        ON CONFLICT (student_id, term_id, target_mentor_id) WHERE target_type = 'MENTOR'
        DO UPDATE SET
            config_id       = EXCLUDED.config_id,
            total_score     = EXCLUDED.total_score,
            rec_rank        = EXCLUDED.rec_rank,
            score_breakdown = EXCLUDED.score_breakdown,
            explain_reason  = EXCLUDED.explain_reason,
            generated_at    = NOW();
    END IF;

    -- ------------------------------------------------------------------------
    -- (B) 为 PROJECT 生成/更新推荐结果
    -- ------------------------------------------------------------------------
    SELECT * INTO v_cfg
    FROM rec_weight_config
    WHERE target_type = 'PROJECT'
      AND is_active = TRUE
      AND (p_config_id IS NULL OR config_id = p_config_id)
    ORDER BY config_id DESC
    LIMIT 1;

    IF FOUND THEN
        WITH stu AS (
            SELECT * FROM mv_student_profile_wide WHERE student_id = p_student_id
        ),
        stu_tags AS (
            SELECT
                st.tag_id,
                td.parent_tag_id,
                st.proficiency_score * CASE WHEN st.is_verified THEN 1.00 ELSE 0.70 END AS eff_score
            FROM student_tag st
            JOIN tag_definition td ON td.tag_id = st.tag_id
            WHERE st.student_id = p_student_id
        ),
        fb AS (
            SELECT
                rr.target_project_id AS project_id,
                LEAST(20.0, GREATEST(-20.0, COALESCE(SUM(
                    CASE rfl.action_type
                        WHEN 'APPLY'    THEN 12.0
                        WHEN 'FAVORITE' THEN 8.0
                        WHEN 'CLICK'    THEN 2.0
                        WHEN 'DISMISS'  THEN -15.0
                        ELSE 0.0
                    END
                ), 0.0))) AS fb_raw
            FROM rec_result rr
            JOIN rec_feedback_log rfl ON rfl.rec_id = rr.rec_id
            WHERE rr.student_id = p_student_id AND rr.target_type = 'PROJECT'
            GROUP BY rr.target_project_id
        ),
        scored AS (
            SELECT
                rp.project_id,
                rp.project_title,
                rp.required_gpa,
                stu.cumulative_gpa,
                ROUND(LEAST(100.00, COALESCE(
                    SUM(
                        pt.tag_weight * COALESCE(
                            (SELECT MAX(st.eff_score) FROM stu_tags st WHERE st.tag_id = pt.tag_id),
                            (SELECT MAX(st.eff_score) * 0.60 FROM stu_tags st WHERE st.parent_tag_id = pt.tag_id),
                            0.0
                        )
                    ) / NULLIF(SUM(pt.tag_weight), 0),
                    0.00
                )), 2) AS tag_match_score,
                STRING_AGG(
                    CASE WHEN EXISTS (SELECT 1 FROM stu_tags st WHERE st.tag_id = pt.tag_id OR st.parent_tag_id = pt.tag_id)
                         THEN td.tag_name END,
                    '、'
                ) AS matched_tags_str,
                CASE WHEN stu.cumulative_gpa >= rp.required_gpa
                     THEN stu.course_dim_score
                     ELSE ROUND(stu.course_dim_score * 0.75, 2)
                END AS academic_score,
                stu.competition_dim_score AS comp_score,
                stu.research_dim_score    AS res_score,
                ROUND(COALESCE(fb.fb_raw, 0.0), 2) AS feedback_adj_raw
            FROM research_project rp
            CROSS JOIN stu
            LEFT JOIN project_tag pt ON pt.project_id = rp.project_id
            LEFT JOIN tag_definition td ON td.tag_id = pt.tag_id
            LEFT JOIN fb ON fb.project_id = rp.project_id
            WHERE rp.project_status = 'RECRUITING' AND rp.recruit_quota > 0
            GROUP BY rp.project_id, rp.project_title, rp.required_gpa, stu.cumulative_gpa, stu.course_dim_score, stu.competition_dim_score, stu.research_dim_score, fb.fb_raw
        ),
        ranked AS (
            SELECT
                sc.*,
                ROUND(LEAST(100.00, GREATEST(0.00,
                    (
                        v_cfg.w_tag_match    * sc.tag_match_score +
                        v_cfg.w_academic_gpa * sc.academic_score +
                        v_cfg.w_competition  * sc.comp_score +
                        v_cfg.w_research     * sc.res_score
                    ) / (v_cfg.w_tag_match + v_cfg.w_academic_gpa + v_cfg.w_competition + v_cfg.w_research)
                    + v_cfg.w_feedback_adj * sc.feedback_adj_raw
                )), 2) AS final_score
            FROM scored sc
        )
        INSERT INTO rec_result (
            student_id, term_id, config_id, target_type, target_project_id,
            total_score, rec_rank, score_breakdown, explain_reason, generated_at
        )
        SELECT
            p_student_id,
            p_term_id,
            v_cfg.config_id,
            'PROJECT',
            rk.project_id,
            rk.final_score,
            DENSE_RANK() OVER (ORDER BY rk.final_score DESC, rk.tag_match_score DESC, rk.project_id ASC)::SMALLINT,
            JSONB_BUILD_OBJECT(
                'tag_match_score', rk.tag_match_score,
                'academic_score',  rk.academic_score,
                'competition_score', rk.comp_score,
                'research_score',  rk.res_score,
                'feedback_adj_raw', rk.feedback_adj_raw,
                'meets_gpa_req',   (rk.cumulative_gpa >= rk.required_gpa)
            ),
            FORMAT(
                '课题《%s》技能匹配 %s 分；命中标签：[%s]；GPA要求 %s（当前 %s）。',
                rk.project_title,
                rk.tag_match_score,
                COALESCE(rk.matched_tags_str, '暂无直接重合标签'),
                rk.required_gpa,
                rk.cumulative_gpa
            ),
            NOW()
        FROM ranked rk
        ON CONFLICT (student_id, term_id, target_project_id) WHERE target_type = 'PROJECT'
        DO UPDATE SET
            config_id       = EXCLUDED.config_id,
            total_score     = EXCLUDED.total_score,
            rec_rank        = EXCLUDED.rec_rank,
            score_breakdown = EXCLUDED.score_breakdown,
            explain_reason  = EXCLUDED.explain_reason,
            generated_at    = NOW();
    END IF;

    -- ------------------------------------------------------------------------
    -- (C) 为 COMPETITION 生成/更新推荐结果
    -- ------------------------------------------------------------------------
    SELECT * INTO v_cfg
    FROM rec_weight_config
    WHERE target_type = 'COMPETITION'
      AND is_active = TRUE
      AND (p_config_id IS NULL OR config_id = p_config_id)
    ORDER BY config_id DESC
    LIMIT 1;

    IF FOUND THEN
        WITH stu AS (
            SELECT * FROM mv_student_profile_wide WHERE student_id = p_student_id
        ),
        stu_tags AS (
            SELECT
                st.tag_id,
                td.parent_tag_id,
                st.proficiency_score * CASE WHEN st.is_verified THEN 1.00 ELSE 0.70 END AS eff_score
            FROM student_tag st
            JOIN tag_definition td ON td.tag_id = st.tag_id
            WHERE st.student_id = p_student_id
        ),
        fb AS (
            SELECT
                rr.target_competition_id AS competition_id,
                LEAST(20.0, GREATEST(-20.0, COALESCE(SUM(
                    CASE rfl.action_type
                        WHEN 'APPLY'    THEN 12.0
                        WHEN 'FAVORITE' THEN 8.0
                        WHEN 'CLICK'    THEN 2.0
                        WHEN 'DISMISS'  THEN -15.0
                        ELSE 0.0
                    END
                ), 0.0))) AS fb_raw
            FROM rec_result rr
            JOIN rec_feedback_log rfl ON rfl.rec_id = rr.rec_id
            WHERE rr.student_id = p_student_id AND rr.target_type = 'COMPETITION'
            GROUP BY rr.target_competition_id
        ),
        scored AS (
            SELECT
                comp.competition_id,
                comp.comp_name,
                comp.comp_tier,
                ROUND(LEAST(100.00, COALESCE(
                    SUM(
                        ct.tag_weight * COALESCE(
                            (SELECT MAX(st.eff_score) FROM stu_tags st WHERE st.tag_id = ct.tag_id),
                            (SELECT MAX(st.eff_score) * 0.60 FROM stu_tags st WHERE st.parent_tag_id = ct.tag_id),
                            0.0
                        )
                    ) / NULLIF(SUM(ct.tag_weight), 0),
                    0.00
                )), 2) AS tag_match_score,
                STRING_AGG(
                    CASE WHEN EXISTS (SELECT 1 FROM stu_tags st WHERE st.tag_id = ct.tag_id OR st.parent_tag_id = ct.tag_id)
                         THEN td.tag_name END,
                    '、'
                ) AS matched_tags_str,
                stu.course_dim_score      AS academic_score,
                stu.competition_dim_score AS comp_score,
                stu.research_dim_score    AS res_score,
                ROUND(COALESCE(fb.fb_raw, 0.0), 2) AS feedback_adj_raw
            FROM competition comp
            CROSS JOIN stu
            LEFT JOIN competition_tag ct ON ct.competition_id = comp.competition_id
            LEFT JOIN tag_definition td ON td.tag_id = ct.tag_id
            LEFT JOIN fb ON fb.competition_id = comp.competition_id
            WHERE comp.comp_status = 'OPEN'
              AND (comp.min_grade_year IS NULL OR stu.grade_year <= comp.min_grade_year)
            GROUP BY comp.competition_id, comp.comp_name, comp.comp_tier, stu.course_dim_score, stu.competition_dim_score, stu.research_dim_score, fb.fb_raw
        ),
        ranked AS (
            SELECT
                sc.*,
                ROUND(LEAST(100.00, GREATEST(0.00,
                    (
                        v_cfg.w_tag_match    * sc.tag_match_score +
                        v_cfg.w_academic_gpa * sc.academic_score +
                        v_cfg.w_competition  * sc.comp_score +
                        v_cfg.w_research     * sc.res_score
                    ) / (v_cfg.w_tag_match + v_cfg.w_academic_gpa + v_cfg.w_competition + v_cfg.w_research)
                    + v_cfg.w_feedback_adj * sc.feedback_adj_raw
                )), 2) AS final_score
            FROM scored sc
        )
        INSERT INTO rec_result (
            student_id, term_id, config_id, target_type, target_competition_id,
            total_score, rec_rank, score_breakdown, explain_reason, generated_at
        )
        SELECT
            p_student_id,
            p_term_id,
            v_cfg.config_id,
            'COMPETITION',
            rk.competition_id,
            rk.final_score,
            DENSE_RANK() OVER (ORDER BY rk.final_score DESC, rk.tag_match_score DESC, rk.competition_id ASC)::SMALLINT,
            JSONB_BUILD_OBJECT(
                'tag_match_score', rk.tag_match_score,
                'academic_score',  rk.academic_score,
                'competition_score', rk.comp_score,
                'research_score',  rk.res_score,
                'feedback_adj_raw', rk.feedback_adj_raw
            ),
            FORMAT(
                '竞赛【%s（%s）】能力契合度 %s 分；核心匹配技能：[%s]；竞赛积分表现 %s 分。',
                rk.comp_name,
                rk.comp_tier,
                rk.tag_match_score,
                COALESCE(rk.matched_tags_str, '暂无直接重合标签'),
                rk.comp_score
            ),
            NOW()
        FROM ranked rk
        ON CONFLICT (student_id, term_id, target_competition_id) WHERE target_type = 'COMPETITION'
        DO UPDATE SET
            config_id       = EXCLUDED.config_id,
            total_score     = EXCLUDED.total_score,
            rec_rank        = EXCLUDED.rec_rank,
            score_breakdown = EXCLUDED.score_breakdown,
            explain_reason  = EXCLUDED.explain_reason,
            generated_at    = NOW();
    END IF;
END;
$$;

-- 5.4 导师查看学生画像的隐私授权解析函数（支持指定导师优先 + 自动脱敏/隐藏 + 写入审计日志）
CREATE OR REPLACE FUNCTION fn_get_mentor_visible_profile(
    p_mentor_id  BIGINT,
    p_student_id BIGINT,
    p_purpose    VARCHAR(120) DEFAULT '导师浏览学生画像'
)
RETURNS TABLE (
    student_id              BIGINT,
    student_no              VARCHAR(30),
    full_name               VARCHAR(60),
    grade_year              SMALLINT,
    major_track             VARCHAR(60),
    visible_gpa             TEXT,
    visible_credits         TEXT,
    visible_awards          JSONB,
    visible_research        JSONB,
    visible_tags            JSONB,
    visible_email           TEXT,
    visible_phone           TEXT,
    effective_visibility    JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_viewer_user_id BIGINT;
    v_stu            RECORD;
    v_user           RECORD;
    v_vis_basic      VARCHAR(20);
    v_vis_grades     VARCHAR(20);
    v_vis_awards     VARCHAR(20);
    v_vis_research   VARCHAR(20);
    v_vis_tags       VARCHAR(20);
    v_vis_contact    VARCHAR(20);
    v_eff_json       JSONB;
    v_awards_json    JSONB;
    v_research_json  JSONB;
    v_tags_json      JSONB;
BEGIN
    SELECT user_id INTO v_viewer_user_id FROM mentor WHERE mentor_id = p_mentor_id;
    IF v_viewer_user_id IS NULL THEN
        RAISE EXCEPTION '导师 ID=% 不存在', p_mentor_id;
    END IF;

    SELECT * INTO v_stu FROM student WHERE student.student_id = p_student_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION '学生 ID=% 不存在', p_student_id;
    END IF;

    SELECT * INTO v_user FROM sys_user WHERE sys_user.user_id = v_stu.user_id;

    -- 按优先级解析 6 个隐私域：指定导师授权 > ADMIN_ONLY(视为HIDDEN) > ALL_MENTORS > 系统默认等级
    WITH resolved AS (
        SELECT
            ps.scope_code,
            COALESCE(
                (SELECT spg.visibility_level
                 FROM student_privacy_grant spg
                 WHERE spg.student_id = p_student_id
                   AND spg.scope_id = ps.scope_id
                   AND spg.grantee_type = 'SPECIFIC_MENTOR'
                   AND spg.grantee_mentor_id = p_mentor_id
                   AND spg.is_active = TRUE
                   AND (spg.expires_at IS NULL OR spg.expires_at > NOW())
                 LIMIT 1),
                (SELECT 'HIDDEN'::VARCHAR(20)
                 FROM student_privacy_grant spg
                 WHERE spg.student_id = p_student_id
                   AND spg.scope_id = ps.scope_id
                   AND spg.grantee_type = 'ADMIN_ONLY'
                   AND spg.is_active = TRUE
                   AND (spg.expires_at IS NULL OR spg.expires_at > NOW())
                 LIMIT 1),
                (SELECT spg.visibility_level
                 FROM student_privacy_grant spg
                 WHERE spg.student_id = p_student_id
                   AND spg.scope_id = ps.scope_id
                   AND spg.grantee_type = 'ALL_MENTORS'
                   AND spg.is_active = TRUE
                   AND (spg.expires_at IS NULL OR spg.expires_at > NOW())
                 LIMIT 1),
                ps.default_level
            ) AS eff_level
        FROM privacy_scope ps
    )
    SELECT
        MAX(CASE WHEN scope_code = 'BASIC_PROFILE'      THEN eff_level END),
        MAX(CASE WHEN scope_code = 'COURSE_GRADES'      THEN eff_level END),
        MAX(CASE WHEN scope_code = 'COMPETITION_AWARDS' THEN eff_level END),
        MAX(CASE WHEN scope_code = 'RESEARCH_OUTPUTS'   THEN eff_level END),
        MAX(CASE WHEN scope_code = 'TAG_DETAILS'        THEN eff_level END),
        MAX(CASE WHEN scope_code = 'CONTACT_INFO'       THEN eff_level END)
    INTO v_vis_basic, v_vis_grades, v_vis_awards, v_vis_research, v_vis_tags, v_vis_contact
    FROM resolved;

    v_eff_json := JSONB_BUILD_OBJECT(
        'BASIC_PROFILE',      COALESCE(v_vis_basic, 'FULL'),
        'COURSE_GRADES',      COALESCE(v_vis_grades, 'FULL'),
        'COMPETITION_AWARDS', COALESCE(v_vis_awards, 'FULL'),
        'RESEARCH_OUTPUTS',   COALESCE(v_vis_research, 'FULL'),
        'TAG_DETAILS',        COALESCE(v_vis_tags, 'FULL'),
        'CONTACT_INFO',       COALESCE(v_vis_contact, 'MASKED')
    );

    -- 竞赛获奖脱敏/隐藏
    IF v_vis_awards = 'HIDDEN' THEN
        v_awards_json := '[]'::jsonb;
    ELSIF v_vis_awards = 'MASKED' THEN
        SELECT COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('comp_tier', c.comp_tier, 'award_tier', sca.award_tier)), '[]'::jsonb)
        INTO v_awards_json
        FROM student_competition_award sca
        JOIN competition c ON c.competition_id = sca.competition_id
        WHERE sca.student_id = p_student_id;
    ELSE
        SELECT COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('comp_name', c.comp_name, 'comp_tier', c.comp_tier, 'award_tier', sca.award_tier, 'team_role', sca.team_role, 'award_date', sca.award_date)), '[]'::jsonb)
        INTO v_awards_json
        FROM student_competition_award sca
        JOIN competition c ON c.competition_id = sca.competition_id
        WHERE sca.student_id = p_student_id;
    END IF;

    -- 科研成果脱敏/隐藏
    IF v_vis_research = 'HIDDEN' THEN
        v_research_json := '[]'::jsonb;
    ELSIF v_vis_research = 'MASKED' THEN
        SELECT COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('output_type', sro.output_type, 'author_order', sro.author_order)), '[]'::jsonb)
        INTO v_research_json
        FROM student_research_output sro
        WHERE sro.student_id = p_student_id;
    ELSE
        SELECT COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('output_type', sro.output_type, 'output_title', sro.output_title, 'venue_or_pub', sro.venue_or_pub, 'author_order', sro.author_order)), '[]'::jsonb)
        INTO v_research_json
        FROM student_research_output sro
        WHERE sro.student_id = p_student_id;
    END IF;

    -- 标签明细脱敏/隐藏
    IF v_vis_tags = 'HIDDEN' THEN
        v_tags_json := '[]'::jsonb;
    ELSIF v_vis_tags = 'MASKED' THEN
        SELECT COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('tag_name', td.tag_name, 'is_verified', st.is_verified)), '[]'::jsonb)
        INTO v_tags_json
        FROM student_tag st
        JOIN tag_definition td ON td.tag_id = st.tag_id
        WHERE st.student_id = p_student_id;
    ELSE
        SELECT COALESCE(JSONB_AGG(JSONB_BUILD_OBJECT('tag_code', td.tag_code, 'tag_name', td.tag_name, 'proficiency_score', st.proficiency_score, 'is_verified', st.is_verified)), '[]'::jsonb)
        INTO v_tags_json
        FROM student_tag st
        JOIN tag_definition td ON td.tag_id = st.tag_id
        WHERE st.student_id = p_student_id;
    END IF;

    -- 记录画像访问审计日志
    INSERT INTO profile_access_log (
        viewer_user_id,
        student_id,
        accessed_scopes,
        effective_visibility,
        access_purpose,
        accessed_at
    )
    VALUES (
        v_viewer_user_id,
        p_student_id,
        'BASIC_PROFILE,COURSE_GRADES,COMPETITION_AWARDS,RESEARCH_OUTPUTS,TAG_DETAILS,CONTACT_INFO',
        FORMAT('BASIC:%s|GRADES:%s|AWARDS:%s|RESEARCH:%s|TAGS:%s|CONTACT:%s',
               v_vis_basic, v_vis_grades, v_vis_awards, v_vis_research, v_vis_tags, v_vis_contact),
        p_purpose,
        NOW()
    );

    RETURN QUERY
    SELECT
        v_stu.student_id,
        CASE WHEN v_vis_basic = 'HIDDEN' THEN '[已隐藏]'::VARCHAR(30)
             WHEN v_vis_basic = 'MASKED' THEN (LEFT(v_stu.student_no, 4) || '****')::VARCHAR(30)
             ELSE v_stu.student_no END,
        CASE WHEN v_vis_basic = 'HIDDEN' THEN '[匿名学生]'::VARCHAR(60)
             WHEN v_vis_basic = 'MASKED' THEN (LEFT(v_stu.full_name, 1) || '**')::VARCHAR(60)
             ELSE v_stu.full_name END,
        v_stu.grade_year,
        CASE WHEN v_vis_basic = 'HIDDEN' THEN '[已隐藏]'::VARCHAR(60)
             ELSE v_stu.major_track END,
        CASE v_vis_grades
            WHEN 'FULL'   THEN TO_CHAR(v_stu.cumulative_gpa, 'FM90.00')
            WHEN 'MASKED' THEN CASE WHEN v_stu.cumulative_gpa >= 3.70 THEN 'GPA>=3.70 (脱敏分段)' ELSE 'GPA<3.70 (脱敏分段)' END
            ELSE '[已隐藏]'
        END,
        CASE v_vis_grades
            WHEN 'FULL'   THEN TO_CHAR(v_stu.total_credits, 'FM990.0')
            WHEN 'MASKED' THEN '[已脱敏]'
            ELSE '[已隐藏]'
        END,
        v_awards_json,
        v_research_json,
        v_tags_json,
        CASE v_vis_contact
            WHEN 'FULL'   THEN v_user.email::TEXT
            WHEN 'MASKED' THEN REGEXP_REPLACE(v_user.email, '(^.).*(@.*$)', '\1***\2')
            ELSE '[已隐藏]'
        END,
        CASE v_vis_contact
            WHEN 'FULL'   THEN COALESCE(v_user.phone, '未填写')::TEXT
            WHEN 'MASKED' THEN CASE WHEN v_user.phone IS NULL THEN '未填写' ELSE REGEXP_REPLACE(v_user.phone, '(\d{3})\d{4}(\d{4})', '\1****\2') END
            ELSE '[已隐藏]'
        END,
        v_eff_json;
END;
$$;
