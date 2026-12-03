/* ===============================================================================
  Relative Path : sqlserver/seed/dim_custom_asset_voucher_export.sql
  用途: 登记定制报表「月度绩效工资明细（财务凭证）」到 dim_custom_asset
        （报表中心按 org_code + enabled 展示卡片）
  幂等: 可重复执行
  =============================================================================== */

MERGE dbo.dim_custom_asset AS t
USING (SELECT N'voucherExport' AS custom_code) AS s
ON t.custom_code = s.custom_code AND t.org_code = '1001'
WHEN NOT MATCHED THEN
    INSERT (custom_code, custom_name, custom_type, org_code, path, description, enabled)
    VALUES (N'voucherExport', N'月度绩效工资明细（财务凭证）', 'REPORT', '1001',
            'views/reportCenter/dalianVoucherExport/index.vue',
            N'签认底账导出财务凭证；系统无数据列（绩效奖/管理奖/互联网医院绩效/奖惩/门诊扣款/期初）留空由财务填写', 1);

SELECT custom_code, custom_name, org_code, enabled FROM dbo.dim_custom_asset ORDER BY id;
