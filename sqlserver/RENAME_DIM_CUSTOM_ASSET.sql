/* ===============================================================================
   Relative Path : sqlserver/RENAME_DIM_CUSTOM_ASSET.sql
   说明: 表名与字段名统一 — dim_tenant_custom → dim_custom_asset
         （org_code 已与库内 ORG_CODE 对齐；表名同步去掉 tenant 概念）
   =============================================================================== */
IF OBJECT_ID('dbo.dim_tenant_custom', 'U') IS NOT NULL
   AND OBJECT_ID('dbo.dim_custom_asset', 'U') IS NULL
BEGIN
    EXEC sp_rename 'dbo.dim_tenant_custom', 'dim_custom_asset';
    PRINT N'表已重命名为 dim_custom_asset';
END
ELSE PRINT N'无需重命名';

SELECT name FROM sys.tables WHERE name LIKE '%custom%';