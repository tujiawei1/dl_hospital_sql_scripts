## [2026-12-02 16:45:00] 新增报表：员工绩效（扣除固定部分后）及科室内占比 · 指定人员

- **新增文件**：`analyses/报表_员工绩效_指定人员及科室占比.sql`
- **数据源**：仅 `ads_emp_monthly_performance_m`
- **口径**：
  - 个人值 = `performance_after_fixed_deduction`
  - 科室内合计 = 该「核算单元 × 账期」内**全部员工**合计（不受指定人员过滤影响）
  - 占比 = 个人值 ÷ 科室合计（合计为 0 兜底 0）
- **人员过滤**：最外层 `WHERE STAFF_CODE IN (...)`，含 9 人：
  1229 潘晓蕾 / 129F 陆霜霜 / 1091 祝洁 / 1269 王朋 / 12DA 刘诚诚 / 1298 李忠颖 / 2403 崔雯雯 / 2322 王晓庆 / 12AE 许红娜
- **实测**（2026-09）：9 人均有数据；科室合计与占比正常（如 100005 外科护士合计 159,266.00，潘晓蕾 8.8073%）。

## [2026-12-01 17:30:00] 就诊类型改造：2026-09 改前改后实测对拍通过

- **修复**：`一次分配/医疗服务项目执行积分.sql` 的 `fact_raw` GROUP BY 漏加 `a.[来源]`（首跑报“列不在聚合/GROUP BY”），已补。
- **实测（2026-09，旧版取自 commit 9adff96，新版为当前工作区）**：

  | 核算项 | 改前行数 | 改后行数 | 积分合计 | 数量合计 |
  |---|---|---|---|---|
  | 医疗服务项目开单积分 | 6,746 | 6,898（+152） | 767,134.1463 = 767,134.1463 | 483,544.5 = 483,544.5 |
  | 开单积分（按人归集） | 5,796 | 5,972（+176） | 767,134.1463 = 767,134.1463 | 483,544.5 = 483,544.5 |
  | 医疗服务项目执行积分 | 625 | 792（+167） | 2,621,846.6300 = 2,621,846.6300 | 522,918.5 = 522,918.5 |

- **结论**：行数 +495（+3.5%），**积分与数量合计完全一致**；`SOURCE_TYPE` 分布为 门诊/住院 两类。
- **数据状态**：本地 2026-09 三核算项现为新口径结果（旧版已备份于 `TMP_OS_SRC_BAK`）。

## [2026-12-01 17:10:00] patches 旧命名文件统一为时间戳格式

- **迁移**：`sqlserver/patches/` 中 5 个旧命名文件按 git 首次提交时间重命名：
  - `UPDATE_DIM_DEPT_ITEM_EXEC_RATIO_HPS_MAPPING.sql` → `202609141406_update_dim_dept_item_exec_ratio_hps_mapping.sql`
  - `PATCH_UPDATE_OUT_HOSP_ITEM_COFF.sql` → `202609221723_update_out_hosp_item_coff.sql`
  - `PATCH_UPDATE_DEPT_ITEM_EXEC_RATIO_OUT_HOSP.sql` → `202609221727_update_dept_item_exec_ratio_out_hosp.sql`
  - `patch_clean_ads_emp_monthly_performance_m_codes.sql` → `202610051741_clean_ads_emp_monthly_performance_m_codes.sql`
  - `PATCH_dwd_fin_reward_punish_detail_add_origin.sql` → `202611012111_patch_dwd_fin_reward_punish_detail_add_origin.sql`
- **现状**：`patches/` 16 个文件全部符合 `YYYYMMDDHHmm_动作_对象.sql`。
- **注意**：历史文档中的旧路径需按新位置查找（不回改历史文档）。

## [2026-12-01 17:00:00] SQL 目录规范化：DDL 与补丁/种子分离

- **规则**：`AGENTS.md` 新增《SQL 目录与命名规范》
  - `sqlserver/` 根目录仅放建表/索引定义（无时间戳、幂等）；
  - `sqlserver/patches/` 放一次性变更，命名 `YYYYMMDDHHmm_动作_对象.sql`（时间戳取首次提交时间）；
  - `sqlserver/seed/` 放初始化/配置数据；`sqlserver/diag/` 放只读诊断。
- **迁移**：
  - 10 个补丁 → `sqlserver/patches/`；
  - 5 个种子/配置 → `sqlserver/seed/`；
  - `20260915_create_dim_work_calendar.sql` → `sqlserver/dim_work_calendar.sql`（结构定义去日期前缀）。
- **影响**：历史文档/CHANGELOG 中的旧路径需按新位置查找（历史文档不回改）。

## [2026-12-01 16:35:00] 修复：唯一键迁移脚本误用 DROP INDEX

- **现象**：`不允许对索引 ... 显式地使用 DROP INDEX。该索引正用于 UNIQUE KEY 约束的强制执行 (3723)`。
- **根因**：`UQ_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BIZ` 是 **UNIQUE 约束**（`CONSTRAINT ... UNIQUE`），
  不是裸索引，`DROP INDEX` 不允许；必须 `ALTER TABLE ... DROP CONSTRAINT`。
- **修复**：迁移脚本第 4 节改为 `DROP CONSTRAINT` + `ADD CONSTRAINT ... UNIQUE NONCLUSTERED`（含 SOURCE_TYPE），
  幂等判断改为查 `sys.key_constraints`；回滚段同步修正。
- **本地验证**：执行通过；唯一键现为 9 维（含 SOURCE_TYPE）；数据行数 76,671 = 备份行数；
  回填结果：门诊 13,376 行、NULL 63,295 行。

## [2026-12-01 16:15:00] 核算层新增「就诊类型」维度（门诊/住院）

- **决策**：客户要求核算层区分门诊/住院；该维度必须进入粒度（否则同键撞车），故扩展唯一键为 9 维。
- **DDL 更新**：`sqlserver/DWD_FIN_CALC_ALLOC1_DETAIL_LOG.sql` 加 `SOURCE_TYPE NVARCHAR(20) NULL` 并入唯一键。
- **生产迁移脚本**：`sqlserver/MIGRATE_DWD_ALLOC1_ADD_SOURCE_TYPE.sql`
  - 表级备份 → 加列 → 回填门诊诊察类 3 个核算项为「门诊」→ 重建唯一键（**只重建索引，不重建表**）→ 校验 → 回滚说明。
- **改动的核算脚本（3 个）**：开单积分、开单积分_按人归集、执行积分（`来源` 进入 SELECT / GROUP BY / INSERT，读取块补「就诊类型」）。
- **不改**：门诊诊察类 3 个脚本（恒为门诊）；专项激励金额；其余非收费类核算项（`SOURCE_TYPE` 为 NULL = 不适用）。
- **2026-09 测算**：行数 14,049 → 约 14,461（+412，+2.9%）；按单元汇总金额/数量不变。
- **验证**：SQL 未执行（交由用户在生产/测试库按序执行）。

## [2026-11-30 16:55:00] 修复：开单积分_按人归集 未匹配人员塌缩 UNKNOWN 撞键

- **现象**：重复键 `(2026,9,...,100025,12040000100L0001,开单人员,UNKNOWN,NONE)`。
- **根因**：回退口径下未匹配人员全部落 `STAFF_CODE='UNKNOWN'`，而 `GROUP BY` 含姓名 → 同键多行。
- **修复**：人员编码改为三级兜底：主数据工号 → `HIS:<开单人员代码>` → `UNKNOWN`；
  姓名取该人员代码对应名称；未匹配人员不再合并成一行，也不撞唯一键。
- **验证**：未执行（交由用户手动重跑）。

## [2026-11-30 16:40:00] 修复：开单积分_按人归集 RVU 拆行导致唯一键冲突

- **根因**：同一（单元×人×项目）下，开单科室跨多个职系时 RVU 不同；`RVU_VAL` 在 `GROUP BY` 中被当粒度，
  而唯一键不含 RVU → 同键拆两行。
- **修复**：`RVU_VAL` 移出 `GROUP BY`，改为【数量×决策系数加权】的有效点数：
  `SUM(数量×RVU×系数) ÷ SUM(数量×系数)`；积分仍按逐行求和（与按科室口径总额一致）。
- **影响**：落库 `RVU_VAL` 语义 = 该组有效点数（跨职系时为加权值），`FINAL_VALUE` 不变。
- **验证**：未执行（交由用户手动重跑）。

## [2026-11-30 16:25:00] 修复：开单积分_按人归集 再次唯一键冲突（名称不一致）

- **现象**：`(2026,9,ITEM_MED_SVC_ORDER_SCORE_BY_STAFF,100019,311400027L0029,开单人员,1152,NONE)` 重复。
- **根因**：唯一键不含名称列，但 `GROUP BY` 含 `UNIT_NAME` / `STAFF_NAME` / `PROJ_NAME`；
  岗位系数表与映射表对同一单元的名称写法不同、同一工号姓名写法不同，导致同键拆成两行。
- **修复**：
  - 新增 `unit_master`（`T_DEPARTMENT` 按 CODE 唯一取名称）统一单元名称；
  - 新增 `cte_staff_name`（按开单人员代码取姓名）统一人员姓名；
  - `PROJ_NAME` 改取 `dim_version_scope`（维表单一来源），不再取事实表写法。
- **验证**：未执行（交由用户手动重跑）。

## [2026-11-30 16:10:00] 对齐：开单积分_按人归集 与按科室口径总额一致

- **修改文件**：`一次分配/医疗服务项目开单积分_按人归集.sql`
- **口径调整**：
  - RVU 改为按【开单科室映射单元】职系计算（逐行积分与按科室口径一致 → 总额相等）；
  - 归集单元优先取人员岗位系数单元，**未匹配时回退开单科室映射单元**（不再丢行）；
  - 新增 `dept_dict` / `order_unit` 两个 CTE（按账期窗口取最新映射，避免全表二次扫描事实表）。
- **预期**：两版本 `SUM(FINAL_VALUE)` 相等；行数与单元分布不同（归集维度不同）。
- **验证**：未执行（交由用户手动重跑对比）。

## [2026-11-30 15:45:00] 新增：医疗服务项目开单积分_按人归集；删除执行积分_按人归集

- **新增**：`一次分配/医疗服务项目开单积分_按人归集.sql`
  - 粒度 = 核算单元 × 开单医生 × 项目；核算单元由 `cte_staff_post`（岗位系数月度明细）决定；
  - 积分 = 汇总数量 × 动态开单 RVU（按单元职系 1001/1011/1036 路由）× 诊疗决策系数；
  - 落库 `ITEM_CODE=ITEM_MED_SVC_ORDER_SCORE_BY_STAFF`，含 `STAFF_CODE/STAFF_NAME`；读取块同口径输出开单人工号/姓名；
  - 已按上一轮教训：`fact_raw` 只按开单人员代码分组，`agg` 剔除 `UNKNOWN/未匹配`，避免唯一键冲突。
- **删除**：`一次分配/医疗服务项目执行积分_按人归集.sql`（已测试完成，按用户要求移除）。
- **验证**：未执行（交由用户手动测试）。

## [2026-11-30 15:20:00] 修复：执行积分_按人归集 唯一键冲突

- **现象**：执行脚本报 `UQ_DWD_FIN_CALC_ALLOC1_DETAIL_LOG_BIZ` 冲突，重复键含 `未匹配 / UNKNOWN`。
- **根因**：未匹配岗位系数的执行人员被兜底成 `UNIT_CODE='未匹配'`、`STAFF_CODE='UNKNOWN'`，
  而 `GROUP BY` 含 `STAFF_NAME`，同一项目下多个不同姓名 → 同键多行。
- **修复**：`fact_raw` 只按执行人员代码分组（姓名取标签列）；`agg` 增加 `STAFF_CODE <> 'UNKNOWN'`、`UNIT_CODE <> '未匹配'` 过滤。
- **验证**：未执行（交由用户手动重跑）。

## [2026-11-30 15:00:00] 新增：医疗服务项目执行积分_按人归集

- **新增文件**：`一次分配/医疗服务项目执行积分_按人归集.sql`
- **变更类型**：新增脚本
- **口径**：粒度=核算单元 × 执行人员 × 项目；积分=汇总数量 × 动态执行RVU × 执行系数；
  核算单元由 `cte_staff_post`（`ads_dept_post_coefficient_m`）决定，不使用执行科室角色比例。
- **落库**：`ITEM_CODE=ITEM_MED_SVC_EXEC_SCORE_BY_STAFF`（与 `ITEM_MED_SVC_EXEC_SCORE` 并存），含 `STAFF_CODE/STAFF_NAME`。
- **待确认**：若要以本口径替换原执行积分，需同步切换《一次分配最终绩效金额.sql》的 ITEM_CODE。
- **验证**：未执行（按仓库规范由用户手动测试）。

## [2026-11-30 13:10:00] 一次分配·开单积分：读取块补「开单人工号 / 开单医生」两列

- **修改文件**：`一次分配/医疗服务项目开单积分.sql`
- **变更类型**：接口读取列扩展（配套重大更改）
- **变更内容**：`CTE_DWD_READ_ALIAS` 在 `[核算单元名称]` 之后补投影
  `[STAFF_CODE] AS [开单人工号]`、`[STAFF_NAME] AS [开单医生]`；
  第二区块外层 `struct_code / struct_name / result_value` 契约与 `GROUP BY` **零改动**，仅明细读取多两列。
- **验证**：CTE 单独执行返回正常（示例：100001 治疗科医生 / 180 刘俊）。

## [2026-11-30 12:50:00] 【重大更改】一次分配·医疗服务项目开单积分：粒度下沉到开单医生

- **修改文件**：`一次分配/医疗服务项目开单积分.sql`
- **变更类型**：重大逻辑变更（落库粒度）
- **变更内容**：
  - 落库粒度由「核算单元 × 项目」细化为「核算单元 × **开单医生** × 项目」；
  - `fact_raw` 增补 `[开单人员代码]/[开单人]`（空值兜底 `UNKNOWN/未知开单医生`）；`joined` 透传；
  - `agg` 的 `GROUP BY` 追加 `STAFF_CODE/STAFF_NAME`；`final`/`INSERT` 落库 `[STAFF_CODE]/[STAFF_NAME]`；
  - `CALC_DETAIL_JSON` 增补 `[开单人工号]/[开单医生]` 节点；唯一键已含 `STAFF_CODE`，无需改表。
- **业务逻辑**：RVU 职系动态路由、决策系数、剔除大类、时间窗、幂等 DELETE、第二区块 `struct_code/struct_name/result_value` 契约全部零改动。
- **2026-09 实测验证**：
  - 旧粒度 1,401 行、积分 767,134.14630000、数量 483,544.50000000；
  - 新粒度 6,746 行（106 位开单医生），按 单元×项目 汇总后与旧粒度 `EXCEPT` 双向差集均为 0，积分/数量完全一致；
  - 结论：行数约 4.8 倍膨胀，汇总值不变。
- **说明**：2026-10 已定稿不执行；本脚本自下月起使用。测试后本地已按备份还原 2026-09 数据（1,402 行）。


## [2026-11-24 11:45:00] 修复：科室编辑选 3 个负责人报“将截断字符串”

- **现象**：科室管理 → 编辑 → 负责人选 3 人保存，后端 `BatchUpdateException: 将截断字符串或二进制数据`；选 1~2 人正常。
- **根因**：`field_operations.raw_value` 为 `VARCHAR(50)`，存负责人 ID 串（1 个 ID=19 字符，3 个=59 字符）超长。
  写入链路：`DepartmentServiceImpl.updateDepartmentById` → `fieldOperationsService.generateFieldOperations` → MP `saveBatch`。
- **修复**：新增 `sqlserver/FIX_FIELD_OPERATIONS_RAW_VALUE.sql`，将列加宽至 `VARCHAR(255)`（与 `old_value/new_value` 对齐）。
- **影响**：仅放宽长度，不改数据，无需重启后端。

## [2026-11-27 12:10:00] 文档：科室负责人绩效操作指南导出 Word

- **新增**：`docs/科室负责人绩效操作指南.docx`（由同名 Markdown 转换，含 6 张截图、9 张表格）。
- **转换口径**：标题层级映射为 Word 标题样式；表格用 Table Grid；图片居中 + 图注（图1~图6）；正文中文用微软雅黑、代码用 Consolas。
- **未改动**：Markdown 源文件保持原样，后续以 md 为准，Word 为分发版本。

## [2026-11-28 01:30:00] 新增统筹分配权限上线脚本（含手术室授权）

- **新增**：`sqlserver/PERF_AUTH_SCOPE_SETUP.sql`（幂等，可重复执行）
  1. 表结构升级：`ads_perf_dept_user_auth` 加 `resource_type/resource_code/action`，老数据回填 `UNIT`，`unit_code` 放宽可空；
  2. 授权数据：护理部主任 林杰（0086）→ 单元 **12 个（护理系列 11 + 手术室 100006）** + 池 `POOL_NURSE`；
  3. 末尾输出校验结果。
- **口径**：授权使用**显式单元清单**，不按职系推导（保证跨职系配置也能授权）。
- **验证**：在本机库执行成功：`TRANSFER_ADMIN` → UNIT 12 行 / POOL 1 行。

## [2026-11-30 10:20:00] 开单积分报表性能：索引脚本（实测结论已写入）

- **新增**：`sqlserver/PERF_IDX_REPORT_ORDER_SCORE.sql`（幂等，无 GO，可直接生产执行）
- **实测**：优化前 11.4s → P1 索引 10.6s（约 7%）→ 加覆盖索引 11.3s（无收益，已弃用并未启用）
- **结论**：瓶颈为逐行 `OUTER APPLY`；JOIN + ROW_NUMBER 改写实测 5.0s，需部署后端代码
- **回滚**：脚本末尾附 `DROP INDEX`
