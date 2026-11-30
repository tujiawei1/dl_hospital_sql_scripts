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
