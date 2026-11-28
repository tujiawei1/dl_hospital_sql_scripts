/* ===============================================================================
   Relative Path : sqlserver/PERF_CUSTOM_ASSET_REGISTRY.sql
   说明: 字段命名统一 — tenant_code 改为 org_code（与库内 28 张表的 ORG_CODE 对齐）
   =============================================================================== */
IF COL_LENGTH('dbo.dim_tenant_custom', 'tenant_code') IS NOT NULL
   AND COL_LENGTH('dbo.dim_tenant_custom', 'org_code') IS NULL
BEGIN
    EXEC sp_rename 'dbo.dim_tenant_custom.tenant_code', 'org_code', 'COLUMN';
    PRINT N'tenant_code 已重命名为 org_code';
END
ELSE PRINT N'无需重命名';

SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME='dim_tenant_custom' ORDER BY ORDINAL_POSITION;