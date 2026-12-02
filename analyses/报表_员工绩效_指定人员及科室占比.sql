/* ===============================================================================
  Relative Path : analyses/报表_员工绩效_指定人员及科室占比.sql
  报表名称: 员工月度绩效（扣除固定部分后）· 科室内占比 · 人员标记及标记汇总
  数据源 : dbo.[ads_emp_monthly_performance_m]（仅此一表）
  口径   :
    个人值        = performance_after_fixed_deduction（扣除固定部分后绩效）
    科室内合计    = 该「核算单元 × 账期」内【全部员工】合计（不受人员过滤影响）
    科室内占比    = 个人值 ÷ 科室内合计 × 100
    标记汇总      = 该「账期 × 人员标记」内所有成员合计
    标记内占比    = 个人值 ÷ 标记汇总 × 100
  人员标记:
    外科门诊护士：潘晓蕾 1229 / 陆霜霜 129F / 祝洁 1091
    外科病房护士：王朋 1269 / 刘诚诚 12DA / 李忠颖 1298 / 崔雯雯 2403 / 王晓庆 2322 / 许红娜 12AE
  修改日志：
  2026-12-02 17:10:00 | 字段扩展 | 新增 [标记汇总] 与 [标记内占比百分比]；人员标记收敛为 staff_tag 映射表，避免多处硬编码。
  2026-12-02 16:55:00 | 字段扩展 | 新增 [人员标记]：1229/129F/1091=外科门诊护士；1269/12DA/1298/2403/2322/12AE=外科病房护士。
  2026-12-02 16:40:00 | 新建 | 指定 9 人的月度绩效与科室占比。
  =============================================================================== */

WITH
-- ① 人员标记映射（唯一硬编码处，换人只改这里）
staff_tag AS (
    SELECT v.[staff_code], v.[tag_name]
    FROM (VALUES
              (N'1229', N'外科门诊护士'),
              (N'129F', N'外科门诊护士'),
              (N'1091', N'外科门诊护士'),
              (N'1269', N'外科病房护士'),
              (N'12DA', N'外科病房护士'),
              (N'1298', N'外科病房护士'),
              (N'2403', N'外科病房护士'),
              (N'2322', N'外科病房护士'),
              (N'12AE', N'外科病房护士')
         ) AS v([staff_code], [tag_name])
),

-- ② 全量明细（用于科室合计，不加人员过滤）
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

-- ③ 科室内合计（全员工）
dept_total AS (
    SELECT
        b.[CALC_YEAR], b.[CALC_MONTH], b.[UNIT_CODE],
        CAST(SUM(b.[PERF_VALUE]) AS DECIMAL(18,2)) AS DEPT_TOTAL
    FROM base AS b
    GROUP BY b.[CALC_YEAR], b.[CALC_MONTH], b.[UNIT_CODE]
),

-- ④ 指定人员（打上标记）
tagged AS (
    SELECT
        b.[CALC_YEAR], b.[CALC_MONTH], b.[UNIT_CODE], b.[UNIT_NAME],
        b.[STAFF_CODE], b.[STAFF_NAME], b.[PERF_VALUE],
        t.[tag_name] AS TAG_NAME
    FROM base AS b
    INNER JOIN staff_tag AS t
        ON t.[staff_code] = b.[STAFF_CODE]
),

-- ⑤ 标记汇总（该账期该标记内所有成员合计）
mark_total AS (
    SELECT
        g.[CALC_YEAR], g.[CALC_MONTH], g.[TAG_NAME],
        CAST(SUM(g.[PERF_VALUE]) AS DECIMAL(18,2)) AS MARK_TOTAL
    FROM tagged AS g
    GROUP BY g.[CALC_YEAR], g.[CALC_MONTH], g.[TAG_NAME]
)

-- ⑥ 出口：明细 + 科室合计/占比 + 标记汇总/占比
SELECT
    t.[CALC_YEAR]      AS [核算年份],
    t.[CALC_MONTH]     AS [核算月份],
    t.[UNIT_CODE]      AS [核算单元编码],
    t.[UNIT_NAME]      AS [核算单元名称],
    t.[STAFF_CODE]     AS [工号],
    t.[STAFF_NAME]     AS [姓名],
    t.[TAG_NAME]       AS [人员标记],
    t.[PERF_VALUE]     AS [扣除固定部分后绩效],
    d.[DEPT_TOTAL]     AS [科室内合计],
    CAST(CASE
             WHEN ISNULL(d.[DEPT_TOTAL], 0) = 0 THEN CAST(0 AS DECIMAL(18,4))
             ELSE t.[PERF_VALUE] * 100.0 / d.[DEPT_TOTAL]
         END AS DECIMAL(18,4)) AS [科室内占比百分比],
    m.[MARK_TOTAL]     AS [标记汇总],
    CAST(CASE
             WHEN ISNULL(m.[MARK_TOTAL], 0) = 0 THEN CAST(0 AS DECIMAL(18,4))
             ELSE t.[PERF_VALUE] * 100.0 / m.[MARK_TOTAL]
         END AS DECIMAL(18,4)) AS [标记内占比百分比]
FROM tagged AS t
LEFT JOIN dept_total AS d
    ON d.[CALC_YEAR] = t.[CALC_YEAR]
   AND d.[CALC_MONTH] = t.[CALC_MONTH]
   AND d.[UNIT_CODE] = t.[UNIT_CODE]
LEFT JOIN mark_total AS m
    ON m.[CALC_YEAR] = t.[CALC_YEAR]
   AND m.[CALC_MONTH] = t.[CALC_MONTH]
   AND m.[TAG_NAME] = t.[TAG_NAME]
ORDER BY
    t.[CALC_YEAR] DESC,
    t.[CALC_MONTH] DESC,
    t.[TAG_NAME],
    t.[UNIT_CODE],
    t.[STAFF_CODE];
