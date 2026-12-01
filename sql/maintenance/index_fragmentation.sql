/*
    index_fragmentation.sql
    Fragmentation for indexes in the CURRENT database, with a suggested
    action. Uses LIMITED mode so it is safe on large databases.
    Only indexes over @min_pages are shown: small indexes are not worth
    maintaining.
*/
SET NOCOUNT ON;

DECLARE @min_pages int = 1000;

SELECT
    OBJECT_SCHEMA_NAME(ips.object_id)               AS schema_name,
    OBJECT_NAME(ips.object_id)                      AS table_name,
    i.name                                          AS index_name,
    ips.index_type_desc,
    ips.partition_number,
    ips.page_count,
    CAST(ips.avg_fragmentation_in_percent AS decimal(5,1)) AS fragmentation_pct,
    CASE
        WHEN ips.avg_fragmentation_in_percent >= 30 THEN 'REBUILD'
        WHEN ips.avg_fragmentation_in_percent >= 10 THEN 'REORGANIZE'
        ELSE 'NONE'
    END                                             AS suggested_action,
    CASE
        WHEN ips.avg_fragmentation_in_percent >= 30 THEN
            'ALTER INDEX ' + QUOTENAME(i.name) + ' ON '
            + QUOTENAME(OBJECT_SCHEMA_NAME(ips.object_id)) + '.' + QUOTENAME(OBJECT_NAME(ips.object_id))
            + ' REBUILD WITH (ONLINE = ON, SORT_IN_TEMPDB = ON);  -- ONLINE needs Enterprise/Developer'
        WHEN ips.avg_fragmentation_in_percent >= 10 THEN
            'ALTER INDEX ' + QUOTENAME(i.name) + ' ON '
            + QUOTENAME(OBJECT_SCHEMA_NAME(ips.object_id)) + '.' + QUOTENAME(OBJECT_NAME(ips.object_id))
            + ' REORGANIZE;'
    END                                             AS command
FROM sys.dm_db_index_physical_stats(DB_ID(), NULL, NULL, NULL, 'LIMITED') AS ips
JOIN sys.indexes AS i
    ON i.object_id = ips.object_id
   AND i.index_id  = ips.index_id
WHERE ips.page_count >= @min_pages
  AND i.name IS NOT NULL
ORDER BY ips.avg_fragmentation_in_percent DESC;
