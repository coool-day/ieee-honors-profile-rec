-- ============================================================================
-- 选题 12：IEEE 荣誉班学生画像与科研推荐系统
-- 文件：03_seed_and_verify_pgsql.sql
-- 目标 DBMS：PostgreSQL 18
-- 说明：
--   1. 插入贴近 IEEE 荣誉班真实场景的测试数据（全程通过业务唯一键关联，不硬编码自增 ID）；
--   2. 自动验证核心触发器、物化视图、学期快照、推荐打分与反馈闭环、隐私授权脱敏与审计日志。
-- ============================================================================

-- ============================================================================
-- 第一部分：初始化基础种子数据（可在干净库上按顺序一次性执行）
-- ============================================================================

-- 1. 学期
INSERT INTO academic_term (term_code, term_name, start_date, end_date, is_current) VALUES
('2024-FALL',   '2024-2025学年秋季学期', DATE '2024-09-02', DATE '2025-01-12', FALSE),
('2025-SPRING', '2024-2025学年春季学期', DATE '2025-02-24', DATE '2025-07-06', FALSE),
('2025-FALL',   '2025-2026学年秋季学期', DATE '2025-09-01', DATE '2026-01-18', FALSE),
('2026-SPRING', '2025-2026学年春季学期', DATE '2026-02-23', DATE '2026-07-05', TRUE);

-- 2. 系统账号（1 管理员 + 4 导师 + 6 学生）
INSERT INTO sys_user (username, password_hash, user_role, email, phone, account_status) VALUES
('admin_chen',  '$2b$12$demo_hash_admin_chen',  'ADMIN',   'chen.admin@ieee.edu.cn',  '13800001001', 'ACTIVE'),
('prof_zhang',  '$2b$12$demo_hash_prof_zhang',  'MENTOR',  'zhang.ai@ieee.edu.cn',    '13800002001', 'ACTIVE'),
('prof_li',     '$2b$12$demo_hash_prof_li',     'MENTOR',  'li.sys@ieee.edu.cn',      '13800002002', 'ACTIVE'),
('prof_wang',   '$2b$12$demo_hash_prof_wang',   'MENTOR',  'wang.sec@ieee.edu.cn',    '13800002003', 'ACTIVE'),
('prof_zhao',   '$2b$12$demo_hash_prof_zhao',   'MENTOR',  'zhao.rob@ieee.edu.cn',    '13800002004', 'ACTIVE'),
('stu_lu',     '$2b$12$demo_hash_stu_lu',     'STUDENT', 'lumy@ieee.edu.cn',       '13912345601', 'ACTIVE'),
('stu_lin',     '$2b$12$demo_hash_stu_lin',     'STUDENT', 'linyx@ieee.edu.cn',       '13912345602', 'ACTIVE'),
('stu_wu',      '$2b$12$demo_hash_stu_wu',      'STUDENT', 'wuhy@ieee.edu.cn',        '13912345603', 'ACTIVE'),
('stu_zhou',    '$2b$12$demo_hash_stu_zhou',    'STUDENT', 'zhoukr@ieee.edu.cn',      '13912345604', 'ACTIVE'),
('stu_xu',      '$2b$12$demo_hash_stu_xu',      'STUDENT', 'xujw@ieee.edu.cn',        '13912345605', 'ACTIVE'),
('stu_he',      '$2b$12$demo_hash_stu_he',      'STUDENT', 'hezy@ieee.edu.cn',        '13912345606', 'ACTIVE');

-- 3. 管理员档案
INSERT INTO academic_admin (user_id, staff_no, full_name, office_name, responsibility)
SELECT user_id, 'ADM202501', '陈老师', 'IEEE荣誉班学业发展中心', '标签审核、推荐参数配置与学业评价'
FROM sys_user WHERE username = 'admin_chen';

-- 4. 导师档案
INSERT INTO mentor (user_id, staff_no, full_name, title, department, lab_name, research_summary, max_mentee_quota, current_mentee_count, is_accepting)
VALUES
((SELECT user_id FROM sys_user WHERE username = 'prof_zhang'), 'T201801', '张教授', '教授/博导', '计算机科学与技术系', '智能计算与大模型实验室', '聚焦大语言模型推理优化、多模态图神经网络与可信AI。', 6, 2, TRUE),
((SELECT user_id FROM sys_user WHERE username = 'prof_li'),    'T201905', '李副教授', '副教授', '计算机科学与技术系', '隐私计算与分布式系统组', '专注于三方安全计算（3PC）、密态图学习与高性能分布式系统。', 5, 1, TRUE),
((SELECT user_id FROM sys_user WHERE username = 'prof_wang'),  'T202011', '王教授', '教授', '网络空间安全系', '应用密码与系统安全实验室', '研究后量子密码、联邦学习隐私保护与智能合约形式化验证。', 4, 2, TRUE),
((SELECT user_id FROM sys_user WHERE username = 'prof_zhao'),  'T202108', '赵研究员', '特聘研究员', '电子与信息工程系', '具身智能与边缘计算实验室', '面向机器人控制、嵌入式视觉SLAM与低功耗端侧芯片协同设计。', 4, 1, TRUE);

-- 5. 学生档案
INSERT INTO student (user_id, student_no, full_name, grade_year, major_track, class_name, bio) VALUES
((SELECT user_id FROM sys_user WHERE username = 'stu_lu'),  '2024010001', '陆明远', 2024, '计算机与人工智能方向', 'IEEE2401', '对隐私计算、图神经网络与系统架构有浓厚兴趣。'),
((SELECT user_id FROM sys_user WHERE username = 'stu_lin'),  '2024010002', '林雨桐', 2024, '计算机与人工智能方向', 'IEEE2401', '主攻大语言模型对齐与多智能体协同。'),
((SELECT user_id FROM sys_user WHERE username = 'stu_wu'),   '2024010003', '吴浩宇', 2024, '网络与系统安全方向',   'IEEE2401', '擅长C++/Rust系统开发与CTF密码学方向。'),
((SELECT user_id FROM sys_user WHERE username = 'stu_zhou'), '2023010004', '周可欣', 2023, '电子信息与机器人方向', 'IEEE2301', '参与多项机器人竞赛与FPGA加速项目。'),
((SELECT user_id FROM sys_user WHERE username = 'stu_xu'),   '2023010005', '徐嘉伟', 2023, '计算机与人工智能方向', 'IEEE2301', '发表CCF-B论文1篇，准备直博申请。'),
((SELECT user_id FROM sys_user WHERE username = 'stu_he'),   '2025010006', '何致远', 2025, '计算机与人工智能方向', 'IEEE2501', '大一新生，数学基础扎实，正在寻找入门科研课题。');

-- 6. 课程与成绩（写入后将由 trg_course_record_sync_gpa 自动更新 cumulative_gpa 与 total_credits）
INSERT INTO course (course_code, course_name, course_category, credits, department) VALUES
('IEEE201', '数据结构与算法（荣誉）', 'HONORS',   4.0, '计算机科学与技术系'),
('IEEE202', '数据库系统原理与设计',   'CORE',     3.5, '计算机科学与技术系'),
('IEEE301', '机器学习与统计推断',     'HONORS',   4.0, '计算机科学与技术系'),
('IEEE302', '现代密码学与隐私计算',   'ELECTIVE', 3.0, '网络空间安全系'),
('IEEE303', '操作系统与分布式架构',   'CORE',     4.0, '计算机科学与技术系'),
('IEEE304', '机器人感知与嵌入式控制', 'PRACTICE', 3.0, '电子与信息工程系'),
('IEEE101', '程序设计与离散数学',     'CORE',     4.0, '计算机科学与技术系'),
('IEEE102', '线性代数与概率统计（荣誉）', 'HONORS', 4.0, '计算机科学与技术系');

INSERT INTO student_course_record (student_id, course_id, term_id, numeric_score, grade_point, is_passed) VALUES
-- 陆明远：成绩优秀
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT course_id FROM course WHERE course_code='IEEE101'), (SELECT term_id FROM academic_term WHERE term_code='2024-FALL'), 92.0, 4.08, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT course_id FROM course WHERE course_code='IEEE102'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 96.3, 4.30, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT course_id FROM course WHERE course_code='IEEE201'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 95.0, 4.30, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT course_id FROM course WHERE course_code='IEEE202'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'),   94.0, 4.20, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT course_id FROM course WHERE course_code='IEEE301'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'),   92.0, 4.00, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT course_id FROM course WHERE course_code='IEEE302'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'),   96.0, 4.30, TRUE),
-- 林雨桐
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT course_id FROM course WHERE course_code='IEEE101'), (SELECT term_id FROM academic_term WHERE term_code='2024-FALL'), 95.0, 4.30, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT course_id FROM course WHERE course_code='IEEE102'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 92.0, 4.00, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT course_id FROM course WHERE course_code='IEEE303'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'), 94.0, 4.20, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT course_id FROM course WHERE course_code='IEEE201'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 91.0, 4.00, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT course_id FROM course WHERE course_code='IEEE301'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'),   94.0, 4.20, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT course_id FROM course WHERE course_code='IEEE202'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'),   88.0, 3.70, TRUE),
-- 吴浩宇
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT course_id FROM course WHERE course_code='IEEE101'), (SELECT term_id FROM academic_term WHERE term_code='2024-FALL'), 90.0, 3.90, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT course_id FROM course WHERE course_code='IEEE202'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'), 91.0, 4.00, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT course_id FROM course WHERE course_code='IEEE201'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 89.0, 3.80, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT course_id FROM course WHERE course_code='IEEE302'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'),   95.0, 4.30, TRUE),
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT course_id FROM course WHERE course_code='IEEE303'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'),   93.0, 4.10, TRUE),
-- 周可欣
((SELECT student_id FROM student WHERE student_no='2023010004'), (SELECT course_id FROM course WHERE course_code='IEEE202'), (SELECT term_id FROM academic_term WHERE term_code='2024-FALL'), 83.0, 3.30, TRUE),
((SELECT student_id FROM student WHERE student_no='2023010004'), (SELECT course_id FROM course WHERE course_code='IEEE303'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'), 93.0, 4.10, TRUE),
((SELECT student_id FROM student WHERE student_no='2023010004'), (SELECT course_id FROM course WHERE course_code='IEEE201'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 87.0, 3.70, TRUE),
((SELECT student_id FROM student WHERE student_no='2023010004'), (SELECT course_id FROM course WHERE course_code='IEEE304'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'),   96.0, 4.30, TRUE),
-- 徐嘉伟
((SELECT student_id FROM student WHERE student_no='2023010005'), (SELECT course_id FROM course WHERE course_code='IEEE201'), (SELECT term_id FROM academic_term WHERE term_code='2024-FALL'), 92.0, 4.00, TRUE),
((SELECT student_id FROM student WHERE student_no='2023010005'), (SELECT course_id FROM course WHERE course_code='IEEE302'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'), 95.0, 4.30, TRUE),
((SELECT student_id FROM student WHERE student_no='2023010005'), (SELECT course_id FROM course WHERE course_code='IEEE301'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 95.0, 4.30, TRUE),
((SELECT student_id FROM student WHERE student_no='2023010005'), (SELECT course_id FROM course WHERE course_code='IEEE303'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'),   92.0, 4.00, TRUE),
-- 何致远
((SELECT student_id FROM student WHERE student_no='2025010006'), (SELECT course_id FROM course WHERE course_code='IEEE101'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'), 88.0, 3.70, TRUE),
((SELECT student_id FROM student WHERE student_no='2025010006'), (SELECT course_id FROM course WHERE course_code='IEEE102'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'), 91.0, 4.00, TRUE),
((SELECT student_id FROM student WHERE student_no='2025010006'), (SELECT course_id FROM course WHERE course_code='IEEE201'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'),   86.0, 3.60, TRUE);

-- 7. 学科竞赛与获奖
INSERT INTO competition (comp_code, comp_name, comp_tier, organizer, min_grade_year, reg_deadline, comp_status, description) VALUES
('IEEE-FRESHMAN-24', '校级程序设计新星赛', 'SCHOOL', '计算机科学与技术系', 2024, DATE '2024-11-10', 'CLOSED', '新生程序设计实践。'),
('PROV-ALGO-25', '省级大学生算法设计与建模竞赛', 'PROVINCIAL', '省计算机学会', 2024, DATE '2025-04-20', 'CLOSED', '算法与建模综合实践。'),
('ICPC-EC',   'ICPC 国际大学生程序设计竞赛亚洲区域赛', 'INTERNATIONAL', 'ICPC Foundation', 2025, DATE '2026-04-30', 'OPEN', '算法与高强度编程团队竞赛。'),
('CISCN-26',  '全国大学生信息安全竞赛（作品赛）',      'NATIONAL',      '教育部教指委',     2025, DATE '2026-05-15', 'OPEN', '聚焦隐私计算、密码应用与系统安全作品研发。'),
('MCM-ICM',   '美国大学生数学建模竞赛',                'INTERNATIONAL', 'COMAP',           2025, DATE '2026-02-10', 'OPEN', '跨学科数学建模与英文学术写作竞赛。'),
('ROBOCON',   '全国大学生机器人大赛 ROBOCON',          'NATIONAL',      '共青团中央',       2025, DATE '2026-04-01', 'OPEN', '面向机器人控制、机器视觉与硬件协同工程挑战。');

INSERT INTO student_competition_award (student_id, competition_id, term_id, award_tier, team_role, award_score, award_date, verified_by) VALUES
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT competition_id FROM competition WHERE comp_code='IEEE-FRESHMAN-24'), (SELECT term_id FROM academic_term WHERE term_code='2024-FALL'), 'THIRD', 'MEMBER', 20.0, DATE '2024-12-08', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT competition_id FROM competition WHERE comp_code='IEEE-FRESHMAN-24'), (SELECT term_id FROM academic_term WHERE term_code='2024-FALL'), 'SECOND', 'CORE', 35.0, DATE '2024-12-08', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT competition_id FROM competition WHERE comp_code='IEEE-FRESHMAN-24'), (SELECT term_id FROM academic_term WHERE term_code='2024-FALL'), 'FIRST', 'CAPTAIN', 44.0, DATE '2024-12-08', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT competition_id FROM competition WHERE comp_code='PROV-ALGO-25'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 'THIRD', 'CORE', 20.0, DATE '2025-05-18', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT competition_id FROM competition WHERE comp_code='PROV-ALGO-25'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 'SECOND', 'CORE', 30.0, DATE '2025-05-18', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2023010004'), (SELECT competition_id FROM competition WHERE comp_code='PROV-ALGO-25'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 'SECOND', 'CORE', 38.0, DATE '2025-05-18', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2023010005'), (SELECT competition_id FROM competition WHERE comp_code='PROV-ALGO-25'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 'FIRST', 'CAPTAIN', 40.0, DATE '2025-05-18', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT competition_id FROM competition WHERE comp_code='ICPC-EC'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'), 'FIRST', 'CORE', 66.0, DATE '2025-11-22', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT competition_id FROM competition WHERE comp_code='CISCN-26'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'), 'FIRST', 'CAPTAIN', 90.0, DATE '2025-11-10', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2023010004'), (SELECT competition_id FROM competition WHERE comp_code='ROBOCON'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'), 'SECOND', 'CORE', 82.0, DATE '2025-10-25', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT competition_id FROM competition WHERE comp_code='MCM-ICM'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'), 'FIRST', 'CAPTAIN', 60.0, DATE '2026-04-18', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT student_id FROM student WHERE student_no='2023010005'), (SELECT competition_id FROM competition WHERE comp_code='MCM-ICM'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'), 'GRAND', 'CAPTAIN', 72.0, DATE '2026-04-18', (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501'));

-- 8. 科研课题与学生科研成果
INSERT INTO research_project (project_code, mentor_id, project_title, project_level, required_gpa, recruit_quota, project_status, start_date, summary) VALUES
('PRJ-MPC-GNN', (SELECT mentor_id FROM mentor WHERE staff_no='T201905'), '基于三方安全计算的密态图神经网络训练加速', 'NATIONAL',     3.50, 2, 'RECRUITING', DATE '2025-09-15', '研究环上秘密共享与异构图消息传递的高效协议。'),
('PRJ-LLM-RAG', (SELECT mentor_id FROM mentor WHERE staff_no='T201801'), '面向科学文献的多智能体检索增强推理框架',   'PROVINCIAL',   3.40, 3, 'RECRUITING', DATE '2025-10-01', '构建可验证、低幻觉的学科知识图谱与长上下文推理系统。'),
('PRJ-FED-SEC', (SELECT mentor_id FROM mentor WHERE staff_no='T202011'), '抗投毒与差分隐私保护的联邦图学习机制',     'NATIONAL',     3.60, 2, 'RECRUITING', DATE '2025-09-20', '解决非独立同分布场景下的梯度泄露与拜占庭鲁棒性问题。'),
('PRJ-EMB-SLAM',(SELECT mentor_id FROM mentor WHERE staff_no='T202108'), '轻量化具身机器人视觉-惯性紧耦合导航系统', 'INDUSTRY',     3.20, 2, 'RECRUITING', DATE '2025-10-10', '面向端侧算力受限平台的实时语义建图与路径规划。'),
('PRJ-SYS-KV',  (SELECT mentor_id FROM mentor WHERE staff_no='T201905'), 'RDMA 加速的分布式事务键值存储引擎',       'LAB_INTERNAL', 3.30, 1, 'ACTIVE',     DATE '2025-03-01', '探索持久化内存与零拷贝网络通信优化。');

INSERT INTO student_research_output (student_id, project_id, term_id, output_type, output_title, venue_or_pub, author_order, quality_score, verified_by) VALUES
((SELECT student_id FROM student WHERE student_no='2023010005'), (SELECT project_id FROM research_project WHERE project_code='PRJ-SYS-KV'), (SELECT term_id FROM academic_term WHERE term_code='2025-SPRING'), 'PROJECT_REPORT', '事务存储实验数据采集与复现', '实验室阶段报告', 2, 32.0, (SELECT mentor_id FROM mentor WHERE staff_no='T201905')),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT project_id FROM research_project WHERE project_code='PRJ-MPC-GNN'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'), 'PROJECT_REPORT', '图采样原型的性能基线测试', '实验室阶段报告', 2, 48.0, (SELECT mentor_id FROM mentor WHERE staff_no='T201905')),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT project_id FROM research_project WHERE project_code='PRJ-LLM-RAG'), (SELECT term_id FROM academic_term WHERE term_code='2025-FALL'), 'PROJECT_REPORT', '文献检索评测集标注与复核', '实验室阶段报告', 3, 52.0, (SELECT mentor_id FROM mentor WHERE staff_no='T201801')),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT project_id FROM research_project WHERE project_code='PRJ-LLM-RAG'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'), 'PROJECT_REPORT', '多智能体协作检索的消融实验', '实验室阶段报告', 1, 60.0, (SELECT mentor_id FROM mentor WHERE staff_no='T201801')),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT project_id FROM research_project WHERE project_code='PRJ-MPC-GNN'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'),   'PROJECT_REPORT', '高效3PC密态矩阵乘与异构图采样原型实现', 'IEEE荣誉班中期科研报告', 1, 50.0, (SELECT mentor_id FROM mentor WHERE staff_no='T201905')),
((SELECT student_id FROM student WHERE student_no='2023010005'), (SELECT project_id FROM research_project WHERE project_code='PRJ-LLM-RAG'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'),   'PAPER',          'Verifiable Multi-Hop Scientific Reasoning with Tool-Augmented Agents', 'EMNLP Findings (CCF-B)', 1, 71.0, (SELECT mentor_id FROM mentor WHERE staff_no='T201801')),
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT project_id FROM research_project WHERE project_code='PRJ-FED-SEC'), (SELECT term_id FROM academic_term WHERE term_code='2026-SPRING'),   'OPEN_SOURCE',    'Rust-MPC-Toolkit: 面向安全的向量秘密共享开源库', 'GitHub (180+ Stars)', 1, 84.0, (SELECT mentor_id FROM mentor WHERE staff_no='T202011'));

-- 9. 四大标签分类与三层标签定义树
INSERT INTO tag_category (category_code, category_name, base_weight, description) VALUES
('COURSE',      '课程与基础素养', 1.00, '核心课程、荣誉课程与数理基础能力维度'),
('SKILL',       '工程与技术技能', 1.20, '编程语言、AI框架、系统开发与硬件工程能力'),
('COMPETITION', '学科竞赛能力',   1.10, '算法竞赛、信息安全、数学建模与机器人竞赛标签'),
('RESEARCH',    '科研方向领域',   1.30, '大模型、隐私计算、图学习、系统安全与具身智能方向');

-- 一级根标签
INSERT INTO tag_definition (category_id, parent_tag_id, tag_code, tag_name, tag_level, created_by) VALUES
((SELECT category_id FROM tag_category WHERE category_code='SKILL'),       NULL, 'SKILL_PROG',  '系统与工程编程',     1, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='SKILL'),       NULL, 'SKILL_AI_FW', '人工智能与数据框架', 1, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'),    NULL, 'RES_AI',      '人工智能与大模型',   1, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'),    NULL, 'RES_SEC',     '隐私计算与系统安全', 1, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'),    NULL, 'RES_ROBOT',   '具身智能与嵌入式',   1, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='COMPETITION'), NULL, 'COMP_ALGO',   '算法设计与数学建模', 1, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501'));

-- 二级子标签
INSERT INTO tag_definition (category_id, parent_tag_id, tag_code, tag_name, tag_level, created_by) VALUES
((SELECT category_id FROM tag_category WHERE category_code='SKILL'),    (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_PROG'),  'SKILL_CPP_RUST', 'C++ / Rust 高性能编程', 2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='SKILL'),    (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_PROG'),  'SKILL_PG_DB',    'PostgreSQL 与数据建模',  2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='SKILL'),    (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_AI_FW'), 'SKILL_PYTORCH',  'PyTorch 深度学习',      2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_AI'),      'RES_GNN',        '图神经网络 (GNN)',       2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_AI'),      'RES_LLM',        '大语言模型与RAG',        2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_SEC'),     'RES_MPC',        '安全多方计算 (MPC)',     2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_SEC'),     'RES_FED_PRIV',   '联邦学习与差分隐私',     2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_ROBOT'),   'RES_SLAM',       '视觉SLAM与控制',         2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501'));

-- 三级孙标签（演示三层递归展开与父标签模糊匹配）
INSERT INTO tag_definition (category_id, parent_tag_id, tag_code, tag_name, tag_level, created_by) VALUES
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_MPC'), 'RES_3PC_GRAPH', '三方安全计算图学习', 3, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='RESEARCH'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_LLM'), 'RES_LLM_AGENT', '多智能体协作推理',   3, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501'));

-- 课程标签（先建根节点，再引用其主键）
INSERT INTO tag_definition (category_id, parent_tag_id, tag_code, tag_name, tag_level, created_by) VALUES
((SELECT category_id FROM tag_category WHERE category_code='COURSE'), NULL, 'COURSE_FOUND', '核心课程', 1, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501'));

INSERT INTO tag_definition (category_id, parent_tag_id, tag_code, tag_name, tag_level, created_by) VALUES
((SELECT category_id FROM tag_category WHERE category_code='COURSE'), (SELECT tag_id FROM tag_definition WHERE tag_code='COURSE_FOUND'), 'COURSE_ALGO_HONORS', '算法设计与分析（荣誉）', 2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
((SELECT category_id FROM tag_category WHERE category_code='COURSE'), (SELECT tag_id FROM tag_definition WHERE tag_code='COURSE_FOUND'), 'COURSE_DB_SYS', '数据库系统', 2, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501'));

-- 10. 学生、导师、课题、竞赛标签关联
INSERT INTO student_tag (student_id, tag_id, source_type, proficiency_score, is_verified, verified_at) VALUES
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_PYTORCH'),  'MENTOR_ENDORSED', 90.0, TRUE, '2025-12-10 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_CPP_RUST'), 'SYSTEM_DERIVED',  86.0, TRUE, '2025-06-15 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_GNN'),        'MENTOR_ENDORSED', 88.0, TRUE, '2025-12-10 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_3PC_GRAPH'),  'MENTOR_ENDORSED', 92.0, TRUE, '2026-04-10 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT tag_id FROM tag_definition WHERE tag_code='COMP_ALGO'),      'SYSTEM_DERIVED',  85.0, TRUE, '2024-12-20 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_PYTORCH'),  'MENTOR_ENDORSED', 92.0, TRUE, '2025-06-15 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2024010002'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_LLM_AGENT'),  'MENTOR_ENDORSED', 91.0, TRUE, '2026-04-10 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_CPP_RUST'), 'MENTOR_ENDORSED', 94.0, TRUE, '2025-06-15 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2024010003'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_MPC'),        'ADMIN_ASSIGNED',  88.0, TRUE, '2025-12-10 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2023010004'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_SLAM'),       'MENTOR_ENDORSED', 93.0, TRUE, '2025-12-10 10:00:00+08'),
((SELECT student_id FROM student WHERE student_no='2023010005'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_LLM'),        'MENTOR_ENDORSED', 96.0, TRUE, '2025-06-15 10:00:00+08');

INSERT INTO mentor_tag (mentor_id, tag_id, tag_weight) VALUES
((SELECT mentor_id FROM mentor WHERE staff_no='T201801'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_LLM'),       1.80),
((SELECT mentor_id FROM mentor WHERE staff_no='T201801'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_GNN'),       1.30),
((SELECT mentor_id FROM mentor WHERE staff_no='T201801'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_PYTORCH'), 1.10),
((SELECT mentor_id FROM mentor WHERE staff_no='T201905'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_MPC'),       2.00),
((SELECT mentor_id FROM mentor WHERE staff_no='T201905'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_GNN'),       1.50),
((SELECT mentor_id FROM mentor WHERE staff_no='T201905'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_CPP_RUST'),1.20),
((SELECT mentor_id FROM mentor WHERE staff_no='T202011'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_FED_PRIV'),  1.80),
((SELECT mentor_id FROM mentor WHERE staff_no='T202011'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_MPC'),       1.30),
((SELECT mentor_id FROM mentor WHERE staff_no='T202108'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_SLAM'),      2.00),
((SELECT mentor_id FROM mentor WHERE staff_no='T202108'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_CPP_RUST'),1.30);

INSERT INTO project_tag (project_id, tag_id, tag_weight, is_mandatory) VALUES
((SELECT project_id FROM research_project WHERE project_code='PRJ-MPC-GNN'),  (SELECT tag_id FROM tag_definition WHERE tag_code='RES_3PC_GRAPH'),  2.00, TRUE),
((SELECT project_id FROM research_project WHERE project_code='PRJ-MPC-GNN'),  (SELECT tag_id FROM tag_definition WHERE tag_code='RES_GNN'),        1.50, FALSE),
((SELECT project_id FROM research_project WHERE project_code='PRJ-MPC-GNN'),  (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_PYTORCH'),  1.20, TRUE),
((SELECT project_id FROM research_project WHERE project_code='PRJ-LLM-RAG'),  (SELECT tag_id FROM tag_definition WHERE tag_code='RES_LLM_AGENT'),  2.00, TRUE),
((SELECT project_id FROM research_project WHERE project_code='PRJ-LLM-RAG'),  (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_PYTORCH'),  1.30, TRUE),
((SELECT project_id FROM research_project WHERE project_code='PRJ-FED-SEC'),  (SELECT tag_id FROM tag_definition WHERE tag_code='RES_FED_PRIV'),   1.80, TRUE),
((SELECT project_id FROM research_project WHERE project_code='PRJ-FED-SEC'),  (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_CPP_RUST'), 1.20, FALSE),
((SELECT project_id FROM research_project WHERE project_code='PRJ-EMB-SLAM'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_SLAM'),       2.00, TRUE),
((SELECT project_id FROM research_project WHERE project_code='PRJ-EMB-SLAM'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_CPP_RUST'), 1.50, TRUE);

INSERT INTO competition_tag (competition_id, tag_id, tag_weight) VALUES
((SELECT competition_id FROM competition WHERE comp_code='ICPC-EC'),  (SELECT tag_id FROM tag_definition WHERE tag_code='COMP_ALGO'),      2.00),
((SELECT competition_id FROM competition WHERE comp_code='ICPC-EC'),  (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_CPP_RUST'), 1.50),
((SELECT competition_id FROM competition WHERE comp_code='CISCN-26'), (SELECT tag_id FROM tag_definition WHERE tag_code='RES_MPC'),        1.80),
((SELECT competition_id FROM competition WHERE comp_code='CISCN-26'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_CPP_RUST'), 1.30),
((SELECT competition_id FROM competition WHERE comp_code='MCM-ICM'),  (SELECT tag_id FROM tag_definition WHERE tag_code='COMP_ALGO'),      1.60),
((SELECT competition_id FROM competition WHERE comp_code='MCM-ICM'),  (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_PYTORCH'),  1.20),
((SELECT competition_id FROM competition WHERE comp_code='ROBOCON'),  (SELECT tag_id FROM tag_definition WHERE tag_code='RES_SLAM'),       1.90),
((SELECT competition_id FROM competition WHERE comp_code='ROBOCON'),  (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_CPP_RUST'), 1.40);

-- 11. 待审核标签申请单（2 条 PENDING，后续验证审核流转触发器）
INSERT INTO tag_audit_request (student_id, tag_id, claimed_score, evidence_desc, evidence_url, audit_status) VALUES
((SELECT student_id FROM student WHERE student_no='2024010001'), (SELECT tag_id FROM tag_definition WHERE tag_code='SKILL_PG_DB'), 93.0, '独立完成IEEE荣誉班学生画像与推荐系统PostgreSQL 3NF建模及物化视图/存储过程开发。', 'https://gitee.com/ieee-honor/lab4-demo', 'PENDING'),
((SELECT student_id FROM student WHERE student_no='2025010006'), (SELECT tag_id FROM tag_definition WHERE tag_code='COMP_ALGO'),   78.0, '通过新生算法选拔赛并完成LeetCode周赛前15%证明。', 'https://example.org/cert/2025010006', 'PENDING');

-- 两份课程认证按荣誉算法课成绩核定，审核触发器写入已认证的 student_tag。
INSERT INTO tag_audit_request (student_id, tag_id, claimed_score, evidence_desc)
SELECT s.student_id, td.tag_id, r.numeric_score, '荣誉课程成绩：' || c.course_name
FROM student_course_record r
JOIN course c ON c.course_id = r.course_id
JOIN student s ON s.student_id = r.student_id
JOIN tag_definition td ON td.tag_code = 'COURSE_ALGO_HONORS'
WHERE c.course_code = 'IEEE201' AND s.student_no IN ('2024010001', '2025010006')
ORDER BY s.student_id;

UPDATE tag_audit_request
SET audit_status = 'APPROVED',
    reviewer_user_id = (SELECT user_id FROM academic_admin WHERE staff_no='ADM202501')
WHERE tag_id = (SELECT tag_id FROM tag_definition WHERE tag_code='COURSE_ALGO_HONORS')
  AND audit_status = 'PENDING';

-- 认证时间取实际修课学期，避免用脚本运行时间回填历史。
UPDATE student_tag
SET verified_at = CASE WHEN student_id = (SELECT student_id FROM student WHERE student_no='2024010001')
    THEN '2025-06-20 10:00:00+08' WHEN student_id = (SELECT student_id FROM student WHERE student_no='2025010006')
    THEN '2026-01-10 10:00:00+08' ELSE verified_at END
WHERE tag_id = (SELECT tag_id FROM tag_definition WHERE tag_code='COURSE_ALGO_HONORS');

-- 12. 推荐权重配置（3 类目标各 1 套默认启用权重）
INSERT INTO rec_weight_config (config_name, target_type, w_tag_match, w_academic_gpa, w_competition, w_research, w_feedback_adj, is_active, updated_by) VALUES
('导师匹配标准配置 v1', 'MENTOR',      0.45, 0.25, 0.10, 0.20, 0.15, TRUE, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
('科研课题推荐配置 v1', 'PROJECT',     0.50, 0.25, 0.10, 0.15, 0.15, TRUE, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501')),
('学科竞赛推荐配置 v1', 'COMPETITION', 0.45, 0.20, 0.25, 0.10, 0.15, TRUE, (SELECT admin_id FROM academic_admin WHERE staff_no='ADM202501'));

-- 13. 隐私域字典与示例授权规则
INSERT INTO privacy_scope (scope_code, scope_name, default_level, description) VALUES
('BASIC_PROFILE',      '基础学籍档案', 'FULL',   '学号、姓名、年级、专业方向'),
('COURSE_GRADES',      '课程成绩与GPA','FULL',   '累计GPA、已修学分与课程明细'),
('COMPETITION_AWARDS', '学科竞赛获奖', 'FULL',   '竞赛级别、获奖等级与团队角色'),
('RESEARCH_OUTPUTS',   '科研经历成果', 'FULL',   '参与课题、论文与开源贡献'),
('TAG_DETAILS',        '能力标签明细', 'FULL',   '标签名称、熟练度分值与认证状态'),
('CONTACT_INFO',       '个人联系方式', 'MASKED', '邮箱与手机号（默认脱敏展示）');

-- 陆明远默认对李副教授开放全部联系方式，对其余导师遵循系统默认（联系方式脱敏）
INSERT INTO student_privacy_grant (student_id, scope_id, grantee_type, grantee_mentor_id, visibility_level, is_active) VALUES
((SELECT student_id FROM student WHERE student_no='2024010001'),
 (SELECT scope_id FROM privacy_scope WHERE scope_code='CONTACT_INFO'),
 'SPECIFIC_MENTOR',
 (SELECT mentor_id FROM mentor WHERE staff_no='T201905'),
 'FULL',
 TRUE);

-- ============================================================================
-- 第二部分：自动化功能与闭环验证（逐项测试 7 大核心能力）
-- ============================================================================

-- 验证 (a)：检查成绩触发器自动同步后的学生累计 GPA 与学分
SELECT student_no, full_name, cumulative_gpa, total_credits
FROM student
ORDER BY cumulative_gpa DESC;

-- 验证 (b)：管理员审核通过陆明远申报的 SKILL_PG_DB 标签，触发器应自动写入并认证 student_tag
UPDATE tag_audit_request
SET
    audit_status     = 'APPROVED',
    reviewer_user_id = (SELECT user_id FROM sys_user WHERE username = 'admin_chen'),
    approved_score   = 95.0,
    review_comment   = '数据库建模与 SQL 实现质量优秀，予以认证通过。'
WHERE student_id = (SELECT student_id FROM student WHERE student_no = '2024010001')
  AND tag_id     = (SELECT tag_id FROM tag_definition WHERE tag_code = 'SKILL_PG_DB')
  AND audit_status = 'PENDING';

SELECT s.student_no, td.tag_code, st.source_type, st.proficiency_score, st.is_verified, st.verified_at
FROM student_tag st
JOIN student s ON s.student_id = st.student_id
JOIN tag_definition td ON td.tag_id = st.tag_id
WHERE s.student_no = '2024010001' AND td.tag_code = 'SKILL_PG_DB';

-- 验证 (c)：调用存储过程刷新画像宽表物化视图，并查看递归标签树与宽表结果
CALL sp_refresh_profile_wide();

SELECT tag_id, category_code, tag_level, depth, full_path
FROM v_tag_hierarchy
ORDER BY category_code, full_path;

SELECT student_no, full_name, cumulative_gpa,
       course_dim_score, skill_dim_score, competition_dim_score, research_dim_score,
       composite_profile_score, top_tags_json
FROM mv_student_profile_wide
ORDER BY composite_profile_score DESC;

-- 验证 (d)：按时间回放四学期事实，逐期生成累计画像。默认初始化也执行此块。
DO $replay$
DECLARE
    term RECORD;
    fact TEXT;
    facts TEXT[] := ARRAY['student_course_record', 'student_competition_award',
                          'student_research_output', 'student_tag'];
    remaining BOOLEAN;
BEGIN
    FOREACH fact IN ARRAY facts LOOP
        EXECUTE format('CREATE TEMP TABLE held_%I ON COMMIT DROP AS
            WITH moved AS (DELETE FROM %I RETURNING *) SELECT * FROM moved', fact, fact);
    END LOOP;
    FOR term IN SELECT term_id, term_code, end_date, is_current FROM academic_term ORDER BY start_date ASC LOOP
        FOREACH fact IN ARRAY facts LOOP
            IF fact = 'student_tag' THEN
                WITH earned AS (
                    DELETE FROM held_student_tag
                    WHERE term.is_current OR (verified_at AT TIME ZONE 'Asia/Shanghai')::date <= term.end_date
                    RETURNING *
                ) INSERT INTO student_tag SELECT * FROM earned;
            ELSE
                EXECUTE format('WITH moved AS (DELETE FROM held_%I WHERE term_id = $1 RETURNING *)
                    INSERT INTO %I SELECT * FROM moved', fact, fact) USING term.term_id;
            END IF;
        END LOOP;
        CALL sp_create_term_snapshots(term.term_id);
    END LOOP;
    FOREACH fact IN ARRAY facts LOOP
        EXECUTE format('SELECT EXISTS (SELECT FROM held_%I)', fact) INTO remaining;
        IF remaining THEN
            RAISE EXCEPTION '学期回放未恢复全部记录：%', fact;
        END IF;
        EXECUTE format('DROP TABLE pg_temp.held_%I', fact);
    END LOOP;
END;
$replay$;

SELECT
    s.student_no,
    s.full_name,
    t.term_code,
    ps.composite_score,
    tc.category_code,
    psd.dim_score,
    psd.grade_rank
FROM profile_snapshot ps
JOIN student s ON s.student_id = ps.student_id
JOIN academic_term t ON t.term_id = ps.term_id
JOIN profile_snapshot_dim psd ON psd.snapshot_id = ps.snapshot_id
JOIN tag_category tc ON tc.category_id = psd.category_id
WHERE s.student_no = '2024010001'
ORDER BY t.start_date, tc.category_id;

-- 验证 (e)：为陆明远生成个性化科研推荐结果（导师/课题/竞赛），展示可解释打分拆解
DO $recommend$
DECLARE
    sid BIGINT := (SELECT student_id FROM student WHERE student_no = '2024010001');
    tid INT := (SELECT term_id FROM academic_term WHERE term_code = '2026-SPRING');
BEGIN
    CALL sp_generate_recommendations(sid, tid);
END;
$recommend$;

SELECT
    rr.target_type,
    rr.rec_rank,
    rr.total_score,
    COALESCE(m.full_name, rp.project_title, comp.comp_name) AS target_name,
    rr.score_breakdown,
    rr.explain_reason
FROM rec_result rr
LEFT JOIN mentor m ON m.mentor_id = rr.target_mentor_id
LEFT JOIN research_project rp ON rp.project_id = rr.target_project_id
LEFT JOIN competition comp ON comp.competition_id = rr.target_competition_id
WHERE rr.student_id = (SELECT student_id FROM student WHERE student_no = '2024010001')
ORDER BY rr.target_type, rr.rec_rank;

-- 验证 (f)：模拟推荐曝光、点击、收藏与忽略反馈，并观察推荐转化视图与重算排序变化
INSERT INTO rec_feedback_log (rec_id, student_id, action_type, dwell_seconds, feedback_note)
SELECT rec_id, student_id, 'IMPRESSION', 5, '列表曝光'
FROM rec_result
WHERE student_id = (SELECT student_id FROM student WHERE student_no = '2024010001');

INSERT INTO rec_feedback_log (rec_id, student_id, action_type, dwell_seconds, feedback_note)
SELECT rr.rec_id, rr.student_id, 'FAVORITE', 42, '对密态图神经网络课题非常感兴趣'
FROM rec_result rr
JOIN research_project rp ON rp.project_id = rr.target_project_id
WHERE rr.student_id = (SELECT student_id FROM student WHERE student_no = '2024010001')
  AND rp.project_code = 'PRJ-MPC-GNN';

INSERT INTO rec_feedback_log (rec_id, student_id, action_type, dwell_seconds, feedback_note)
SELECT rr.rec_id, rr.student_id, 'DISMISS', 3, '暂不考虑机器人硬件方向'
FROM rec_result rr
JOIN mentor m ON m.mentor_id = rr.target_mentor_id
WHERE rr.student_id = (SELECT student_id FROM student WHERE student_no = '2024010001')
  AND m.staff_no = 'T202108';

SELECT * FROM v_rec_performance_summary ORDER BY target_type;

-- 重跑一次推荐打分验证反馈权重闭环生效
DO $recommend$
DECLARE
    sid BIGINT := (SELECT student_id FROM student WHERE student_no = '2024010001');
    tid INT := (SELECT term_id FROM academic_term WHERE term_code = '2026-SPRING');
BEGIN
    CALL sp_generate_recommendations(sid, tid);
END;
$recommend$;

-- 验证 (g)：隐私授权实时控制（张教授 vs 李副教授视角对比 + 修改为 HIDDEN 后再查询 + 审计日志核验）
-- 1) 张教授查看陆明远：CONTACT_INFO 遵循系统默认 MASKED，其余 FULL
SELECT student_no, full_name, visible_gpa, visible_email, visible_phone, effective_visibility
FROM fn_get_mentor_visible_profile(
    (SELECT mentor_id FROM mentor WHERE staff_no = 'T201801'),
    (SELECT student_id FROM student WHERE student_no = '2024010001'),
    '张教授初次浏览候选学生画像'
);

-- 2) 陆明远将 COURSE_GRADES 设为对全体导师 HIDDEN（保留李副教授也可覆盖，演示全体隐藏）
INSERT INTO student_privacy_grant (student_id, scope_id, grantee_type, grantee_mentor_id, visibility_level, is_active)
VALUES (
    (SELECT student_id FROM student WHERE student_no = '2024010001'),
    (SELECT scope_id FROM privacy_scope WHERE scope_code = 'COURSE_GRADES'),
    'ALL_MENTORS',
    NULL,
    'HIDDEN',
    TRUE
)
ON CONFLICT (student_id, scope_id, grantee_type) WHERE grantee_mentor_id IS NULL
DO UPDATE SET visibility_level = 'HIDDEN', is_active = TRUE;

-- 3) 张教授再次查看：visible_gpa 应立即变为 [已隐藏]
SELECT student_no, full_name, visible_gpa, visible_credits, visible_email, effective_visibility
FROM fn_get_mentor_visible_profile(
    (SELECT mentor_id FROM mentor WHERE staff_no = 'T201801'),
    (SELECT student_id FROM student WHERE student_no = '2024010001'),
    '隐私策略切换后再次查看'
);

-- 4) 李副教授查看：CONTACT_INFO 存在 SPECIFIC_MENTOR='FULL' 授权，应明文可见
SELECT student_no, full_name, visible_gpa, visible_email, visible_phone, effective_visibility
FROM fn_get_mentor_visible_profile(
    (SELECT mentor_id FROM mentor WHERE staff_no = 'T201905'),
    (SELECT student_id FROM student WHERE student_no = '2024010001'),
    '指定授权导师查看学生联系方式'
);

-- 5) 检查画像访问审计日志是否完整留痕
SELECT pal.access_log_id, u.username AS viewer_username, s.student_no, pal.effective_visibility, pal.access_purpose, pal.accessed_at
FROM profile_access_log pal
JOIN sys_user u ON u.user_id = pal.viewer_user_id
JOIN student s ON s.student_id = pal.student_id
ORDER BY pal.access_log_id DESC
LIMIT 5;
