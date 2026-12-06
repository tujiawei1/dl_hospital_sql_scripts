/* ===============================================================================
  Relative Path : sqlserver/seed/dim_custom_asset_secondary_alloc_export.sql
  用途: 登记「科室二次分配额度填报」的导出模板（org_code=1001 大连市皮肤病医院）
        列序按该院要求：期初紧跟「科别」；无数据的列仅保留表头（key=blank）
  幂等: 可重复执行
  =============================================================================== */

DECLARE @json NVARCHAR(MAX) = N'{"columns":[
  {"key":"seq","label":"序号"},
  {"key":"userType","label":"类别"},
  {"key":"staffCode","label":"工号"},
  {"key":"staffName","label":"姓名"},
  {"key":"unitName","label":"科别"},
  {"key":"blank","label":"期初"},
  {"key":"blank","label":"绩效奖"},
  {"key":"blank","label":"管理奖"},
  {"key":"blank","label":"互联网医院绩效"},
  {"key":"blank","label":"奖惩"},
  {"key":"blank","label":"门诊扣款"},
  {"key":"amt","label":"发放合计"}
]}';

MERGE dbo.dim_export_template AS t
USING (SELECT N'secondary_alloc_export' AS custom_code) AS s
ON t.template_code = s.custom_code AND t.org_code = '1001'
WHEN MATCHED THEN
    UPDATE SET t.columns_json = @json, t.enabled = 1
WHEN NOT MATCHED THEN
    INSERT (template_code, template_name, org_code, columns_json, enabled)
    VALUES (N'secondary_alloc_export', N'二次分配额度填报导出模板', '1001', @json, 1);

SELECT template_code, org_code, enabled, LEN(columns_json) AS json_len FROM dbo.dim_export_template WHERE template_code = N'secondary_alloc_export';
