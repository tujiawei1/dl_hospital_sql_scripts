/* ===============================================================================
  Relative Path : sqlserver/patches/202612071015_add_export_feature_item.sql
  用途: 导出包支持「系统功能导出」条目；导出任务支持年月参数
  幂等: 可重复执行
  =============================================================================== */

IF COL_LENGTH('dbo.export_package_item', 'feature_code') IS NULL
    ALTER TABLE dbo.export_package_item ADD feature_code VARCHAR(60) NULL;

IF COL_LENGTH('dbo.export_task', 'from_year') IS NULL
    ALTER TABLE dbo.export_task ADD from_year INT NULL;

IF COL_LENGTH('dbo.export_task', 'from_month') IS NULL
    ALTER TABLE dbo.export_task ADD from_month INT NULL;

IF COL_LENGTH('dbo.export_task', 'to_year') IS NULL
    ALTER TABLE dbo.export_task ADD to_year INT NULL;

IF COL_LENGTH('dbo.export_task', 'to_month') IS NULL
    ALTER TABLE dbo.export_task ADD to_month INT NULL;

SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'export_package_item' AND COLUMN_NAME = 'feature_code'
UNION ALL
SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'export_task' AND COLUMN_NAME IN ('from_year', 'from_month', 'to_year', 'to_month');
