/* ===============================================================================
  Relative Path : 一次分配/医疗服务项目执行积分_按人归集.sql
  脚本名称: 医疗服务项目执行积分_按人归集.sql
  业务说明: 医疗服务项目执行积分——**按执行人员归集**版本（核算单元 × 执行人员 × 收费项目 粒度），
            剔除绩效大类 1101(出入院服务类)、1043(门诊诊察类)。
            与《医疗服务项目执行积分.sql》的差异：不再按 DIM_DEPT_ITEM_EXEC_RATIO 医技护临四角色拆分，
            而是把积分整额归到【执行人员】，再由 cte_staff_post（ads_dept_post_coefficient_m 岗位系数月度明细）
            决定该人员当期属于哪个核算单元；项目点数仍按该单元职系动态路由。
  积分口径: 积分 = 汇总数量 × 项目点数(职系动态) × 执行系数
  数据流向: dbo.[PF临时医疗服务项目26A]
            ──▶ dbo.[DIM_PRF_ITEM_RVU_VERSION] (维表全字段直连，取执行 RVU 与执行系数)
            ──▶ dbo.[sjjk_ryb_2025_06_01] (执行人员代码 id -> 人员编号)
            ──▶ dbo.[MAP_MDM_STAFF] (人员编号 -> 主数据工号)
            ──▶ dbo.[ads_dept_post_coefficient_m] (工号 + 年月 -> 核算单元/岗位系数，即 cte_staff_post)
            ──▶ dbo.[T_DEPARTMENT] (核算单元 -> 职系编码，驱动执行 RVU 动态路由)
            ──▶ dbo.[DWD_FIN_CALC_ALLOC1_DETAIL_LOG] (落库 Target: ITEM_MED_SVC_EXEC_SCORE_BY_STAFF)

  ── 关键约束 ──
  1. 【归集口径】核算单元只认 cte_staff_post：执行科室映射不参与，未匹配到岗位系数的执行人员
     整行丢弃（口径为“只归集到有岗位系数的人所在单元”），如需保留请改为 LEFT JOIN + 兜底单元。
  2. 【职系动态路由】核算单元 ──▶ T_DEPARTMENT.series_code：1001→护理 / 1011→临床 / 1036→医技，
     其余与未匹配项兜底 RVU_VAL。
  3. 【占位符】'{year}'/'{month}' 仅用于落库账期与第二区块读取；'{start_time}'/'{end_time}'
     仅作用于事实表 [缴费时间] 窗口；{struct_codes} 为核算单元过滤集。
  4. 【ITEM_CODE】本脚本使用 ITEM_MED_SVC_EXEC_SCORE_BY_STAFF，与按科室口径的
     ITEM_MED_SVC_EXEC_SCORE 并存、互不覆盖；若要以本口径替换，需要在《一次分配最终绩效金额.sql》中切换 ITEM_CODE。

  修改日志：
  2026-11-30 15:20:00 | 修复 | 唯一键冲突：fact_raw 按执行人员代码分组（姓名取标签）、agg 剔除未匹配人员（UNKNOWN/未匹配）。
  2026-11-30 14:50:00 | 新建 | 按执行人员归集执行积分（单元由 cte_staff_post 决定），ITEM_CODE=ITEM_MED_SVC_EXEC_SCORE_BY_STAFF。
  =============================================================================== */

-- =================================================================
-- 第一区块：数据生成与持久化（数据生成时执行 / 查询明细时跳过）
-- =================================================================
DELETE FROM [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG]
WHERE [CALC_YEAR]  = CAST('{year}'  AS INT)
  AND [CALC_MONTH] = CAST('{month}' AS INT)
  AND [ITEM_CODE]  = N'ITEM_MED_SVC_EXEC_SCORE_BY_STAFF'
;

WITH
-- ── Import CTE: 事实层（按 执行人员 × 项目 预聚合，剥离执行科室） ──
fact_raw AS (
    SELECT
        a.[项目代码]                                        AS PROJ_CODE,
        a.[项目名称]                                        AS PROJ_NAME,
        a.[执行人员代码]                                    AS EXEC_STAFF_ID,
        MAX(a.[执行人员])                                   AS EXEC_STAFF_NAME,
        CAST(SUM(CAST(a.[数量] AS DECIMAL(18,8))) AS DECIMAL(18,8)) AS QTY,
        CAST(SUM(CAST(a.[金额] AS DECIMAL(18,8))) AS DECIMAL(18,8)) AS AMOUNT
    FROM dbo.[PF临时医疗服务项目26A] AS a WITH (NOLOCK)
    WHERE 1=1
      AND a.[缴费时间] >= CAST('{start_time}' AS DATETIME)
      AND a.[缴费时间] <= CAST('{end_time}' AS DATETIME)
    GROUP BY
        a.[项目代码],
        a.[项目名称],
        a.[执行人员代码]
),

-- ── Import CTE: RVU 维表（剔除绩效大类 1101 / 1043，全字段直连） ──
dim_version_scope AS (
    SELECT
        b.[VERSION_NO],
        b.[VERSION_DESC],
        b.[ORG_CODE],
        b.[ORG_NAME],
        b.[SRC_SYS_CODE],
        b.[PROJ_CODE],
        b.[PROJ_NAME],
        b.[MEAS_UNIT],
        CAST(b.[RVU_VAL] AS DECIMAL(18,8))             AS RVU_VAL,
        CAST(b.[NURSE_EXEC_RVU_VAL]  AS DECIMAL(18,8)) AS NURSE_EXEC_RVU_VAL,
        CAST(b.[CLINIC_EXEC_RVU_VAL] AS DECIMAL(18,8)) AS CLINIC_EXEC_RVU_VAL,
        CAST(b.[TECH_EXEC_RVU_VAL]   AS DECIMAL(18,8)) AS TECH_EXEC_RVU_VAL,
        b.[ITEM_CAT_CODE],
        b.[ITEM_CAT_NAME],
        CAST(b.[UNIT_PRICE] AS DECIMAL(18,8))          AS UNIT_PRICE,
        b.[OPR_LEVEL_CODE],
        b.[OPR_LEVEL_NAME],
        b.[CREATE_USER],
        b.[CREATE_TIME],
        b.[UPDATE_USER],
        b.[UPDATE_TIME],
        b.[ID]                                         AS RVU_ID,
        CAST(b.[DECISION_COFF] AS DECIMAL(18,8))       AS DECISION_COFF,
        CAST(b.[EXEC_COFF]     AS DECIMAL(18,8))       AS EXEC_COFF,
        b.[REMARK],
        b.[SCORE_REASON]
    FROM dbo.[DIM_PRF_ITEM_RVU_VERSION] AS b WITH (NOLOCK)
    WHERE b.[PROJ_CODE] IS NOT NULL
      AND b.[ITEM_CAT_CODE] NOT IN ('1101', '1043')
),

-- ── Import CTE: 核算单元职系（动态路由用，1:1 收敛） ──
dept_series_rank AS (
    SELECT
        LTRIM(RTRIM(CAST(d.[CODE] AS NVARCHAR(100))))        AS UNIT_CODE,
        LTRIM(RTRIM(CAST(d.[series_code] AS NVARCHAR(100)))) AS SERIES_CODE,
        ROW_NUMBER() OVER (
            PARTITION BY LTRIM(RTRIM(CAST(d.[CODE] AS NVARCHAR(100))))
            ORDER BY d.[DELETE_FLAG] ASC, d.[ID] DESC
        )                                                    AS RN
    FROM dbo.[T_DEPARTMENT] AS d WITH (NOLOCK)
    WHERE d.[CODE] IS NOT NULL
),
dept_series AS (
    SELECT r.[UNIT_CODE], r.[SERIES_CODE]
    FROM dept_series_rank AS r
    WHERE r.[RN] = 1
),

-- ── Import CTE: 执行人员代码(id) -> 人员编号 ──
cte_ryb AS (
    SELECT
        r.[id]                       AS id,
        MAX(r.[编号])                AS src_staff_code
    FROM dbo.[sjjk_ryb_2025_06_01] AS r WITH (NOLOCK)
    WHERE r.[id] IS NOT NULL
    GROUP BY r.[id]
),

-- ── Import CTE: 人员编号 -> 主数据工号 ──
cte_mdm_staff AS (
    SELECT
        s.[SRC_STAFF_CODE]           AS src_staff_code,
        MAX(s.[STAFF_CODE])          AS staff_code
    FROM dbo.[MAP_MDM_STAFF] AS s WITH (NOLOCK)
    WHERE s.[SRC_STAFF_CODE] IS NOT NULL
    GROUP BY s.[SRC_STAFF_CODE]
),

-- ── Import CTE: 岗位系数月度明细（决定人员当期归属核算单元） ──
cte_staff_post AS (
    SELECT
        m.[staff_code]                              AS staff_code,
        m.[year]                                    AS [year],
        m.[month]                                   AS [month],
        m.[unit_code]                               AS unit_code,
        m.[unit_name]                               AS unit_name,
        CAST(m.[post_coefficient] AS DECIMAL(18,8)) AS post_coefficient
    FROM dbo.[ads_dept_post_coefficient_m] AS m WITH (NOLOCK)
    WHERE m.[staff_code] IS NOT NULL
    GROUP BY
        m.[staff_code],
        m.[year],
        m.[month],
        m.[unit_code],
        m.[unit_name],
        m.[post_coefficient]
),

-- ── Logical CTE: 事实 × 维表 × 人员 × 岗位系数（单元来源 = cte_staff_post） ──
joined AS (
    SELECT
        f.[PROJ_CODE],
        f.[PROJ_NAME],
        d.[ITEM_CAT_CODE],
        d.[ITEM_CAT_NAME],
        CAST(CASE
                 WHEN ds.[SERIES_CODE] = '1001' THEN ISNULL(d.[NURSE_EXEC_RVU_VAL],  d.[RVU_VAL])
                 WHEN ds.[SERIES_CODE] = '1011' THEN ISNULL(d.[CLINIC_EXEC_RVU_VAL], d.[RVU_VAL])
                 WHEN ds.[SERIES_CODE] = '1036' THEN ISNULL(d.[TECH_EXEC_RVU_VAL],   d.[RVU_VAL])
                 ELSE d.[RVU_VAL]
             END AS DECIMAL(18,8))                     AS RVU_VAL,
        ISNULL(d.[EXEC_COFF], CAST(1.00000000 AS DECIMAL(18,8))) AS EXEC_COFF,
        ISNULL(sp.[unit_code], N'未匹配')               AS UNIT_CODE,
        ISNULL(sp.[unit_name], N'未匹配')               AS UNIT_NAME,
        ISNULL(mdm.[staff_code], N'UNKNOWN')           AS STAFF_CODE,
        f.[EXEC_STAFF_NAME]                            AS STAFF_NAME,
        f.[QTY],
        f.[AMOUNT]
    FROM fact_raw AS f
    INNER JOIN dim_version_scope AS d
        ON f.[PROJ_CODE] = d.[PROJ_CODE]
    LEFT JOIN cte_ryb AS ryb
        ON f.[EXEC_STAFF_ID] = ryb.[id]
    LEFT JOIN cte_mdm_staff AS mdm
        ON ryb.[src_staff_code] = mdm.[src_staff_code]
    LEFT JOIN cte_staff_post AS sp
        ON mdm.[staff_code] = sp.[staff_code]
       AND sp.[year]  = CAST('{year}'  AS INT)
       AND sp.[month] = CAST('{month}' AS INT)
    LEFT JOIN dept_series AS ds
        ON ISNULL(sp.[unit_code], N'未匹配') = ds.[UNIT_CODE]
),

-- ── Logical CTE: 核算单元 × 执行人员 × 项目 聚合 ──
agg AS (
    SELECT
        j.[UNIT_CODE],
        j.[UNIT_NAME],
        j.[STAFF_CODE],
        j.[STAFF_NAME],
        j.[PROJ_CODE],
        j.[PROJ_NAME],
        j.[ITEM_CAT_CODE],
        j.[ITEM_CAT_NAME],
        j.[RVU_VAL],
        j.[EXEC_COFF],
        CAST(SUM(j.[QTY])    AS DECIMAL(18,8)) AS TOTAL_QTY,
        CAST(SUM(j.[AMOUNT]) AS DECIMAL(18,8)) AS TOTAL_AMOUNT,
        CAST(SUM(j.[QTY] * j.[RVU_VAL] * j.[EXEC_COFF]) AS DECIMAL(18,8)) AS EXEC_POINTS
    FROM joined AS j
    WHERE 1=1
      AND j.[STAFF_CODE] <> N'UNKNOWN'
      AND j.[UNIT_CODE] <> N'未匹配'
      AND j.[UNIT_CODE] IN {struct_codes}
    GROUP BY
        j.[UNIT_CODE],
        j.[UNIT_NAME],
        j.[STAFF_CODE],
        j.[STAFF_NAME],
        j.[PROJ_CODE],
        j.[PROJ_NAME],
        j.[ITEM_CAT_CODE],
        j.[ITEM_CAT_NAME],
        j.[RVU_VAL],
        j.[EXEC_COFF]
),

-- ── Final CTE: 出口契约（含审计文本） ──
final AS (
    SELECT
        CAST('{year}'  AS VARCHAR(10)) AS CALC_YEAR,
        CAST('{month}' AS VARCHAR(10)) AS CALC_MONTH,
        a.[UNIT_CODE],
        a.[UNIT_NAME],
        a.[STAFF_CODE],
        a.[STAFF_NAME],
        a.[PROJ_CODE],
        a.[PROJ_NAME],
        a.[ITEM_CAT_CODE],
        a.[ITEM_CAT_NAME],
        a.[RVU_VAL],
        a.[EXEC_COFF],
        a.[TOTAL_QTY],
        a.[TOTAL_AMOUNT],
        a.[EXEC_POINTS],
        '医疗服务执行积分（按人归集） | 执行人员项目执行积分 = 汇总数量 × 单项执行RVU点数 × 执行系数 | '
            + CAST(a.[TOTAL_QTY] AS VARCHAR(50)) + ' × '
            + CAST(a.[RVU_VAL] AS VARCHAR(50)) + ' × '
            + CAST(a.[EXEC_COFF] AS VARCHAR(50)) + ' = '
            + CAST(a.[EXEC_POINTS] AS VARCHAR(50)) AS CALC_PROCESS_TEXT
    FROM agg AS a
)

INSERT INTO [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG] (
    [CALC_YEAR], [CALC_MONTH], [ITEM_CODE], [ITEM_NAME], [SCRIPT_NAME],
    [UNIT_CODE], [UNIT_NAME], [STAFF_CODE], [STAFF_NAME], [PROJ_CODE], [PROJ_NAME],
    [ITEM_CAT_CODE], [ITEM_CAT_NAME], [RVU_VAL], [EXEC_ROLE],
    [FINAL_VALUE_TYPE], [FINAL_VALUE], [TOTAL_QTY], [CALC_PROCESS_TEXT], [CALC_DETAIL_JSON], [CREATE_TIME]
)
SELECT
    CAST(f.[CALC_YEAR]  AS INT)                 AS [CALC_YEAR],
    CAST(f.[CALC_MONTH] AS INT)                 AS [CALC_MONTH],
    N'ITEM_MED_SVC_EXEC_SCORE_BY_STAFF'         AS [ITEM_CODE],
    N'医疗服务项目执行积分（按人归集）'            AS [ITEM_NAME],
    N'医疗服务项目执行积分_按人归集.sql'           AS [SCRIPT_NAME],
    f.[UNIT_CODE]                               AS [UNIT_CODE],
    f.[UNIT_NAME]                               AS [UNIT_NAME],
    f.[STAFF_CODE]                              AS [STAFF_CODE],
    f.[STAFF_NAME]                              AS [STAFF_NAME],
    f.[PROJ_CODE]                               AS [PROJ_CODE],
    f.[PROJ_NAME]                               AS [PROJ_NAME],
    f.[ITEM_CAT_CODE]                           AS [ITEM_CAT_CODE],
    f.[ITEM_CAT_NAME]                           AS [ITEM_CAT_NAME],
    CAST(f.[RVU_VAL] AS DECIMAL(18,8))          AS [RVU_VAL],
    N'执行人员'                                 AS [EXEC_ROLE],
    N'SCORE'                                    AS [FINAL_VALUE_TYPE],
    CAST(f.[EXEC_POINTS] AS DECIMAL(18,8))      AS [FINAL_VALUE],
    CAST(f.[TOTAL_QTY]   AS DECIMAL(18,8))      AS [TOTAL_QTY],
    f.[CALC_PROCESS_TEXT]                       AS [CALC_PROCESS_TEXT],
    (
        SELECT
            CAST(f.[CALC_YEAR]  AS VARCHAR(10))        AS [核算年份],
            CAST(f.[CALC_MONTH] AS VARCHAR(10))        AS [核算月份],
            f.[UNIT_CODE]                              AS [核算单元编码],
            f.[UNIT_NAME]                              AS [核算单元名称],
            f.[STAFF_CODE]                             AS [执行人工号],
            f.[STAFF_NAME]                             AS [执行人员],
            f.[PROJ_CODE]                              AS [项目代码],
            f.[PROJ_NAME]                              AS [项目名称],
            f.[ITEM_CAT_CODE]                          AS [绩效核算大类代码],
            f.[ITEM_CAT_NAME]                          AS [绩效核算大类名称],
            CAST(f.[RVU_VAL]     AS DECIMAL(18,8))     AS [单项RVU点数],
            CAST(f.[EXEC_COFF]   AS DECIMAL(18,8))     AS [执行系数],
            CAST(f.[TOTAL_QTY]   AS DECIMAL(18,8))     AS [汇总数量],
            CAST(f.[TOTAL_AMOUNT] AS DECIMAL(18,8))    AS [汇总金额],
            CAST(f.[EXEC_POINTS] AS DECIMAL(18,8))     AS [最终执行积分],
            f.[CALC_PROCESS_TEXT]                      AS [计算过程描述],
            JSON_QUERY((
                SELECT
                    c.[VERSION_NO]       AS [版本号],
                    c.[VERSION_DESC]     AS [版本描述],
                    c.[ORG_CODE]         AS [机构编码],
                    c.[ORG_NAME]         AS [机构名称],
                    c.[SRC_SYS_CODE]     AS [源系统编码],
                    c.[PROJ_CODE]        AS [收费项目编码],
                    c.[PROJ_NAME]        AS [收费项目名称],
                    c.[MEAS_UNIT]        AS [原始计费单位],
                    c.[RVU_VAL]          AS [单项绩效点数],
                    c.[ITEM_CAT_CODE]    AS [绩效核算大类编码],
                    c.[ITEM_CAT_NAME]    AS [绩效核算大类名称],
                    c.[UNIT_PRICE]       AS [历史参考单价],
                    c.[OPR_LEVEL_CODE]   AS [手术等级编码],
                    c.[OPR_LEVEL_NAME]   AS [手术等级名称],
                    c.[CREATE_USER]      AS [创建人],
                    CONVERT(VARCHAR(19), c.[CREATE_TIME], 120) AS [创建时间],
                    c.[UPDATE_USER]      AS [修改人],
                    CONVERT(VARCHAR(19), c.[UPDATE_TIME], 120) AS [修改时间],
                    c.[RVU_ID]           AS [冗余ID],
                    c.[DECISION_COFF]    AS [诊疗决策系数],
                    c.[EXEC_COFF]        AS [执行系数],
                    c.[REMARK]           AS [备注说明],
                    c.[SCORE_REASON]     AS [评分理由依据]
                FROM dim_version_scope AS c
                WHERE c.[PROJ_CODE] = f.[PROJ_CODE]
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ))                                          AS [RVU配置快照]
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    )                                               AS [CALC_DETAIL_JSON],
    SYSDATETIME()                                   AS [CREATE_TIME]
FROM final AS f;

~
-- =================================================================
-- 第二区块：最外层接口读取块（查询明细时仅执行此块，严格承接 struct_code / struct_name / result_value 契约）
-- =================================================================
WITH CTE_DWD_READ_ALIAS AS (
    SELECT
        [ID]                    AS [日志ID],
        [CALC_YEAR]             AS [核算年份],
        [CALC_MONTH]            AS [核算月份],
        [ITEM_CODE]             AS [核算项编码],
        [ITEM_NAME]             AS [核算项名称],
        [SCRIPT_NAME]           AS [脚本名称],
        [UNIT_CODE]             AS [核算单元编码],
        [UNIT_NAME]             AS [核算单元名称],
        [STAFF_CODE]            AS [执行人工号],
        [STAFF_NAME]            AS [执行人员],
        [PROJ_CODE]             AS [项目代码],
        [PROJ_NAME]             AS [项目名称],
        [ITEM_CAT_CODE]         AS [绩效核算大类代码],
        [ITEM_CAT_NAME]         AS [绩效核算大类名称],
        [FINAL_VALUE_TYPE]      AS [值类型],
        [FINAL_VALUE]           AS [最终结果],
        [TOTAL_QTY]             AS [汇总数量],
        [CALC_PROCESS_TEXT]     AS [计算过程描述],
        [CALC_DETAIL_JSON]      AS [明细JSON],
        CONVERT(VARCHAR(19), [CREATE_TIME], 120) AS [创建时间]
    FROM [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG]
    WHERE [CALC_YEAR]  = CAST('{year}'  AS INT)
      AND [CALC_MONTH] = CAST('{month}' AS INT)
      AND [ITEM_CODE]  = N'ITEM_MED_SVC_EXEC_SCORE_BY_STAFF'
      AND [UNIT_CODE] IN {struct_codes}
)

SELECT
    {
    [核算单元编码] AS struct_code,
    [核算单元名称] AS struct_name,
    SUM([最终结果]) AS result_value
    }
FROM CTE_DWD_READ_ALIAS
    ~
GROUP BY
    [核算单元编码],
    [核算单元名称]
    ~
    ;
