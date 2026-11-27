/* ===============================================================================
   Relative Path : sqlserver/MENU_DALIAN_ORDER_SCORE_REPORT.sql
   用途: 新增定制报表菜单「开单积分明细」（报表中心 → 开单积分明细）
   说明: 仅大连市皮肤病医院定制；下线时把 DELETE_FLAG 置 1 即可
   =============================================================================== */
DECLARE @menu_id BIGINT = 2026112800000000001;
DECLARE @parent_id BIGINT = 1; -- 报表中心

IF NOT EXISTS (SELECT 1 FROM dbo.T_RESOURCE_INFO WHERE PATH = N'/reportCenter/orderScore')
BEGIN
    INSERT INTO dbo.T_RESOURCE_INFO
        (ID, NAME, PATH, COMPONENT, MENU_TYPE, PARENT_ID, PARENT_NAME,
         IS_HIDE, STATUS, DELETE_FLAG, SORT_NUMBER, CREATE_USER, CREATE_TIME, MODIFY_USER, MODIFY_TIME)
    VALUES
        (@menu_id, N'开单积分明细', N'/reportCenter/orderScore', N'orderScoreReport', 1, @parent_id, N'报表中心',
         '0', 1, 0, 90, 1968504173607608321, SYSDATETIME(), 1968504173607608321, SYSDATETIME());
    PRINT N'菜单已新增';
END
ELSE
    PRINT N'菜单已存在，跳过';

SELECT ID, NAME, PATH, COMPONENT, PARENT_ID, IS_HIDE, STATUS, DELETE_FLAG FROM dbo.T_RESOURCE_INFO
WHERE PATH = N'/reportCenter/orderScore';