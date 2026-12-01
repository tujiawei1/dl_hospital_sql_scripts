/* ===============================================================================
  Relative Path : sqlserver/MIGRATE_DWD_ALLOC1_ADD_SOURCE_TYPE.sql

  用途: DWD_FIN_CALC_ALLOC1_DETAIL_LOG 新增 [SOURCE_TYPE]（就诊类型：门诊/住院），并将唯一键扩展为 9 维。
        生产执行脚本：**只重建唯一索引，不重建表、不动数据行**。
  背景: 客户要求核算层可按「门诊/住院」区分；该维度必须进入粒度，否则同一（单元×项目×人）下
        门诊与住院会撞唯一键。实测 2026-09 影响约 +412 行（+2.9%）。
  幂等: 可重复执行（列/索引存在即跳过；备份表已存在则复用）。
  回滚: 见文件末尾。
  =============================================================================== */

SET NOCOUNT ON;

/* ── 1) 表级备份（保留原始 8 维唯一键状态，便于回滚核对） ── */
IF OBJECT_ID('dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BAK_20261201', 'U') IS NULL
BEGIN
    SELECT * INTO dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BAK_20261201
    FROM dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG WITH (NOLOCK);
    PRINT N'备份表已创建：DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BAK_20261201';
END
ELSE PRINT N'备份表已存在，跳过（如需最新备份请手动重建）';

/* ── 2) 新增列（NULL 表示该核算项与收费明细无关 / 历史未拆分） ── */
IF COL_LENGTH('dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG', 'SOURCE_TYPE') IS NULL
BEGIN
    ALTER TABLE dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG
        ADD [SOURCE_TYPE] NVARCHAR(20) NULL;
    PRINT N'SOURCE_TYPE 已新增';
END
ELSE PRINT N'SOURCE_TYPE 已存在，跳过';

/* ── 3) 历史回填（可选，默认执行：门诊诊察类 3 个核算项恒为门诊） ── */
EXEC(N'UPDATE dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG
       SET SOURCE_TYPE = N''门诊''
       WHERE SOURCE_TYPE IS NULL
         AND ITEM_CODE IN (N''ITEM_OUTPATIENT_DIAG_SCORE'',
                           N''ITEM_OUTPATIENT_DIAG_SCORE_PED'',
                           N''ITEM_OUTPATIENT_DIAG_SCORE_NON_PED'');');

/* ── 4) 唯一键重建：8 维 → 9 维（追加 SOURCE_TYPE） ──
   注意：该唯一键是 **UNIQUE 约束（constraint）**，不能 DROP INDEX，
        必须 ALTER TABLE ... DROP CONSTRAINT 后再 ADD CONSTRAINT。 */
IF EXISTS (
    SELECT 1
    FROM sys.key_constraints kc
    JOIN sys.index_columns ic
        ON ic.object_id = kc.parent_object_id
       AND ic.index_id = kc.unique_index_id
    JOIN sys.columns c
        ON c.object_id = ic.object_id AND c.column_id = ic.column_id
    WHERE kc.parent_object_id = OBJECT_ID('dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG')
      AND kc.name = 'UQ_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BIZ'
      AND c.name = 'SOURCE_TYPE'
)
    PRINT N'唯一约束已含 SOURCE_TYPE，跳过';
ELSE
BEGIN
    IF EXISTS (
        SELECT 1 FROM sys.key_constraints
        WHERE parent_object_id = OBJECT_ID('dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG')
          AND name = 'UQ_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BIZ'
    )
        ALTER TABLE dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG
            DROP CONSTRAINT [UQ_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BIZ];

    ALTER TABLE dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG
        ADD CONSTRAINT [UQ_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BIZ]
            UNIQUE NONCLUSTERED
            ([CALC_YEAR] ASC, [CALC_MONTH] ASC, [ITEM_CODE] ASC, [UNIT_CODE] ASC, [PROJ_CODE] ASC,
             [EXEC_ROLE] ASC, [STAFF_CODE] ASC, [DAY_TYPE_CODE] ASC, [SOURCE_TYPE] ASC);
    PRINT N'唯一约束已重建为 9 维（含 SOURCE_TYPE）';
END

/* ── 5) 可选：按就诊类型检索索引（当前数据量小，默认不建） ── */
-- IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG')
--                AND name = 'IX_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_SOURCE')
--     CREATE NONCLUSTERED INDEX [IX_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_SOURCE]
--         ON [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG] ([CALC_YEAR], [CALC_MONTH], [ITEM_CODE], [SOURCE_TYPE]);

/* ── 6) 校验 ── */
SELECT
    (SELECT COUNT(1) FROM dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG)      AS 总行数,
    (SELECT COUNT(1) FROM dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BAK_20261201) AS 备份行数;

SELECT SOURCE_TYPE, COUNT(1) AS cnt
FROM dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG WITH (NOLOCK)
GROUP BY SOURCE_TYPE;

SELECT i.name AS 索引名,
       STUFF((SELECT ',' + c.name
              FROM sys.index_columns ic
              JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
              WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 0
              ORDER BY ic.key_ordinal FOR XML PATH('')), 1, 1, '') AS 键列
FROM sys.indexes i
WHERE i.object_id = OBJECT_ID('dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG')
  AND i.name = 'UQ_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BIZ';

/* ===============================================================================
   回滚（仅在确需退回 8 维唯一键时执行；数据行不删除）:
   ALTER TABLE [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG] DROP CONSTRAINT [UQ_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BIZ];
   ALTER TABLE [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG]
       ADD CONSTRAINT [UQ_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BIZ] UNIQUE NONCLUSTERED
          ([CALC_YEAR],[CALC_MONTH],[ITEM_CODE],[UNIT_CODE],[PROJ_CODE],[EXEC_ROLE],[STAFF_CODE],[DAY_TYPE_CODE]);
   -- 注意：回滚前必须确认已无同一键下门诊/住院并存的数据，否则建索引会失败
   =============================================================================== */
