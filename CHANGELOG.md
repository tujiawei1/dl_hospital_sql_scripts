
## [2026-11-24 11:45:00] 修复：科室编辑选 3 个负责人报“将截断字符串”

- **现象**：科室管理 → 编辑 → 负责人选 3 人保存，后端 `BatchUpdateException: 将截断字符串或二进制数据`；选 1~2 人正常。
- **根因**：`field_operations.raw_value` 为 `VARCHAR(50)`，存负责人 ID 串（1 个 ID=19 字符，3 个=59 字符）超长。
  写入链路：`DepartmentServiceImpl.updateDepartmentById` → `fieldOperationsService.generateFieldOperations` → MP `saveBatch`。
- **修复**：新增 `sqlserver/FIX_FIELD_OPERATIONS_RAW_VALUE.sql`，将列加宽至 `VARCHAR(255)`（与 `old_value/new_value` 对齐）。
- **影响**：仅放宽长度，不改数据，无需重启后端。
