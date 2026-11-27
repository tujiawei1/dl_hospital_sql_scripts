/* ===============================================================================
   Relative Path : sqlserver/PERF_AUTH_SCOPE_SETUP.sql

   用途: 「统筹分配」数据权限上线脚本（一次执行，可重复执行 = 幂等）
        1) 把 ads_perf_dept_user_auth 升级为通用数据权限表：加 resource_type / resource_code / action
           老数据回填为 UNIT，unit_code 放宽为可空（池授权行不需要单元编码）
        2) 为护理部主任（林杰 0086）配置授权：
           - 单元：护理系列 11 个单元 + 手术室（100006），共 12 个（显式清单，不按职系推导）
           - 池  ：POOL_NURSE（护理部）
        3) 末尾输出校验结果

   适用: 生产 / 测试 均可执行；可重复执行（先删同 staff_code + auth_type 的旧行再插入）
   影响: 仅新增可空列 + 元数据变更 + 少量授权行；老代码读 unit_code 不受影响（双写兼容）
   =============================================================================== */

/* ── 1. 表结构升级（幂等） ── */
IF COL_LENGTH('dbo.ads_perf_dept_user_auth', 'resource_type') IS NULL
    ALTER TABLE dbo.ads_perf_dept_user_auth ADD resource_type NVARCHAR(20) NULL;
IF COL_LENGTH('dbo.ads_perf_dept_user_auth', 'resource_code') IS NULL
    ALTER TABLE dbo.ads_perf_dept_user_auth ADD resource_code NVARCHAR(100) NULL;
IF COL_LENGTH('dbo.ads_perf_dept_user_auth', 'action') IS NULL
    ALTER TABLE dbo.ads_perf_dept_user_auth ADD action NVARCHAR(20) NULL;

/* 老数据回填：全部视为 UNIT 资源（双写 unit_code，老代码继续可用） */
UPDATE dbo.ads_perf_dept_user_auth
   SET resource_type = 'UNIT',
       resource_code = unit_code,
       action        = ISNULL(action, 'MANAGE')
 WHERE resource_type IS NULL;

/* 池授权行没有单元编码，unit_code 放宽为可空（仅元数据变更） */
IF EXISTS (
    SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_NAME = 'ads_perf_dept_user_auth' AND COLUMN_NAME = 'unit_code' AND IS_NULLABLE = 'NO'
)
    ALTER TABLE dbo.ads_perf_dept_user_auth ALTER COLUMN unit_code NVARCHAR(100) NULL;

/* ── 2. 授权数据：护理部主任 ── */
DECLARE @staff_code VARCHAR(50)   = '0086';
DECLARE @staff_name NVARCHAR(100) = N'林杰';
DECLARE @org_code   VARCHAR(50)   = '1001';
DECLARE @org_name   NVARCHAR(200) = N'大连市皮肤病医院';
DECLARE @auth_type  VARCHAR(20)   = 'TRANSFER_ADMIN';

/* 显式清单：护理系列 11 个 + 手术室（100006）。不按职系推导，避免“配置跨职系”时判错 */
DECLARE @units TABLE (unit_code VARCHAR(60) PRIMARY KEY);
INSERT INTO @units (unit_code) VALUES
    ('100002'),  -- 治疗科护士
    ('100005'),  -- 外科护士（含门诊、病房）
    ('100006'),  -- 手术室（麻醉医生、护士）
    ('100008'),  -- 变态反应科护士
    ('100013'),  -- 毛发护士
    ('100016'),  -- 日间治疗中心护士
    ('100018'),  -- 中医美容科护士
    ('100020'),  -- 皮肤科护士（处置室等）
    ('100022'),  -- 中医外治科护士
    ('100026'),  -- 皮肤一病房护士
    ('100028'),  -- 皮肤二病房护士
    ('100030');  -- 皮肤三病房护士

/* 幂等清理：只清该人该类型，不动其他人的 LEADER 授权 */
DELETE FROM dbo.ads_perf_dept_user_auth
 WHERE staff_code = @staff_code AND auth_type = @auth_type;

/* 单元授权（名称从部门字典取，取不到则用编码兜底） */
INSERT INTO dbo.ads_perf_dept_user_auth
    (org_code, org_name, unit_code, unit_name, staff_code, staff_name, auth_type,
     resource_type, resource_code, action, create_user, create_time)
SELECT @org_code, @org_name, u.unit_code,
       ISNULL(t.NAME, u.unit_code),
       @staff_code, @staff_name, @auth_type,
       'UNIT', u.unit_code, 'MANAGE', 'setup', SYSDATETIME()
FROM @units AS u
LEFT JOIN dbo.T_DEPARTMENT AS t WITH (NOLOCK)
    ON t.CODE = u.unit_code AND ISNULL(t.DELETE_FLAG, 0) = 0;

/* 池授权：护理部 */
INSERT INTO dbo.ads_perf_dept_user_auth
    (org_code, org_name, unit_code, unit_name, staff_code, staff_name, auth_type,
     resource_type, resource_code, action, create_user, create_time)
VALUES (@org_code, @org_name, NULL, NULL, @staff_code, @staff_name, @auth_type,
        'POOL', 'POOL_NURSE', 'MANAGE', 'setup', SYSDATETIME());

/* ── 3. 校验输出 ── */
SELECT staff_code, staff_name, auth_type, resource_type, COUNT(1) AS 行数
FROM dbo.ads_perf_dept_user_auth
WHERE staff_code = @staff_code
GROUP BY staff_code, staff_name, auth_type, resource_type;

SELECT resource_type, COUNT(1) AS 全表行数
FROM dbo.ads_perf_dept_user_auth
GROUP BY resource_type;
