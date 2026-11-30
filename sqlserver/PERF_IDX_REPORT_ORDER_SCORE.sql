/* ===============================================================================
   Relative Path : sqlserver/PERF_IDX_REPORT_ORDER_SCORE.sql

   用途: 开单积分明细报表 —— 索引微调（**可选**，非主要优化手段）
   实测结论（2026-09，80 万事实行）:
       优化前 11.4s → 仅本索引 10.6s（约 7%）→ 再加事实表覆盖索引 11.3s（无收益，已弃用）
       真正瓶颈是逐行 OUTER APPLY 取映射（映射表仅 60 行）；
       改写为 JOIN + ROW_NUMBER 去重后为 5.0s，配合「一次聚合取总数+分页」可再降。
   => 若要求明显提速，**请部署后端 SQL 改写版本**；本脚本可作为顺手优化执行。
   内容: P1 映射表索引（幂等）；P3 覆盖索引已注释（实测无收益，勿启用）
   回滚: 见文件末尾
   =============================================================================== */
/* ── P1：映射表索引（必需） ── */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID('dbo.sjjk_DEPT_UNIT_MAPPING_2025_11_27')
      AND name = 'IX_DEPT_UNIT_MAPPING_his_dept_code'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_DEPT_UNIT_MAPPING_his_dept_code
        ON dbo.sjjk_DEPT_UNIT_MAPPING_2025_11_27
           (HIS_DEPT_CODE, PERFORM_PERSON_TYPE_CODE)
        INCLUDE (HPS_DEPT_CODE, HPS_DEPT_NAME, START_DATE, END_DATE)
        WITH (ONLINE = OFF, FILLFACTOR = 90);
    PRINT N'P1 已创建：IX_DEPT_UNIT_MAPPING_his_dept_code';
END
ELSE
    PRINT N'P1 已存在，跳过';
/* ── P3：事实表覆盖索引（可选，先做 P1 观察效果后再决定） ── */
-- IF NOT EXISTS (
--     SELECT 1 FROM sys.indexes
--     WHERE object_id = OBJECT_ID('dbo.PF临时医疗服务项目26A')
--       AND name = 'IX_PF26A_jiaofei_report_cover'
-- )
-- BEGIN
--     CREATE NONCLUSTERED INDEX IX_PF26A_jiaofei_report_cover
--         ON dbo.PF临时医疗服务项目26A (缴费时间)
--         INCLUDE (开单科室代码, 开单人员代码, 项目代码, 项目大类, 数量, 金额)
--         WITH (ONLINE = OFF, FILLFACTOR = 90);
--     PRINT N'P3 已创建：IX_PF26A_jiaofei_report_cover';
-- END
-- ELSE
--     PRINT N'P3 已存在，跳过';

/* ── 执行后校验 ── */
SELECT t.name AS 表名, i.name AS 索引名, i.type_desc AS 类型
FROM sys.indexes i
JOIN sys.tables t ON t.object_id = i.object_id
WHERE (t.name = 'sjjk_DEPT_UNIT_MAPPING_2025_11_27' AND i.name = 'IX_DEPT_UNIT_MAPPING_his_dept_code')
   OR (t.name = 'PF临时医疗服务项目26A' AND i.name = 'IX_PF26A_jiaofei_report_cover');

/* ===============================================================================
   回滚（需要时执行）:
   DROP INDEX IX_DEPT_UNIT_MAPPING_his_dept_code ON dbo.sjjk_DEPT_UNIT_MAPPING_2025_11_27;
   DROP INDEX IX_PF26A_jiaofei_report_cover ON dbo.PF临时医疗服务项目26A;
   =============================================================================== */
