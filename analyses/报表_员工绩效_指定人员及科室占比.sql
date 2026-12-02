/* ===============================================================================
  Relative Path : analyses/报表_员工绩效_指定人员及科室占比.sql
  报表名称: 员工月度绩效（扣除固定部分后）及科室内占比 · 指定人员
  数据源 : dbo.[ads_emp_monthly_performance_m]（仅此一表）
  口径   : 个人值 = performance_after_fixed_deduction（扣除固定部分后绩效）
           科室内合计 = 该核算单元 × 账期 内【全部员工】的合计（不受指定人员过滤影响）
           占比 = 个人值 ÷ 科室内合计（合计为 0 时兜底 0.00%）
  说明   : 最外层仅保留指定人员；如需换人，只改最后一层 WHERE 的工号清单
  修改日志：
  2026-12-02 16:55:00 | 字段扩展 | 新增 [人员标记]：1229/129F/1091=外科门诊护士；1269/12DA/1298/2403/2322/12AE=外科病房护士。
  2026-12-02 16:40:00 | 新建 | 指定 9 人（潘晓蕾/陆霜霜/祝洁/王朋/刘诚诚/李忠颖/崔雯雯/王晓庆/许红娜）的月度绩效与科室占比。
  =============================================================================== */

WITH
-- ① 全量明细（用于计算科室内合计，不加人员过滤）
base AS (
    SELECT
        p.[year]                                    AS CALC_YEAR,
        p.[month]                                   AS CALC_MONTH,
        p.[unit_code]                               AS UNIT_CODE,
        p.[unit_name]                               AS UNIT_NAME,
        p.[staff_code]                              AS STAFF_CODE,
        p.[staff_name]                              AS STAFF_NAME,
        CAST(ISNULL(p.[performance_after_fixed_deduction], 0) AS DECIMAL(18,2)) AS PERF_VALUE
    FROM dbo.[ads_emp_monthly_performance_m] AS p WITH (NOLOCK)
    WHERE p.[year] IS NOT NULL
      AND p.[month] IS NOT NULL
),

-- ② 科室内合计（全员工，不区分是否指定人员）
dept_total AS (
    SELECT
        b.[CALC_YEAR],
        b.[CALC_MONTH],
        b.[UNIT_CODE],
        CAST(SUM(b.[PERF_VALUE]) AS DECIMAL(18,2)) AS DEPT_TOTAL
    FROM base AS b
    GROUP BY b.[CALC_YEAR], b.[CALC_MONTH], b.[UNIT_CODE]
),

-- ③ 明细 × 科室合计（此处仍保留全部人员）
joined AS (
    SELECT
        b.[CALC_YEAR],
        b.[CALC_MONTH],
        b.[UNIT_CODE],
        b.[UNIT_NAME],
        b.[STAFF_CODE],
        b.[STAFF_NAME],
        b.[PERF_VALUE],
        d.[DEPT_TOTAL],
        CAST(CASE
                 WHEN ISNULL(d.[DEPT_TOTAL], 0) = 0 THEN CAST(0 AS DECIMAL(18,4))
                 ELSE b.[PERF_VALUE] * 100.0 / d.[DEPT_TOTAL]
             END AS DECIMAL(18,4)) AS DEPT_PERCENT
    FROM base AS b
    LEFT JOIN dept_total AS d
        ON d.[CALC_YEAR] = b.[CALC_YEAR]
       AND d.[CALC_MONTH] = b.[CALC_MONTH]
       AND d.[UNIT_CODE] = b.[UNIT_CODE]
)

-- ④ 最外层：只保留指定人员
SELECT
    j.[CALC_YEAR]      AS [核算年份],
    j.[CALC_MONTH]     AS [核算月份],
    j.[UNIT_CODE]      AS [核算单元编码],
    j.[UNIT_NAME]      AS [核算单元名称],
    j.[STAFF_CODE]     AS [工号],
    j.[STAFF_NAME]     AS [姓名],
    -- 人员标记：按业务分组（门诊护士 / 病房护士）
    CASE
        WHEN j.[STAFF_CODE] IN (N'1229', N'129F', N'1091') THEN N'外科门诊护士'
        WHEN j.[STAFF_CODE] IN (N'1269', N'12DA', N'1298', N'2403', N'2322', N'12AE') THEN N'外科病房护士'
        ELSE N'未标记'
    END                AS [人员标记],
    j.[PERF_VALUE]     AS [扣除固定部分后绩效],
    j.[DEPT_TOTAL]     AS [科室内合计],
    j.[DEPT_PERCENT]   AS [科室内占比百分比]
FROM joined AS j
WHERE 1=1
  AND j.[STAFF_CODE] IN (
        N'1229',  -- 潘晓蕾
        N'129F',  -- 陆霜霜
        N'1091',  -- 祝洁
        N'1269',  -- 王朋
        N'12DA',  -- 刘诚诚
        N'1298',  -- 李忠颖
        N'2403',  -- 崔雯雯
        N'2322',  -- 王晓庆
        N'12AE'   -- 许红娜
  )
ORDER BY
    j.[CALC_YEAR] DESC,
    j.[CALC_MONTH] DESC,
    j.[UNIT_CODE],
    j.[STAFF_CODE];
