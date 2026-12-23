# PowerDesigner 16.7 操作指南

1. 在 PowerDesigner 中取消 Tools → General Options → Dialog → Name to Code mirroring。按 **Ctrl+Shift+X**，在 Execute Script 窗口打开本目录的 `build_ieee_topic12_cdm.vbs`，执行。内嵌编辑器未提供文件路径且目录已移动时，选择脚本所在文件夹。脚本使用 E/R+Merise，以 19 个实体和 7 个关联实体保存 `IEEE_Topic12.cdm`，排他弧用三条可选关系和共享业务规则表达。
2. 运行 Tools → Check Model → **Generate Logical Data Model**，再选择 **Generate Physical Data Model** 和 PostgreSQL 9.x。核对复合标识符、迁移外键及命名。要以原表结构生成 PDM，再通过 Ctrl+Shift+X 执行 `reverse_sql_to_pdm.vbs`，得到 `IEEE_Topic12.pdm`。9.x 逆向解析可能遗漏 PG18 特性，部分索引、排他约束和高级对象均以原 SQL 为准。
3. 调整图形位置并用 **Export Image** 导出各级模型图片，保存工程和 DDL。请在 **15 天试用期到期前** 完成导出。脚本应在 PowerDesigner 内运行，保持 ASCII 编码。
