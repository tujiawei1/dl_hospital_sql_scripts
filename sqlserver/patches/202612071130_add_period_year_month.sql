/* ===============================================================================
  Relative Path : sqlserver/patches/202612071130_add_period_year_month.sql
  用途: 绩效期间显式存储「绩效年 / 绩效月」，不再由程序推导
  说明: 仅新增可空列 + 轻量 CHECK；不做任何自动推导写入（业务口径由医院确定）
  幂等: 可重复执行
  =============================================================================== */

IF COL_LENGTH('dbo.performance_period', 'period_year') IS NULL
    ALTER TABLE dbo.performance_period ADD period_year SMALLINT NULL;

IF COL_LENGTH('dbo.performance_period', 'period_month') IS NULL
    ALTER TABLE dbo.performance_period ADD period_month TINYINT NULL;

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_period_month_range')
    EXEC(N'ALTER TABLE dbo.performance_period ADD CONSTRAINT CK_period_month_range CHECK (period_month IS NULL OR period_month BETWEEN 1 AND 12);');

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_period_year_range')
    EXEC(N'ALTER TABLE dbo.performance_period ADD CONSTRAINT CK_period_year_range CHECK (period_year IS NULL OR period_year BETWEEN 1900 AND 2999);');

EXEC(N'SELECT COUNT(1) AS total,
       SUM(CASE WHEN period_year IS NULL THEN 1 ELSE 0 END) AS year_null,
       SUM(CASE WHEN period_month IS NULL THEN 1 ELSE 0 END) AS month_null
FROM dbo.performance_period WHERE delete_flag = 0;');
