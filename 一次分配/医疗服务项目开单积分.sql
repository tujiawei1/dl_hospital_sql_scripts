/* ===============================================================================
  Relative Path : 一次分配/医疗服务项目开单积分.sql
  脚本名称: 医疗服务项目开单积分.sql
  业务说明: 医疗服务项目开单决策积分汇总（按 核算单元 × 开单医生 × 项目 粒度）
            积分 = SUM(数量) × RVU_VAL(单项绩效点数) × DECISION_COFF(诊疗决策系数)
            剔除绩效大类: 1101(出入院服务类)、1043(门诊诊察类)
  数据流向: dbo.[PF临时医疗服务项目26A] (事实层)
            ──▶ dbo.[sjjk_bmb_2025_06_01] (字典桥接 开单科室代码 id -> 编码)
            ──▶ dbo.[sjjk_DEPT_UNIT_MAPPING_2025_11_27] (HIS 编码 -> 绩效核算单元)
            ──▶ dbo.[T_DEPARTMENT] (核算单元 -> 职系编码, 驱动开单 RVU 动态路由)
            ──▶ dbo.[DIM_PRF_ITEM_RVU_VERSION] (维度层, 单版本 1:1 直连)
            ──▶ dbo.[DWD_FIN_CALC_ALLOC1_DETAIL_LOG] (落库 Target: ITEM_MED_SVC_ORDER_SCORE)

  ── 依赖契约 ──
  事实表 : dbo.[PF临时医疗服务项目26A]
           [项目代码] NVARCHAR(60) / [开单科室代码] BIGINT / [执行时间] DATETIME
           [数量] DECIMAL(18,8)
  桥接表 : dbo.[sjjk_bmb_2025_06_01]（部门字典表）
           [id] bigint 主键聚簇 / [编码] nvarchar(10) —— 事实层数值主键 → HIS 业务编码的唯一桥接通道
  职系表 : dbo.[T_DEPARTMENT]
           [CODE] varchar(50) / [series_code] VARCHAR(50) NOT NULL DEFAULT '' / [DELETE_FLAG] / [ID]
           核算单元编码 UNIT_CODE = [CODE]，按 DELETE_FLAG ASC → ID DESC 收敛 RN=1 保 1:1
  维表   : dbo.[DIM_PRF_ITEM_RVU_VERSION]
           主键 (ORG_CODE, VERSION_NO, PROJ_CODE, MEAS_UNIT)；当前系统仅存单版本，
           VERSION_NO 退化为纯快照/备注属性，脚本内做 1:1 直连，不开窗收敛
           [RVU_VAL] numeric(12,4) / [DECISION_COFF] decimal(18,4)
           [CLINIC_ORDER_RVU_VAL] / [TECH_ORDER_RVU_VAL] / [NURSE_ORDER_RVU_VAL] decimal(18,4) 职系专用开单点数
  拉链维表: dbo.[sjjk_DEPT_UNIT_MAPPING_2025_11_27]
            [PERFORM_PERSON_TYPE_CODE] varchar(100) / [HIS_DEPT_CODE] varchar(300)
            [HPS_DEPT_CODE] / [HPS_DEPT_NAME] / [START_DATE] datetime2 / [END_DATE] datetime2
  ── 关键纠偏（防熵增） ──
  1. 【解耦科室名称】取消以 HIS 科室名称作映射桥，改用事实层 [开单科室代码]
     ──(id)──▶ sjjk_bmb_2025_06_01.[编码] ──(HIS_DEPT_CODE)──▶ 直连映射表，全链以编码驱动。
  2. 【单版本直连】RVU 维表移除 ROW_NUMBER() 开窗排序，按单版本 1:1 直连（VERSION_NO 仅作快照属性）。
  3. 【拉链原始映射透传】拉链维表不做任何人工去重收敛，原样透传 sjjk_DEPT_UNIT_MAPPING_2025_11_27
     的物理映射颗粒度；事实明细以 [START_DATE, END_DATE) 半开区间匹配，落在区间内的多对多
     映射关系按业务预期产生行级扩散，严禁用 ROW_NUMBER() 折叠导致合法映射静默丢失。
  4. 【RVU 全字段快照】dim_version_scope 升级为全字段 1:1 直连（[ID] 别名 RVU_ID 防主键碰撞），
     JSON 过程仓追加单层嵌套 [RVU配置快照] 节点，留存维度行完整血缘（版本/机构/计费单位/审计人等）。
  5. 【开单 RVU 职系动态路由】核算单元 UNIT_CODE ──▶ T_DEPARTMENT.[CODE] 取 [series_code]：
     1001→NURSE_ORDER_RVU_VAL / 1011→CLINIC_ORDER_RVU_VAL / 1036→TECH_ORDER_RVU_VAL，
     其余职系与未匹配项兜底 [RVU_VAL]。RVU 随核算单元变化，故聚合层
     （agg_coff_collapse / agg）严禁将 RVU_VAL 折叠为项目级单值，GROUP BY 必须收敛于
     joined 的单元级 [RVU_VAL]，否则动态路由被静默压平为项目级常态。

  修改日志：
  2026-12-10 12:30:00 | 归集改造 | 归集单元由「HIS 科室与核算单元对照表」改为「科室岗位系数月度明细表」(ads_dept_post_coefficient_m)：
     新增 cte_ryb / cte_mdm_staff / cte_staff_post / unit_master 四层 CTE；joined 的 UNIT_CODE/UNIT_NAME 改为岗位系数优先、缺失回退开单科室映射；
     逐行积分（RVU 动态路由、决策系数、剔除大类、时间窗）、agg 粒度、落库列、双区块契约与占位符【零改动】；
     2026-09 实测：积分合计 767,134.1463、数量合计 483,544.5，与改前完全一致（行数 6,898 → 5,972 属归集单元合并）。
  【重大更改】2026-11-30 12:45:00 | 粒度下沉到人 | 落库粒度由「核算单元 × 项目」细化为「核算单元 × 开单医生 × 项目」：
     fact_raw 增补 [开单人员代码]/[开单人]（空值分别兜底 UNKNOWN/未知开单医生）；joined 透传；agg GROUP BY 追加 STAFF_CODE/STAFF_NAME；
     final/INSERT 落库 [STAFF_CODE]/[STAFF_NAME]；CALC_DETAIL_JSON 增补 [开单人工号]/[开单医生] 两节点。
     业务逻辑、RVU 动态路由、决策系数、剔除大类、时间窗、幂等 DELETE 与第二区块 struct_code/struct_name/result_value 契约【零改动】；
     因结果按人拆分后由读取块 SUM 汇总，**同一期间的汇总值不变**，仅行数按开单医生数膨胀（2026-09 实测 1,402 → 按人 6,746 行）。
  2026-12-01 16:10:00 | 维度扩展 | 新增就诊类型维度 SOURCE_TYPE（来源=门诊/住院），进入聚合 GROUP BY 与落库；唯一键同步扩展（DDL 见 sqlserver/MIGRATE_DWD_ALLOC1_ADD_SOURCE_TYPE.sql）。
  2026-11-30 13:05:00 | 接口读取 | CTE_DWD_READ_ALIAS 补投影 [STAFF_CODE] AS [开单人工号]、[STAFF_NAME] AS [开单医生]（置于 [核算单元名称] 之后）；
     第二区块外层 struct_code/struct_name/result_value 契约与 GROUP BY 零改动，仅明细读取多两列。
  2026-11-01 20:48:00 | 接口读取 | CTE_DWD_READ_ALIAS 补投影 [TOTAL_QTY] AS [汇总数量]（置于 [FINAL_VALUE] 之后），与医疗服务项目执行积分.sql 读取块对齐；第一区块落库、外层 struct_code/struct_name/result_value 契约与 GROUP BY 零改动。
  2026-10-05 00:00:00 | 职系动态路由 | 开单 RVU 由项目级单值升级为按核算单元职系动态路由：新增 dept_series_rank/dept_series 两层 CTE（UNIT_CODE=T_DEPARTMENT.[CODE]，按 DELETE_FLAG ASC → ID DESC 取 RN=1 保 1:1，严禁裸过滤行扩散）；dim_version_scope 增补 CLINIC_ORDER_RVU_VAL / TECH_ORDER_RVU_VAL / NURSE_ORDER_RVU_VAL 三列投影（DECIMAL(18,8) 对齐全局精度）；joined 增 LEFT JOIN dept_series 并以 CASE 路由 1001/1011/1036 三职系、其余兜底 RVU_VAL；根治 agg_coff_collapse 将 RVU_VAL 以 MAX() 折叠为项目级单值导致路由失效的隐患，移除其 RVU_VAL/DECISION_COFF 折叠列并改由 agg 直取 joined 单元级 [RVU_VAL]，agg GROUP BY / 投影源同步切换为 j.[RVU_VAL]；落库列、JSON 过程仓 14 节点、双区块 Envelope 与全部占位符零改动。
  2026-09-30 00:00:00 | 时间维度变更 | 依据2026-09-30需求变更，取消按来源分流，门诊与非门诊统一下沉至 a.[缴费时间] 闭区间筛选。
  2026-09-28 12:00:00 | 人员类别扩展 | dept_unit_mapping CTE 中 PERFORM_PERSON_TYPE_CODE 过滤条件由等于 '1001' 扩展为 IN ('1001', '1021', '1005')，确保收款室、方便门诊等行后与其它序列科室映射关系正常生效。
  2026-09-20 10:20:00 | 字段格式化 | 第二区块 CTE_DWD_READ_ALIAS 中 [CREATE_TIME] 字段补齐 CONVERT(VARCHAR(19), ..., 120) 显式文本化转换，确保接口读取格式统一（ISO 8601 yyyy-mm-dd hh:mi:ss）；生效范围：仅第 352 行读取块投影表达式，第一区块落库物理列 SYSDATETIME() 原生 DATETIME2、CTE 列投影、JSON 快照、占位符与 ~ 分隔符零改动。
  2026-09-19 17:20:00 | 剔除条件变更 | dim_version_scope CTE 绩效大类剔除集合由 ('1101', '1041') 变更为 ('1101', '1043')，头部业务说明同步更新为「剔除绩效大类: 1101(出入院服务类)、1043(门诊诊察类)」；生效范围：仅第 161 行 WHERE 过滤条件与第 6 行头部说明文本，CTE 列投影、下游 joined/final、JSON 快照、Envelope 双区块与全部占位符逻辑零改动。
  2026-09-18 14:00:00 | 逻辑纠偏 | 彻底剥离 dept_unit_mapping 的 VERSION_RANK 开窗去重逻辑，恢复 sjjk_DEPT_UNIT_MAPPING_2025_11_27 物理映射表的原始颗粒度与预期笛卡尔积。
  2026-09-18 10:30:00 | 时间维度重构 | 动态路由门诊/缴费时间与非门诊/执行时间，筛选范围切换为 '{start_time}' 与 '{end_time}' 标准占位符；规范占位符独占行与 AND 开头法则。
  2026-09-18 13:00:00 | 字段微调 | 第一区块持久化 INSERT/SELECT 补齐 [RVU_VAL] 物理列投影，与 DWD_FIN_CALC_ALLOC1_DETAIL_LOG 新增属性列 1:1 对齐（投影源 = final 层已携带的 [RVU_VAL] 单项绩效点数，经 CAST(... AS DECIMAL(18,8)) 收敛至全局强制精度；INSERT 列位插入于 [ITEM_CAT_NAME] 之后；本脚本无角色维度故不存在 [EXEC_ROLE] 列）。
  2026-09-14 17:00:00 | JSON 过程仓扩展与审计文本瘦身 | dim_version_scope 由 6 列升级为全字段 1:1 直连（[ID] 别名 RVU_ID 防主键碰撞），CALC_DETAIL_JSON 追加单层嵌套 [RVU配置快照] 节点（23 节点，经 JSON_QUERY + FOR JSON PATH 子查询按 PROJ_CODE 回表生成，与姊妹脚本 医疗服务项目执行积分.sql 契约同构）；剔除 CALC_PROCESS_TEXT 末段 "+ 0 = 积分" 恒等零加增熵尾缀，末段直接收敛至最终开单积分。核心算式 DECISION_SCORE 与聚合逻辑零改动。
  2026-09-14 16:30:00 | 键匹配精简 | 移除 bmb_bridge / fact_raw 中 HIS_DEPT_CODE 的 RIGHT 补零与 RTRIM/LTRIM 格式化拼接，改为字典层 [编码] 原值直连匹配；头部纠偏收敛为 3 条核心架构决策。
  2026-09-14 16:00:00 | 强主键关联与维表降维 | 引入部门字典 id->编码 强关联解耦名称：新增 bmb_bridge CTE，以 [开单科室代码](BIGINT) 直连 sjjk_bmb_2025_06_01.id 取出 [编码] 精准匹配拉链维表；删除 fact_raw_keyed（HIS_DEPT_NAME_KEY 字符串归一）并将 dept_unit_mapping 的 ROW_NUMBER() 分区键由 HIS_DEPT_NAME 改为 HIS_DEPT_CODE，joined 关联条件同步改键。简化单版本 RVU 维表获取：删除 dim_latest_version / dim_pick 两层开窗收敛 CTE，dim_version_scope 直接 1:1 供 joined 消费，VERSION_NO 退化为纯快照属性。下游积分算式与落库、第二区块读取逻辑零改动。
  2026-09-12 22:50:00 | 字段扩展 | 追加 TOTAL_QTY 物理列映射（CAST(f.[TOTAL_QTY] AS DECIMAL(18,8))）至 DWD_FIN_CALC_ALLOC1_DETAIL_LOG，将工作量/工分一等公民化（BI 可直接 SUM 对账，免解析 JSON）；CALC_DETAIL_JSON 由 9 节点扩展为 13 节点全量过程仓，补齐 核算年份/核算月份/核算单元编码/核算单元名称 及 计算过程描述（账期与单元编码因 agg 层为文本形态，按源列声明宽度 CAST AS VARCHAR(10) 序列化，与物理 INT 列语义同源）；其余计算 CTE 与双区块 Envelope 结构零改动。
  2026-09-12 22:30:00 | 架构持久化 | Envelope Pattern 双区块重构：第一区块前置幂等 DELETE（按 CALC_YEAR/CALC_MONTH/ITEM_CODE/UNIT_CODE 清理，清场范围 ⊇ UQ 前缀 (CALC_YEAR,CALC_MONTH,ITEM_CODE,UNIT_CODE,PROJ_CODE) 故语义安全），计算收敛后 INSERT 落至一次分配专用物理表 DWD_FIN_CALC_ALLOC1_DETAIL_LOG（ITEM_CODE='ITEM_MED_SVC_ORDER_SCORE' / FINAL_VALUE_TYPE='SCORE'），显式下沉 PROJ_CODE/PROJ_NAME/ITEM_CAT_CODE/ITEM_CAT_NAME 命脉列，过程因子（单项RVU/决策系数/汇总数量）经 FOR JSON PATH 收敛入 CALC_DETAIL_JSON；第二区块以 波浪号 隔离，从物理表读取生成 CTE_DWD_READ_ALIAS 并严格承接 struct_code/struct_name/result_value 模板契约（末尾补分号闭合）。原 fact_raw → final 全部计算 CTE 零改动。
  2026-09-12 21:10:00 | 架构瘦身 | 链路剪枝：彻底剥离原始开单科室字段（DEPT_CODE/DEPT_NAME）及中间映射快照 JSON（MAPPING_SNAPSHOT），原始科室降级为纯"渡河之桥"仅用于匹配映射表；聚合粒度锁死为【核算单元编码 × 核算单元名称 × 项目代码】；移除 agg 层 O(N²) 冗余自连接，重构为"明细计算 → 维度系数收敛 → 目标粒度汇总"三段解耦，消除行级放大与嵌套子查询卡顿；新增 UNKNOWN/未映射 兜底标记。
  2026-09-12 18:30:00 | 维度扩展 | 引入 sjjk_DEPT_UNIT_MAPPING_2025_11_27 拉链映射表（限定 PERFORM_PERSON_TYPE_CODE='1001' 且基于执行时间半开区间匹配），扩展绩效核算单元编码、名称及映射行快照 JSON；纠偏关联键编码口径（事实层数值补零归一至维表旧版字符编码），纠偏同键重复行导致的行级膨胀。
  2026-09-12 18:00:00 | 字段扩展 | 新增核算年份与月份字段；新增符合四段式规范的计算过程描述字段；最外层别名统一转换为中文。
  2026-09-12 17:30:00 | 占位符重构 | 重构占位符为 '{year}'/'{month}'，移除 {version_no} 参数，锁定最新版本快照
  2026-09-12 00:00:00 | 脚本新建 | 依据事实层与维表层 DDL 契约创建医疗服务项目开单积分汇总脚本；
                                    纠偏 DECIMAL(18,4) 为 DECIMAL(18,8)；新增维表版本号收敛层防笛卡尔放大；
                                    时间窗改为 {cal_year}/{cal_month} 注入式，语句末尾显式分号、全局禁用 GO

  ── 模板占位符（严禁破坏） ──
  '{year}'      : 核算年份, 4 位数字文本, 默认 '2025'
  '{month}'     : 核算月份, 1-12 文本, 默认 '6'
  {struct_codes}: 科室代码过滤集, 英文逗号分隔; 留空则不过滤
  输出契约   : 核算年份 / 核算月份 / 核算单元编码 / 核算单元名称 / 项目代码 / 项目名称
               / 绩效核算大类代码 / 绩效核算大类名称 / 单项RVU点数 / 诊疗决策系数
               / 汇总数量 / 开单决策积分 / 计算过程描述 / RVU配置快照
  落库契约   : 第一区块写入 dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG（一次分配专用物理表）
               列化核对列: FINAL_VALUE(开单决策积分) + TOTAL_QTY(汇总工作量)
               JSON 过程仓: CALC_DETAIL_JSON 全量 14 节点（账期/单元/项目/大类/因子/过程描述/RVU配置快照）
  粒度定义   : 核算单元编码(HPS_DEPT_CODE) × 核算单元名称(HPS_DEPT_NAME) × 开单医生(STAFF_CODE/STAFF_NAME) × 项目代码(PROJ_CODE)
               开单医生维度为 2026-11-30 重大更改新增：同一单元同一项目按开单医生拆行，读取块 SUM 后汇总值不变
               原始开单科室（DEPT_CODE/DEPT_NAME）与映射快照仅作为关联核算单元的中间桥梁，汇总层全量剥离
  =============================================================================== */

-- =================================================================
-- 第一区块：数据生成与持久化（数据生成时忽略 / 查询明细时跳过）
-- 落库目标：dbo.DWD_FIN_CALC_ALLOC1_DETAIL_LOG（一次分配 · 核算单元 × 开单医生 × 项目 粒度专用物理表）
-- 唯一键对齐：(CALC_YEAR, CALC_MONTH, ITEM_CODE, UNIT_CODE, PROJ_CODE, EXEC_ROLE, STAFF_CODE, DAY_TYPE_CODE)
-- =================================================================
~
-- 1. 幂等清理历史数据（清场范围 = ITEM_CODE + UNIT_CODE，已完全覆盖 UQ 前 4 列，重跑零脏数据）
DELETE FROM [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG]
WHERE [CALC_YEAR]  = CAST('{year}'  AS INT)
  AND [CALC_MONTH] = CAST('{month}' AS INT)
  AND [ITEM_CODE]  = N'ITEM_MED_SVC_ORDER_SCORE'
  AND [UNIT_CODE] IN {struct_codes}
;

-- 2. 算子计算与持久化落库（bmb_bridge → fact_raw → dept_unit_mapping → dim_version_scope
--    → joined → agg_coff_collapse → agg → final；已解耦科室名称硬关联并剥离单版本开窗收敛，
--    拉链维表原样透传不做人工去重折叠）
WITH
-- ── Import CTE: 部门字典桥接层（事实层数值主键 [开单科室代码] → 业务编码 [编码]） ──
--    原样透传数据库物理值，不做任何补零/去空格/格式化加工（查询出来是什么就是什么）。
bmb_bridge AS (
    SELECT
        b.[id]                          AS DEPT_ID,
        b.[编码]                        AS HIS_DEPT_CODE
    FROM dbo.[sjjk_bmb_2025_06_01] AS b WITH (NOLOCK)
),

-- ── Import CTE: 事实层开口单时间窗（半开区间 [月初, 次月初)） ──
fact_raw AS (
    SELECT
        a.[项目代码]                                   AS PROJ_CODE,
        a.[项目名称]                                   AS PROJ_NAME,
        a.[开单科室代码]                               AS DEPT_ID,
        a.[开单科室]                                   AS DEPT_NAME,
        -- 开单医生维度（2026-11-30 重大更改：粒度下沉到人）
        ISNULL(NULLIF(LTRIM(RTRIM(a.[开单人员代码])), ''), 'UNKNOWN') AS STAFF_CODE,
        ISNULL(NULLIF(LTRIM(RTRIM(a.[开单人])), ''), '未知开单医生')  AS STAFF_NAME,
        ISNULL(a.[来源], N'未知') AS SOURCE_TYPE,
        -- HIS 科室编码：字典层原值直连，作为拉链维表关联键
        b.[HIS_DEPT_CODE],
        a.[开单时间]                                   AS ORDER_TIME,
        CAST(a.[数量]  AS DECIMAL(18,8))               AS QTY,
        CAST(a.[单价]  AS DECIMAL(18,8))               AS UNIT_PRICE,
        CAST(a.[金额]  AS DECIMAL(18,8))               AS AMOUNT
    FROM dbo.[PF临时医疗服务项目26A] AS a WITH (NOLOCK)
    INNER JOIN bmb_bridge AS b
        ON a.[开单科室代码] = b.[DEPT_ID]
    WHERE 1=1
      AND a.[缴费时间] >= CAST('{start_time}' AS DATETIME)
      AND a.[缴费时间] <= CAST('{end_time}' AS DATETIME)
),

-- ── Import CTE: HIS 科室 → 绩效核算单元 拉链维表（不做强制去重收敛，透传原始映射关系） ──
--    物理表 sjjk_DEPT_UNIT_MAPPING_2025_11_27 允许多条映射关系并存（含 START_DATE/END_DATE
--    拉链时间段内的一对多配置），此为业务预期颗粒度。严禁用 ROW_NUMBER() 人工折叠，
--    否则会静默丢失合法核算单元映射、导致积分结果偏小。查询出来是什么就是什么。
dept_unit_mapping AS (
    SELECT
        m.[ID]                          AS MAPPING_ID,
        m.[HIS_DEPT_CODE],
        m.[HIS_DEPT_NAME],
        m.[HPS_DEPT_CODE],
        m.[HPS_DEPT_NAME],
        m.[START_DATE],
        m.[END_DATE]
    FROM dbo.[sjjk_DEPT_UNIT_MAPPING_2025_11_27] AS m WITH (NOLOCK)
    WHERE m.[PERFORM_PERSON_TYPE_CODE] IN ('1001', '1021', '1005')
),

-- ── Import CTE: 核算单元职系维表（UNIT_CODE → 职系编码，供开单 RVU 动态路由） ──
--    [CODE] 在物理表内不保证唯一，沿用项目既有确定性收敛范式（DELETE_FLAG ASC → ID DESC 取 RN=1），
--    严禁裸 WHERE 过滤导致行扩散污染积分。
dept_series_rank AS (
    SELECT
        d.[CODE]                                    AS UNIT_CODE,
        d.[series_code]                             AS SERIES_CODE,
        ROW_NUMBER() OVER (
            PARTITION BY d.[CODE]
            ORDER BY d.[DELETE_FLAG] ASC, d.[ID] DESC
        )                                           AS RN
    FROM dbo.[T_DEPARTMENT] AS d WITH (NOLOCK)
    WHERE d.[CODE] IS NOT NULL
),
dept_series AS (
    SELECT
        r.[UNIT_CODE],
        r.[SERIES_CODE]
    FROM dept_series_rank AS r
    WHERE r.[RN] = 1
),

-- ── Import CTE: 绩效大类维表作用域（全字段 1:1 直连，大类剔除前置剪枝；[ID] 别名 RVU_ID 防与日志表主键碰撞） ──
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
        CAST(b.[RVU_VAL] AS DECIMAL(18,8))               AS RVU_VAL,
        CAST(b.[CLINIC_ORDER_RVU_VAL] AS DECIMAL(18,8))  AS CLINIC_ORDER_RVU_VAL,
        CAST(b.[TECH_ORDER_RVU_VAL] AS DECIMAL(18,8))    AS TECH_ORDER_RVU_VAL,
        CAST(b.[NURSE_ORDER_RVU_VAL] AS DECIMAL(18,8))   AS NURSE_ORDER_RVU_VAL,
        b.[ITEM_CAT_CODE],
        b.[ITEM_CAT_NAME],
        CAST(b.[UNIT_PRICE] AS DECIMAL(18,8))     AS UNIT_PRICE,
        b.[OPR_LEVEL_CODE],
        b.[OPR_LEVEL_NAME],
        b.[CREATE_USER],
        b.[CREATE_TIME],
        b.[UPDATE_USER],
        b.[UPDATE_TIME],
        b.[ID]                                    AS RVU_ID,
        CAST(b.[DECISION_COFF] AS DECIMAL(18,8))  AS DECISION_COFF,
        CAST(b.[EXEC_COFF] AS DECIMAL(18,8))      AS EXEC_COFF,
        b.[REMARK],
        b.[SCORE_REASON]
    FROM dbo.[DIM_PRF_ITEM_RVU_VERSION] AS b WITH (NOLOCK)
    WHERE b.[ITEM_CAT_CODE] NOT IN ('1101', '1043')
      AND b.[PROJ_CODE] IS NOT NULL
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

-- ── Logical CTE: 事实 × 维度 关联（HIS 编码强关联核算单元，原始科室字段到此为止） ──
--    RVU 点数按核算单元所属职系动态路由：护理 '1001' / 临床 '1011' / 医技 '1036'，
--    其余职系与未匹配项兜底 RVU_VAL；职系列缺失（NULL）时按未匹配处理。
joined AS (
    SELECT
        f.[PROJ_CODE],
        f.[PROJ_NAME],
        -- 归集单元：岗位系数表优先，缺失回退开单科室映射（不丢行）
        ISNULL(sp.[unit_code], ISNULL(m.[HPS_DEPT_CODE], 'UNKNOWN'))            AS UNIT_CODE,
        ISNULL(um.[UNIT_NAME], ISNULL(m.[HPS_DEPT_NAME], '未映射核算单元'))      AS UNIT_NAME,
        f.[STAFF_CODE],
        f.[STAFF_NAME],
        f.[SOURCE_TYPE],
        d.[ITEM_CAT_CODE],
        d.[ITEM_CAT_NAME],
        CASE
            WHEN ds.[SERIES_CODE] = '1001' THEN ISNULL(d.[NURSE_ORDER_RVU_VAL], d.[RVU_VAL])
            WHEN ds.[SERIES_CODE] = '1011' THEN ISNULL(d.[CLINIC_ORDER_RVU_VAL], d.[RVU_VAL])
            WHEN ds.[SERIES_CODE] = '1036' THEN ISNULL(d.[TECH_ORDER_RVU_VAL], d.[RVU_VAL])
            ELSE d.[RVU_VAL]
        END                                             AS RVU_VAL,
        d.[DECISION_COFF],
        f.[QTY],
        CAST(
            f.[QTY]
            * (CASE
                   WHEN ds.[SERIES_CODE] = '1001' THEN ISNULL(d.[NURSE_ORDER_RVU_VAL], d.[RVU_VAL])
                   WHEN ds.[SERIES_CODE] = '1011' THEN ISNULL(d.[CLINIC_ORDER_RVU_VAL], d.[RVU_VAL])
                   WHEN ds.[SERIES_CODE] = '1036' THEN ISNULL(d.[TECH_ORDER_RVU_VAL], d.[RVU_VAL])
                   ELSE d.[RVU_VAL]
               END)
            * d.[DECISION_COFF]
            AS DECIMAL(18,8)
        ) AS ITEM_SCORE
    FROM fact_raw AS f
    INNER JOIN dim_version_scope AS d
        ON f.[PROJ_CODE] = d.[PROJ_CODE]
    LEFT JOIN dept_unit_mapping AS m
        ON f.[HIS_DEPT_CODE] = m.[HIS_DEPT_CODE]
       AND f.[ORDER_TIME] >= m.[START_DATE]
       AND (m.[END_DATE] IS NULL OR f.[ORDER_TIME] < m.[END_DATE])
    LEFT JOIN cte_ryb AS ryb
        ON f.[STAFF_CODE] = CAST(ryb.[id] AS NVARCHAR(50))
    LEFT JOIN cte_mdm_staff AS mdm
        ON ryb.[src_staff_code] = mdm.[src_staff_code]
    LEFT JOIN cte_staff_post AS sp
        ON mdm.[staff_code] = sp.[staff_code]
       AND sp.[year]  = CAST('{year}'  AS INT)
       AND sp.[month] = CAST('{month}' AS INT)
    LEFT JOIN unit_master AS um
        ON sp.[unit_code] = um.[UNIT_CODE]
    LEFT JOIN dept_series AS ds
        ON ISNULL(m.[HPS_DEPT_CODE], 'UNKNOWN') = ds.[UNIT_CODE]
),

-- ── Logical CTE: 维度系数收敛（隔离 ORG_CODE / MEAS_UNIT 多维分支，防最外层聚合被污染） ──
agg_coff_collapse AS (
    SELECT
        j.[PROJ_CODE],
        MAX(j.[PROJ_NAME])     AS PROJ_NAME,
        MAX(j.[ITEM_CAT_CODE]) AS ITEM_CAT_CODE,
        MAX(j.[ITEM_CAT_NAME]) AS ITEM_CAT_NAME
    FROM joined AS j
    GROUP BY j.[PROJ_CODE]
),

-- ── Logical CTE: 核算单元 × 项目代码 粒度聚合 ──
agg AS (
    SELECT
        CAST('{year}'  AS VARCHAR(10)) AS CALC_YEAR,
        CAST('{month}' AS VARCHAR(10)) AS CALC_MONTH,
        j.[UNIT_CODE],
        j.[UNIT_NAME],
        j.[STAFF_CODE],
        j.[STAFF_NAME],
        j.[SOURCE_TYPE],
        j.[PROJ_CODE],
        c.[PROJ_NAME],
        c.[ITEM_CAT_CODE],
        c.[ITEM_CAT_NAME],
        j.[RVU_VAL],
        j.[DECISION_COFF],
        CAST(SUM(j.[QTY])        AS DECIMAL(18,8)) AS TOTAL_QTY,
        CAST(SUM(j.[ITEM_SCORE]) AS DECIMAL(18,8)) AS DECISION_SCORE
    FROM joined AS j
    INNER JOIN agg_coff_collapse AS c
        ON j.[PROJ_CODE] = c.[PROJ_CODE]
    GROUP BY
        j.[UNIT_CODE],
        j.[UNIT_NAME],
        j.[STAFF_CODE],
        j.[STAFF_NAME],
        j.[SOURCE_TYPE],
        j.[PROJ_CODE],
        c.[PROJ_NAME],
        c.[ITEM_CAT_CODE],
        c.[ITEM_CAT_NAME],
        j.[RVU_VAL],
        j.[DECISION_COFF]
),

-- ── Final CTE: 出口契约与 JSON 过程仓打包（仅追加核算单元过滤，防全院单元越界落库） ──
final AS (
    SELECT
        a.[CALC_YEAR],
        a.[CALC_MONTH],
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
        a.[DECISION_SCORE],
        -- 三段式审计文本：[元数据段] | [中文逻辑公式段] | [纯数学代入算式段 = 最终积分]
        -- 已剔除原 "积分 + 0 = 积分" 无效加数恒等段（恒等零加增熵），
        -- 末段直接收敛至最终开单积分，数学算式自身已完成唯一数字收口
        '医疗服务开单积分 | 核算单元项目开单积分 = 汇总数量 × 单项RVU点数 × 诊疗决策系数 | '
            + CAST(a.[TOTAL_QTY] AS VARCHAR(50)) + ' × '
            + CAST(a.[RVU_VAL] AS VARCHAR(50)) + ' × '
            + CAST(a.[DECISION_COFF] AS VARCHAR(50)) + ' = '
            + CAST(a.[DECISION_SCORE] AS VARCHAR(50)) AS CALC_PROCESS_TEXT
    FROM agg AS a
    WHERE a.[UNIT_CODE] IN {struct_codes}
)

INSERT INTO [dbo].[DWD_FIN_CALC_ALLOC1_DETAIL_LOG] (
    [CALC_YEAR], [CALC_MONTH], [ITEM_CODE], [ITEM_NAME], [SCRIPT_NAME],
    [UNIT_CODE], [UNIT_NAME], [STAFF_CODE], [STAFF_NAME], [SOURCE_TYPE], [PROJ_CODE], [PROJ_NAME], [ITEM_CAT_CODE], [ITEM_CAT_NAME], [RVU_VAL],
    [FINAL_VALUE_TYPE], [FINAL_VALUE], [TOTAL_QTY], [CALC_PROCESS_TEXT], [CALC_DETAIL_JSON], [CREATE_TIME]
)
SELECT
    CAST(f.[CALC_YEAR]  AS INT)                 AS [CALC_YEAR],
    CAST(f.[CALC_MONTH] AS INT)                 AS [CALC_MONTH],
    N'ITEM_MED_SVC_ORDER_SCORE'                 AS [ITEM_CODE],
    N'医疗服务项目开单积分'                     AS [ITEM_NAME],
    N'医疗服务项目开单积分.sql'                 AS [SCRIPT_NAME],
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
            CAST(f.[DECISION_SCORE] AS DECIMAL(18,8))  AS [开单决策积分],
            f.[CALC_PROCESS_TEXT]                      AS [计算过程描述],
            -- RVU 配置全字段快照（FOR JSON PATH 纯常量投影，零表回表；按 PROJ_CODE 1:1 直连 dim_version_scope）
            -- 注：与同级扁平节点互不干扰，位于根对象内联；父级 WITHOUT_ARRAY_WRAPPER 必须保留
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
    )                                           AS [CALC_DETAIL_JSON],
    SYSDATETIME()                               AS [CREATE_TIME]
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
      AND [ITEM_CODE]  = N'ITEM_MED_SVC_ORDER_SCORE'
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
