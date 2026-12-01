/*
    05_disk_and_files.sql
    Volume free space for every volume that hosts a database file, and
    data/log files that are close to full or have percentage autogrowth.
*/
SET NOCOUNT ON;

-- Volumes hosting database files
SELECT DISTINCT
    vs.volume_mount_point,
    vs.logical_volume_name,
    CAST(vs.total_bytes     / 1073741824.0 AS decimal(18,1)) AS total_gb,
    CAST(vs.available_bytes / 1073741824.0 AS decimal(18,1)) AS free_gb,
    CAST(vs.available_bytes * 100.0 / NULLIF(vs.total_bytes, 0) AS decimal(5,1)) AS free_pct
FROM sys.master_files AS mf
CROSS APPLY sys.dm_os_volume_stats(mf.database_id, mf.file_id) AS vs
ORDER BY free_pct;

-- File-level size, growth settings and used space (current database context
-- is not required: size comes from sys.master_files)
SELECT
    DB_NAME(mf.database_id)                               AS database_name,
    mf.name                                               AS logical_name,
    mf.type_desc,
    mf.physical_name,
    CAST(mf.size * 8 / 1024.0 AS decimal(18,1))           AS size_mb,
    CASE WHEN mf.is_percent_growth = 1
         THEN CAST(mf.growth AS varchar(10)) + ' %'
         ELSE CAST(mf.growth * 8 / 1024 AS varchar(10)) + ' MB'
    END                                                   AS autogrowth,
    CASE WHEN mf.max_size = -1 THEN 'unlimited'
         ELSE CAST(CAST(mf.max_size AS bigint) * 8 / 1024 AS varchar(20)) + ' MB'
    END                                                   AS max_size,
    CASE WHEN mf.is_percent_growth = 1 THEN 'Use fixed-MB growth' END AS advice
FROM sys.master_files AS mf
ORDER BY database_name, mf.type_desc, mf.file_id;

-- Log space used per database
SELECT
    d.name AS database_name,
    d.log_reuse_wait_desc,
    CAST(ls.total_log_size_in_bytes / 1048576.0 AS decimal(18,1)) AS log_size_mb,
    CAST(ls.used_log_space_in_percent AS decimal(5,1))            AS log_used_pct
FROM sys.databases AS d
CROSS APPLY sys.dm_db_log_stats(d.database_id) AS ls
WHERE d.state_desc = 'ONLINE'
ORDER BY log_used_pct DESC;
