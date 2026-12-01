/* ===============================================================================
  Relative Path : sqlserver/ADD_STAFF_ENABLE_FLAG.sql

  用途: 人员主数据「停用/启用」能力
        人员不允许物理/逻辑删除（会破坏历史绩效关联与绩效模型范围），改为停用；
        新增 ENABLE_FLAG 标记系统可用性，与人事状态 PER_STATUS（正式/离职/退休…）解耦。
  影响: 仅新增列并回填 1；不改存量数据语义。
  幂等: 可重复执行。
  =============================================================================== */

IF COL_LENGTH('dbo.T_STAFF', 'ENABLE_FLAG') IS NULL
BEGIN
    ALTER TABLE dbo.T_STAFF ADD ENABLE_FLAG TINYINT NOT NULL
        CONSTRAINT DF_T_STAFF_ENABLE_FLAG DEFAULT (1);
    PRINT N'T_STAFF.ENABLE_FLAG 已新增';
END
ELSE PRINT N'T_STAFF.ENABLE_FLAG 已存在，跳过';

-- 历史已逻辑删除的人员保持停用，避免被误判为可用
-- 说明：列在同一批次内新增后不可直接引用，必须用动态 SQL 执行
EXEC(N'UPDATE dbo.T_STAFF SET ENABLE_FLAG = 0 WHERE ISNULL(DELETE_FLAG, 0) = 1 AND ENABLE_FLAG = 1;');

EXEC(N'SELECT ENABLE_FLAG, COUNT(1) AS cnt FROM dbo.T_STAFF WITH (NOLOCK) GROUP BY ENABLE_FLAG;');
