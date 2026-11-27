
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
