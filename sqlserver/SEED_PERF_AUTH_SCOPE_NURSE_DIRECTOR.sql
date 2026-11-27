/* ===============================================================================
   Relative Path : sqlserver/SEED_PERF_AUTH_SCOPE_NURSE_DIRECTOR.sql
   目的: 为「护理部主任（林杰 0086）」授权统筹分配范围
         - 单元：护理系列 11 个核算单元（resource_type='UNIT'）
         - 池  ：POOL_NURSE（resource_type='POOL'）
   幂等: 先按 staff_code + resource 删除同类型旧行，再插入
   =============================================================================== */
DECLARE @staff_code VARCHAR(50) = '0086';
DECLARE @staff_name NVARCHAR(100) = N'林杰';
DECLARE @org_code   VARCHAR(50) = '1001';
DECLARE @org_name   NVARCHAR(200) = N'大连市皮肤病医院';
DECLARE @auth_type  VARCHAR(20) = 'TRANSFER_ADMIN';

DELETE FROM dbo.ads_perf_dept_user_auth
WHERE staff_code = @staff_code AND auth_type = @auth_type;

-- 单元授权（护理系列）
INSERT INTO dbo.ads_perf_dept_user_auth
    (org_code, org_name, unit_code, unit_name, staff_code, staff_name, auth_type,
     resource_type, resource_code, action, create_user, create_time)
SELECT @org_code, @org_name, d.unit_code, d.unit_name, @staff_code, @staff_name, @auth_type,
       'UNIT', d.unit_code, 'MANAGE', 'seed', SYSDATETIME()
FROM (
    SELECT DISTINCT d.UNIT_CODE AS unit_code, d.UNIT_NAME AS unit_name
    FROM (
        SELECT UNIT_CODE, UNIT_NAME
        FROM DWD_FIN_CALC_ALLOC1_DETAIL_LOG WITH (NOLOCK)
        WHERE CALC_YEAR = 2026 AND CALC_MONTH = 10
          AND ITEM_CODE = N'ITEM_ALLOC1_FINAL_PERF_AMOUNT'
        GROUP BY UNIT_CODE, UNIT_NAME
    ) d
    INNER JOIN T_DEPARTMENT t WITH (NOLOCK)
        ON t.CODE = d.UNIT_CODE AND ISNULL(t.DELETE_FLAG, 0) = 0
    WHERE t.series_name = N'护理系列'
) d;

-- 池授权
INSERT INTO dbo.ads_perf_dept_user_auth
    (org_code, org_name, unit_code, unit_name, staff_code, staff_name, auth_type,
     resource_type, resource_code, action, create_user, create_time)
VALUES (@org_code, @org_name, NULL, NULL, @staff_code, @staff_name, @auth_type,
        'POOL', 'POOL_NURSE', 'MANAGE', 'seed', SYSDATETIME());

SELECT resource_type, COUNT(1) cnt FROM dbo.ads_perf_dept_user_auth
WHERE staff_code = @staff_code GROUP BY resource_type;