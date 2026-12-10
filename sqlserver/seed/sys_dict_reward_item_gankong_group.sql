/* ===============================================================================
  Relative Path : sqlserver/seed/sys_dict_reward_item_gankong_group.sql
  用途: 在字典 reward_item（奖惩项目）中新增「医院感控考核小组」
  编码规则: 沿用既有数字序列（100001~100006 之后为 100007）
  幂等: 可重复执行（按 dict_type_code + name 判重）
  =============================================================================== */

DECLARE @name NVARCHAR(100) = N'医院感控考核小组';
DECLARE @type NVARCHAR(100) = N'reward_item';

IF NOT EXISTS (
    SELECT 1 FROM dbo.sys_dict
    WHERE dict_type_code = @type AND name = @name AND delete_flag = 0
)
BEGIN
    DECLARE @code NVARCHAR(50) = (
        SELECT CAST(MAX(CAST(code AS INT)) + 1 AS NVARCHAR(50))
        FROM dbo.sys_dict
        WHERE dict_type_code = @type AND ISNUMERIC(code) = 1 AND delete_flag = 0
    );

    DECLARE @id BIGINT = (SELECT ISNULL(MAX(id), 0) + 1 FROM dbo.sys_dict);

    INSERT INTO dbo.sys_dict
        (id, dict_type_id, name, code, particulars, status,
         create_user, create_time, modify_user, modify_time,
         delete_flag, dict_type_code, color, sort)
    VALUES
        (@id, NULL, @name, @code, NULL, 1,
         NULL, SYSDATETIME(), NULL, NULL,
         0, @type, '', 0);

    PRINT N'已新增：' + @name + N'（code=' + @code + N'）';
END
ELSE
    PRINT N'已存在，跳过：' + @name;

SELECT code, name, sort, status
FROM dbo.sys_dict
WHERE dict_type_code = @type AND ISNUMERIC(code) = 1 AND delete_flag = 0
ORDER BY CAST(code AS INT);
