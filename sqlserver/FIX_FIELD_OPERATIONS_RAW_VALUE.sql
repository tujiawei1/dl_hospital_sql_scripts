/* ===============================================================================
   Relative Path : sqlserver/FIX_FIELD_OPERATIONS_RAW_VALUE.sql
   问题: field_operations.raw_value 为 VARCHAR(50)，存储“负责人 ID 串”时不够用
         （1 个 ID = 19 字符；3 个 ID = 59 字符 → SQL Server 报「将截断字符串或二进制数据」）
   修复: 加宽至 VARCHAR(255)，与 old_value / new_value 保持一致
   影响: 仅放宽长度，不改数据、不影响已有值；幂等可重复执行
   =============================================================================== */
IF EXISTS (
    SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_NAME = 'field_operations' AND COLUMN_NAME = 'raw_value'
      AND CHARACTER_MAXIMUM_LENGTH < 255
)
BEGIN
    ALTER TABLE dbo.field_operations ALTER COLUMN raw_value VARCHAR(255) NULL;
    PRINT N'field_operations.raw_value 已加宽至 VARCHAR(255)';
END
ELSE
BEGIN
    PRINT N'field_operations.raw_value 长度已满足，无需变更';
END

SELECT COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'field_operations' AND COLUMN_NAME = 'raw_value';