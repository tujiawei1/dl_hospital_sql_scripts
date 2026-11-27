/* ===============================================================================
   Relative Path : sqlserver/ALTER_PERF_DEPT_USER_AUTH_GENERIC_SCOPE.sql
   目的: 把「用户 × 核算单元」授权表升级为通用数据权限表（主体 × 资源 × 动作）
         - 新增 resource_type / resource_code / action
         - 老数据回填为 UNIT，老字段 unit_code 保留（双写兼容）
         - unit_code 放宽为可空（池授权行不需要单元编码）
   影响: 仅新增可空列 + 元数据变更；老代码读 unit_code 不受影响
   =============================================================================== */
IF COL_LENGTH('dbo.ads_perf_dept_user_auth', 'resource_type') IS NULL
    ALTER TABLE dbo.ads_perf_dept_user_auth ADD resource_type NVARCHAR(20) NULL;
IF COL_LENGTH('dbo.ads_perf_dept_user_auth', 'resource_code') IS NULL
    ALTER TABLE dbo.ads_perf_dept_user_auth ADD resource_code NVARCHAR(100) NULL;
IF COL_LENGTH('dbo.ads_perf_dept_user_auth', 'action') IS NULL
    ALTER TABLE dbo.ads_perf_dept_user_auth ADD action NVARCHAR(20) NULL;

UPDATE dbo.ads_perf_dept_user_auth
   SET resource_type = 'UNIT',
       resource_code = unit_code,
       action        = ISNULL(action, 'MANAGE')
 WHERE resource_type IS NULL;

IF EXISTS (
    SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_NAME='ads_perf_dept_user_auth' AND COLUMN_NAME='unit_code' AND IS_NULLABLE='NO'
)
    ALTER TABLE dbo.ads_perf_dept_user_auth ALTER COLUMN unit_code NVARCHAR(100) NULL;

SELECT resource_type, COUNT(1) AS cnt FROM dbo.ads_perf_dept_user_auth GROUP BY resource_type;