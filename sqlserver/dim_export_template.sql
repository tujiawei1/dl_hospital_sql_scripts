/* ===============================================================================
  Relative Path : sqlserver/dim_export_template.sql
  表: dim_export_template —— 定制导出模板（按机构登记列定义，避免列硬编码）
  幂等: 可重复执行
  =============================================================================== */

IF OBJECT_ID(N'dbo.[dim_export_template]', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.[dim_export_template] (
        [id]            BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        [template_code] VARCHAR(60)  NOT NULL,
        [org_code]      VARCHAR(20)  NOT NULL,
        [template_name] NVARCHAR(100) NULL,
        [columns_json]  NVARCHAR(MAX) NOT NULL,
        [enabled]       INT NOT NULL CONSTRAINT DF_dim_export_template_enabled DEFAULT (1),
        [create_time]   DATETIME2(0) NOT NULL CONSTRAINT DF_dim_export_template_create_time DEFAULT (SYSDATETIME()),
        CONSTRAINT UQ_dim_export_template UNIQUE ([template_code], [org_code])
    );
END;
