/* ===============================================================================
  Relative Path : sqlserver/diag/diag_orphan_user_staff_link.sql
  用途: 只读诊断——找出 T_USER_INFO.staff_id 指向不存在员工记录的“孤儿账号”
  背景: 2026-12-09 发现 18 个账号无关联员工，导致列表/选人弹窗的工号、科室、岗位为空
  说明: 本脚本只读，不含任何写操作
  =============================================================================== */

SELECT u.id            AS user_id,
       u.name          AS user_name,
       u.account_no    AS account_no,
       u.staff_id      AS staff_id,
       u.create_time   AS create_time
FROM dbo.T_USER_INFO u WITH (NOLOCK)
LEFT JOIN dbo.T_STAFF s WITH (NOLOCK) ON s.id = u.staff_id
WHERE ISNULL(u.delete_flag, 0) = 0
  AND u.staff_id IS NOT NULL
  AND s.id IS NULL
ORDER BY u.create_time;

-- 汇总：孤儿账号数 / 有效用户数
SELECT COUNT(1) AS users_total,
       SUM(CASE WHEN s.id IS NULL AND u.staff_id IS NOT NULL THEN 1 ELSE 0 END) AS orphan_cnt,
       SUM(CASE WHEN u.staff_id IS NULL THEN 1 ELSE 0 END) AS no_staff_id
FROM dbo.T_USER_INFO u WITH (NOLOCK)
LEFT JOIN dbo.T_STAFF s WITH (NOLOCK) ON s.id = u.staff_id
WHERE ISNULL(u.delete_flag, 0) = 0;
