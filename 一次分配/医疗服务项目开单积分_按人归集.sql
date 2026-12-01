/* ===============================================================================
  Relative Path : 一次分配/医疗服务项目开单积分_按人归集.sql
  脚本名称: 医疗服务项目开单积分_按人归集.sql
  业务说明: 医疗服务项目开单决策积分——按开单医生归集版本（核算单元 × 开单医生 × 收费项目 粒度），
            剔除绩效大类 1101(出入院服务类)、1043(门诊诊察类)。
            与《医疗服务项目开单积分.sql》的差异：**只改归集单元**，不改逐行积分。
            归集单元 = 人员岗位系数单元（cte_staff_post），匹配不到时回退开单科室映射单元；
            为保证与按科室口径【总额完全一致】，项目点数(RVU)仍按【开单科室映射单元】职系动态路由。
  积分口径: 积分 = 汇总数量 × 项目点数(按开单科室单元职系动态) × 诊疗决策系数（与按科室口径逐行一致）
  数据流向: dbo.[PF临时医疗服务项目26A]
            ──▶ dbo.[DIM_PRF_ITEM_RVU_VERSION] (维表全字段直连，取开单 RVU 与决策系数)
            ──▶ dbo.[sjjk_ryb_2025_06_01] (开单人员代码 id -> 人员编号)
            ──▶ dbo.[MAP_MDM_STAFF] (人员编号 -> 主数据工号)
            ──▶ dbo.[ads_dept_post_coefficient_m] (工号 + 年月 -> 核算单元/岗位系数，即 cte_staff_post)
            ──▶ dbo.[T_DEPARTMENT] (核算单元 -> 职系编码，驱动开单 RVU 动态路由)
            ──▶ dbo.[DWD_FIN_CALC_ALLOC1_DETAIL_LOG] (落库 Target: ITEM_MED_SVC_ORDER_SCORE_BY_STAFF)

  ── 关键约束 ──
  1. 归集单元优先取 cte_staff_post；未匹配岗位系数时回退开单科室映射单元（不丢行）→ 两版本总额相等。
     人员编码：优先主数据工号；无工号时用 'HIS:<开单人员代码>'；都没有才落 'UNKNOWN'（保证唯一键不冲突）。
  2. RVU 按单元职系动态路由：1001 护理 / 1011 临床 / 1036 医技，其余兜底 RVU_VAL。
  3. '{year}'/'{month}' 仅用于账期与读取块；'{start_time}'/'{end_time}' 仅作用于缴费时间；{struct_codes} 为单元过滤集。
  4. ITEM_CODE 与按科室口径的 ITEM_MED_SVC_ORDER_SCORE 并存；若替换需改《一次分配最终绩效金额.sql》。

  修改日志：
  2026-12-01 16:10:00 | 维度扩展 | 新增就诊类型 SOURCE_TYPE（来源=门诊/住院），进入聚合粒度与落库；唯一键同步扩展。
  2026-11-30 16:55:00 | 修复 | 无工号人员不再统一落 UNKNOWN：改用 HIS:<人员代码>，避免同单元同项目多未匹配人员撞唯一键。
  2026-11-30 15:55:00 | 口径对齐 | RVU 改按开单科室单元职系计算（逐行积分不变）；归集单元优先岗位系数、未匹配回退开单科室单元。
  2026-11-30 15:40:00 | 新建 | 按开单医生归集开单积分（单元由 cte_staff_post 决定），ITEM_CODE=ITEM_MED_SVC_ORDER_SCORE_BY_STAFF。
  =============================================================================== */

-- =================================================================
-- 第一区块：数据生成与持久化（数据生成时执行 / 查询明细时跳过）
-- =================================================================
DELETE FROM [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG]
WHERE [CALC_YEAR]  = CAST('{year}'  AS INT)
  AND [CALC_MONTH] = CAST('{month}' AS INT)
  AND [ITEM_CODE]  = N'ITEM_MED_SVC_ORDER_SCORE_BY_STAFF'
;

WITH
-- ── Import CTE: 事实层（按 开单医生 × 项目 预聚合，剥离开单科室） ──
fact_raw AS (
    SELECT
        a.[项目代码]                                        AS PROJ_CODE,
        a.[项目名称]                                        AS PROJ_NAME,
        a.[开单科室代码]                                    AS ORDER_DEPT_ID,
        a.[开单人员代码]                                    AS ORDER_STAFF_ID,
        MAX(a.[开单人])                                     AS ORDER_STAFF_NAME,
        ISNULL(a.[来源], N'未知')                            AS SOURCE_TYPE,
        CAST(SUM(CAST(a.[数量] AS DECIMAL(18,8))) AS DECIMAL(18,8)) AS QTY,
        CAST(SUM(CAST(a.[金额] AS DECIMAL(18,8))) AS DECIMAL(18,8)) AS AMOUNT
    FROM dbo.[PF临时医疗服务项目26A] AS a WITH (NOLOCK)
    WHERE 1=1
      AND a.[缴费时间] >= CAST('{start_time}' AS DATETIME)
      AND a.[缴费时间] <= CAST('{end_time}' AS DATETIME)
    GROUP BY
        a.[项目代码],
        a.[项目名称],
        a.[开单科室代码],
        a.[开单人员代码],
        a.[来源]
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
        CAST(b.[CLINIC_ORDER_RVU_VAL] AS DECIMAL(18,8)) AS CLINIC_ORDER_RVU_VAL,
        CAST(b.[TECH_ORDER_RVU_VAL]   AS DECIMAL(18,8)) AS TECH_ORDER_RVU_VAL,
        CAST(b.[NURSE_ORDER_RVU_VAL]  AS DECIMAL(18,8)) AS NURSE_ORDER_RVU_VAL,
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

-- ── Import CTE: 部门字典桥接（开单科室代码 id -> HIS 编码） ──
dept_dict AS (
    SELECT b.[id] AS DEPT_ID, b.[编码] AS DEPT_CODE
    FROM dbo.[sjjk_bmb_2025_06_01] AS b WITH (NOLOCK)
),

-- ── Import CTE: 开单科室 -> 核算单元（回退单元 & RVU 路由基准，按账期窗口取最新一条） ──
order_unit_rank AS (
    SELECT
        d.[DEPT_ID]                       AS DEPT_ID,
        m.[HPS_DEPT_CODE]                 AS UNIT_CODE,
        m.[HPS_DEPT_NAME]                 AS UNIT_NAME,
        ROW_NUMBER() OVER (
            PARTITION BY d.[DEPT_ID]
            ORDER BY m.[ID] DESC
        )                                 AS RN
    FROM dept_dict AS d
    INNER JOIN dbo.[sjjk_DEPT_UNIT_MAPPING_2025_11_27] AS m WITH (NOLOCK)
        ON m.[HIS_DEPT_CODE] = d.[DEPT_CODE]
       AND m.[PERFORM_PERSON_TYPE_CODE] IN ('1001', '1021', '1005')
    WHERE 1=1
      AND CAST('{start_time}' AS DATETIME) >= m.[START_DATE]
      AND (m.[END_DATE] IS NULL OR CAST('{end_time}' AS DATETIME) <= m.[END_DATE])
),
order_unit AS (
    SELECT r.[DEPT_ID], r.[UNIT_CODE], r.[UNIT_NAME]
    FROM order_unit_rank AS r
    WHERE r.[RN] = 1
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

-- ── Import CTE: 核算单元名称主数据（CODE 唯一，统一名称来源） ──
unit_master AS (
    SELECT
        LTRIM(RTRIM(CAST(d.[CODE] AS NVARCHAR(100)))) AS UNIT_CODE,
        MAX(d.[NAME])                                 AS UNIT_NAME
    FROM dbo.[T_DEPARTMENT] AS d WITH (NOLOCK)
    WHERE d.[CODE] IS NOT NULL
    GROUP BY LTRIM(RTRIM(CAST(d.[CODE] AS NVARCHAR(100))))
),

-- ── Import CTE: 开单医生姓名（按代码取其一，防止同一人多种写法） ──
cte_staff_name AS (
    SELECT
        f.[ORDER_STAFF_ID],
        MAX(f.[ORDER_STAFF_NAME]) AS STAFF_NAME
    FROM fact_raw AS f
    GROUP BY f.[ORDER_STAFF_ID]
),

-- ── Import CTE: 开单人员代码(id) -> 人员编号 ──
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

-- ── Import CTE: 岗位系数月度明细（决定开单医生当期归属核算单元） ──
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
        d.[PROJ_NAME]                                  AS PROJ_NAME,
        d.[ITEM_CAT_CODE],
        d.[ITEM_CAT_NAME],
        -- RVU 固定按【开单科室映射单元】职系路由，保证与按科室口径逐行积分一致
        CAST(CASE
                 WHEN ds.[SERIES_CODE] = '1001' THEN ISNULL(d.[NURSE_ORDER_RVU_VAL],  d.[RVU_VAL])
                 WHEN ds.[SERIES_CODE] = '1011' THEN ISNULL(d.[CLINIC_ORDER_RVU_VAL], d.[RVU_VAL])
                 WHEN ds.[SERIES_CODE] = '1036' THEN ISNULL(d.[TECH_ORDER_RVU_VAL],   d.[RVU_VAL])
                 ELSE d.[RVU_VAL]
             END AS DECIMAL(18,8))                     AS RVU_VAL,
        ISNULL(d.[DECISION_COFF], CAST(1.00000000 AS DECIMAL(18,8))) AS DECISION_COFF,
        -- 归集单元：岗位系数优先，缺失回退开单科室映射单元（不丢行）
        ISNULL(sp.[unit_code], ISNULL(ou.[UNIT_CODE], N'UNKNOWN'))      AS UNIT_CODE,
        ISNULL(um.[UNIT_NAME], ISNULL(ou.[UNIT_NAME], N'未映射核算单元')) AS UNIT_NAME,
        -- 人员编码兜底：无主数据工号时用 HIS 人员代码（HIS:<id>），避免全部塌缩成 UNKNOWN 撞唯一键
        CASE
            WHEN mdm.[staff_code] IS NOT NULL THEN mdm.[staff_code]
            WHEN f.[ORDER_STAFF_ID] IS NOT NULL THEN N'HIS:' + CAST(f.[ORDER_STAFF_ID] AS NVARCHAR(20))
            ELSE N'UNKNOWN'
        END                                            AS STAFF_CODE,
        ISNULL(sn.[STAFF_NAME], ISNULL(f.[ORDER_STAFF_NAME], N'未知开单医生')) AS STAFF_NAME,
        f.[QTY],
        f.[AMOUNT],
        f.[SOURCE_TYPE]
    FROM fact_raw AS f
    INNER JOIN dim_version_scope AS d
        ON f.[PROJ_CODE] = d.[PROJ_CODE]
    LEFT JOIN cte_ryb AS ryb
        ON f.[ORDER_STAFF_ID] = ryb.[id]
    LEFT JOIN cte_mdm_staff AS mdm
        ON ryb.[src_staff_code] = mdm.[src_staff_code]
    LEFT JOIN cte_staff_post AS sp
        ON mdm.[staff_code] = sp.[staff_code]
       AND sp.[year]  = CAST('{year}'  AS INT)
       AND sp.[month] = CAST('{month}' AS INT)
    LEFT JOIN order_unit AS ou
        ON f.[ORDER_DEPT_ID] = ou.[DEPT_ID]
    LEFT JOIN cte_staff_name AS sn
        ON f.[ORDER_STAFF_ID] = sn.[ORDER_STAFF_ID]
    LEFT JOIN unit_master AS um
        ON ISNULL(sp.[unit_code], ISNULL(ou.[UNIT_CODE], N'UNKNOWN')) = um.[UNIT_CODE]
    -- 职系取值基准 = 开单科室映射单元（与按科室口径一致）
    LEFT JOIN dept_series AS ds
        ON ISNULL(ou.[UNIT_CODE], N'UNKNOWN') = ds.[UNIT_CODE]
),

-- ── Logical CTE: 核算单元 × 开单医生 × 项目 聚合 ──
--   说明：RVU 按开单科室单元职系逐行计算（保证与按科室口径总额一致）；
--         同一（单元×人×项目）下若开单科室跨多个职系，汇总后以【数量×系数加权】的有效点数输出，
--         不得把 RVU 放进 GROUP BY（否则唯一键不含 RVU 会拆行撞键）。
agg AS (
    SELECT
        j.[UNIT_CODE],
        j.[UNIT_NAME],
        j.[STAFF_CODE],
        j.[STAFF_NAME],
        j.[SOURCE_TYPE],
        j.[PROJ_CODE],
        j.[PROJ_NAME],
        j.[ITEM_CAT_CODE],
        j.[ITEM_CAT_NAME],
        j.[DECISION_COFF],
        CAST(CASE
                 WHEN SUM(j.[QTY] * j.[DECISION_COFF]) = 0 THEN CAST(0 AS DECIMAL(18,8))
                 ELSE SUM(j.[QTY] * j.[RVU_VAL] * j.[DECISION_COFF]) / SUM(j.[QTY] * j.[DECISION_COFF])
             END AS DECIMAL(18,8)) AS RVU_VAL,
        CAST(SUM(j.[QTY])    AS DECIMAL(18,8)) AS TOTAL_QTY,
        CAST(SUM(j.[AMOUNT]) AS DECIMAL(18,8)) AS TOTAL_AMOUNT,
        CAST(SUM(j.[QTY] * j.[RVU_VAL] * j.[DECISION_COFF]) AS DECIMAL(18,8)) AS DECISION_SCORE
    FROM joined AS j
    WHERE 1=1
      AND j.[UNIT_CODE] IN {struct_codes}
    GROUP BY
        j.[UNIT_CODE],
        j.[UNIT_NAME],
        j.[STAFF_CODE],
        j.[STAFF_NAME],
        j.[SOURCE_TYPE],
        j.[PROJ_CODE],
        j.[PROJ_NAME],
        j.[ITEM_CAT_CODE],
        j.[ITEM_CAT_NAME],
        j.[DECISION_COFF]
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
        a.[SOURCE_TYPE],
        a.[PROJ_CODE],
        a.[PROJ_NAME],
        a.[ITEM_CAT_CODE],
        a.[ITEM_CAT_NAME],
        a.[RVU_VAL],
        a.[DECISION_COFF],
        a.[TOTAL_QTY],
        a.[TOTAL_AMOUNT],
        a.[DECISION_SCORE],
        '医疗服务开单积分（按人归集） | 开单医生项目开单积分 = 汇总数量 × 单项RVU点数 × 诊疗决策系数 | '
            + CAST(a.[TOTAL_QTY] AS VARCHAR(50)) + ' × '
            + CAST(a.[RVU_VAL] AS VARCHAR(50)) + ' × '
            + CAST(a.[DECISION_COFF] AS VARCHAR(50)) + ' = '
            + CAST(a.[DECISION_SCORE] AS VARCHAR(50)) AS CALC_PROCESS_TEXT
    FROM agg AS a
)

INSERT INTO [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG] (
    [CALC_YEAR], [CALC_MONTH], [ITEM_CODE], [ITEM_NAME], [SCRIPT_NAME],
    [UNIT_CODE], [UNIT_NAME], [STAFF_CODE], [STAFF_NAME], [SOURCE_TYPE], [PROJ_CODE], [PROJ_NAME],
    [ITEM_CAT_CODE], [ITEM_CAT_NAME], [RVU_VAL], [EXEC_ROLE],
    [FINAL_VALUE_TYPE], [FINAL_VALUE], [TOTAL_QTY], [CALC_PROCESS_TEXT], [CALC_DETAIL_JSON], [CREATE_TIME]
)
SELECT
    CAST(f.[CALC_YEAR]  AS INT)                 AS [CALC_YEAR],
    CAST(f.[CALC_MONTH] AS INT)                 AS [CALC_MONTH],
    N'ITEM_MED_SVC_ORDER_SCORE_BY_STAFF'        AS [ITEM_CODE],
    N'医疗服务项目开单积分（按人归集）'            AS [ITEM_NAME],
    N'医疗服务项目开单积分_按人归集.sql'           AS [SCRIPT_NAME],
    f.[UNIT_CODE]                               AS [UNIT_CODE],
    f.[UNIT_NAME]                               AS [UNIT_NAME],
    f.[STAFF_CODE]                              AS [STAFF_CODE],
    f.[STAFF_NAME]                              AS [STAFF_NAME],
    f.[SOURCE_TYPE]                             AS [SOURCE_TYPE],
    f.[PROJ_CODE]                               AS [PROJ_CODE],
    f.[PROJ_NAME]                               AS [PROJ_NAME],
    f.[ITEM_CAT_CODE]                           AS [ITEM_CAT_CODE],
    f.[ITEM_CAT_NAME]                           AS [ITEM_CAT_NAME],
    CAST(f.[RVU_VAL] AS DECIMAL(18,8))          AS [RVU_VAL],
    N'开单人员'                                 AS [EXEC_ROLE],
    N'SCORE'                                    AS [FINAL_VALUE_TYPE],
    CAST(f.[DECISION_SCORE] AS DECIMAL(18,8))   AS [FINAL_VALUE],
    CAST(f.[TOTAL_QTY]      AS DECIMAL(18,8))   AS [TOTAL_QTY],
    f.[CALC_PROCESS_TEXT]                       AS [CALC_PROCESS_TEXT],
    (
        SELECT
            CAST(f.[CALC_YEAR]  AS VARCHAR(10))        AS [核算年份],
            CAST(f.[CALC_MONTH] AS VARCHAR(10))        AS [核算月份],
            f.[UNIT_CODE]                              AS [核算单元编码],
            f.[UNIT_NAME]                              AS [核算单元名称],
            f.[STAFF_CODE]                             AS [开单人工号],
            f.[STAFF_NAME]                             AS [开单医生],
            f.[PROJ_CODE]                              AS [项目代码],
            f.[PROJ_NAME]                              AS [项目名称],
            f.[ITEM_CAT_CODE]                          AS [绩效核算大类代码],
            f.[ITEM_CAT_NAME]                          AS [绩效核算大类名称],
            CAST(f.[RVU_VAL]       AS DECIMAL(18,8))   AS [单项RVU点数],
            CAST(f.[DECISION_COFF] AS DECIMAL(18,8))   AS [诊疗决策系数],
            CAST(f.[TOTAL_QTY]     AS DECIMAL(18,8))   AS [汇总数量],
            CAST(f.[TOTAL_AMOUNT]  AS DECIMAL(18,8))   AS [汇总金额],
            CAST(f.[DECISION_SCORE] AS DECIMAL(18,8))  AS [开单决策积分],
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
        [STAFF_CODE]            AS [开单人工号],
        [STAFF_NAME]            AS [开单医生],
        [SOURCE_TYPE]           AS [就诊类型],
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
      AND [ITEM_CODE]  = N'ITEM_MED_SVC_ORDER_SCORE_BY_STAFF'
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
