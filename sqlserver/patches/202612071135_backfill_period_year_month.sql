/* ===============================================================================
  Relative Path : sqlserver/patches/202612071135_backfill_period_year_month.sql
  用途: 回填绩效期间的「绩效年 / 绩效月」——仅依据现有 name（如 202712）解析
        不依据日期推导；年度期间（name=2024，frequency=4）只填年、月留空
  执行前请先核对下方 SELECT 结果，确认后再放开 UPDATE
  幂等: 可重复执行（只更新仍为空的行）
  =============================================================================== */

-- ① 预览：将被回填的行
SELECT id, name, code, frequency,
       CAST(LEFT(name, 4) AS SMALLINT) AS year_new,
       CAST(RIGHT(name, 2) AS TINYINT) AS month_new
FROM dbo.performance_period
WHERE delete_flag = 0
  AND period_year IS NULL
  AND name LIKE '[0-9][0-9][0-9][0-9][0-9][0-9]'
ORDER BY name;

-- ② 回填月度期间（name=yyyyMM）
UPDATE dbo.performance_period
SET period_year  = CAST(LEFT(name, 4) AS SMALLINT),
    period_month = CAST(RIGHT(name, 2) AS TINYINT)
WHERE delete_flag = 0
  AND period_year IS NULL
  AND name LIKE '[0-9][0-9][0-9][0-9][0-9][0-9]'
  AND CAST(RIGHT(name, 2) AS TINYINT) BETWEEN 1 AND 12;

-- ③ 回填年度期间（frequency=4，只填年）
UPDATE dbo.performance_period
SET period_year = CAST(LEFT(name, 4) AS SMALLINT),
    period_month = NULL
WHERE delete_flag = 0
  AND period_year IS NULL
  AND frequency = 4
  AND name LIKE '[0-9][0-9][0-9][0-9]';

-- ④ 结果核对：仍为空的行需要人工补录
SELECT id, name, code, frequency, start_date, end_date
FROM dbo.performance_period
WHERE delete_flag = 0 AND period_year IS NULL
ORDER BY name;
