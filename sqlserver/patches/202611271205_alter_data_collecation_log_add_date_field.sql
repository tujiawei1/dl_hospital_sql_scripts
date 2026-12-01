/* ===============================================================================
   Relative Path : sqlserver/ALTER_DATA_COLLECATION_LOG_ADD_DATE_FIELD.sql
   目的: 接口日志记录“数据窗口按哪个时间字段过滤”（如 开单时间 / 缴费时间 / 接诊时间）
   变更: data_collecation_log 增加 date_field NVARCHAR(100) NULL
   影响: 仅新增可空列，历史日志该列为 NULL（页面显示“—”），不影响既有查询
   =============================================================================== */
IF COL_LENGTH('dbo.data_collecation_log', 'date_field') IS NULL
BEGIN
    ALTER TABLE dbo.data_collecation_log ADD date_field NVARCHAR(100) NULL;
    PRINT N'data_collecation_log.date_field 已新增';
END
ELSE
BEGIN
    PRINT N'data_collecation_log.date_field 已存在，跳过';
END