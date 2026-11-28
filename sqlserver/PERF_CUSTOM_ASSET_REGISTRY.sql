/* ===============================================================================
   Relative Path : sqlserver/PERF_CUSTOM_ASSET_REGISTRY.sql
   用途: 定制资产登记表（报表 / 菜单 / 脚本 / 接口 等），按机构编码（tenant_code）管理
         报表中心据此展示「定制」卡片；换医院/换编码后自动不展示；下线只改 enabled
   说明: 幂等，可重复执行
   =============================================================================== */
IF OBJECT_ID('dbo.dim_tenant_custom', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.dim_tenant_custom (
        id           BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        custom_code  VARCHAR(60)   NOT NULL,   -- 资产编码（前端组件 key / 路由 name）
        custom_name  NVARCHAR(100) NOT NULL,   -- 展示名
        custom_type  VARCHAR(20)   NOT NULL,   -- REPORT / MENU / SCRIPT / API
        org_code     VARCHAR(20)   NOT NULL,   -- 机构编码（perf.org.code，与库内 ORG_CODE 对齐）
        path         NVARCHAR(200) NULL,       -- 组件路径或接口前缀
        description  NVARCHAR(500) NULL,
        enabled      INT           NOT NULL DEFAULT(1),
        remark       NVARCHAR(200) NULL,
        create_time  DATETIME2     NOT NULL DEFAULT(SYSDATETIME())
    );
    PRINT N'dim_tenant_custom 已创建';
END
ELSE PRINT N'dim_tenant_custom 已存在，跳过建表';

/* 幂等登记：大连（1001）的两个定制报表 */
MERGE dbo.dim_tenant_custom AS t
USING (SELECT 'orderScore' AS custom_code) AS s
ON t.custom_code = s.custom_code AND t.org_code = '1001'
WHEN NOT MATCHED THEN
    INSERT (custom_code, custom_name, custom_type, org_code, path, description, enabled)
    VALUES ('orderScore', N'开单积分明细', 'REPORT', '1001',
            'views/reportCenter/dalianOrderScore/index.vue',
            N'按核算单元 × 开单医生 × 项目展示数量与金额（定制，不落库）', 1);

MERGE dbo.dim_tenant_custom AS t
USING (SELECT 'postCoefficient' AS custom_code) AS s
ON t.custom_code = s.custom_code AND t.org_code = '1001'
WHEN NOT MATCHED THEN
    INSERT (custom_code, custom_name, custom_type, org_code, path, description, enabled)
    VALUES ('postCoefficient', N'科室岗位系数汇总', 'REPORT', '1001',
            'views/reportCenter/dalianPostCoefficient/index.vue',
            N'按核算单元/职系/岗位汇总人数、天数与系数（定制，含人员明细）', 1);

SELECT custom_code, custom_name, custom_type, org_code, enabled FROM dbo.dim_tenant_custom ORDER BY id;