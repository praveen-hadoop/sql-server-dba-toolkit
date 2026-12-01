/*
    01_instance_overview.sql
    One-row summary of a SQL Server instance: version, edition, uptime,
    memory, CPU and HA features. Safe to run anywhere (read-only).
*/
SET NOCOUNT ON;

SELECT
    @@SERVERNAME                                            AS server_name,
    SERVERPROPERTY('ProductVersion')                        AS product_version,
    SERVERPROPERTY('ProductLevel')                          AS product_level,
    SERVERPROPERTY('ProductUpdateLevel')                    AS cumulative_update,
    SERVERPROPERTY('Edition')                               AS edition,
    SERVERPROPERTY('IsClustered')                           AS is_failover_cluster_instance,
    SERVERPROPERTY('IsHadrEnabled')                         AS is_always_on_enabled,
    si.sqlserver_start_time                                 AS last_restart,
    DATEDIFF(HOUR, si.sqlserver_start_time, SYSDATETIME())  AS uptime_hours,
    si.cpu_count                                            AS logical_cpus,
    si.physical_memory_kb / 1024                            AS physical_memory_mb,
    (SELECT CAST(value_in_use AS int)
       FROM sys.configurations
      WHERE name = 'max server memory (MB)')                AS max_server_memory_mb,
    (SELECT CAST(value_in_use AS int)
       FROM sys.configurations
      WHERE name = 'max degree of parallelism')             AS maxdop,
    (SELECT CAST(value_in_use AS int)
       FROM sys.configurations
      WHERE name = 'cost threshold for parallelism')        AS cost_threshold,
    (SELECT COUNT(*) FROM sys.databases WHERE database_id > 4) AS user_databases
FROM sys.dm_os_sys_info AS si;

-- Databases that are not ONLINE, or have risky settings
SELECT
    d.name,
    d.state_desc,
    d.recovery_model_desc,
    d.page_verify_option_desc,
    d.is_auto_shrink_on,
    d.is_auto_close_on,
    d.compatibility_level
FROM sys.databases AS d
WHERE d.state_desc <> 'ONLINE'
   OR d.page_verify_option_desc <> 'CHECKSUM'
   OR d.is_auto_shrink_on = 1
   OR d.is_auto_close_on = 1
ORDER BY d.name;
