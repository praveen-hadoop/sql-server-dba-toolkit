/*
    03_backup_status.sql
    Last full / differential / log backup per database, flagged against
    simple RPO thresholds. Adjust the thresholds to your own policy.
*/
SET NOCOUNT ON;

DECLARE @full_max_hours int = 24 * 7;   -- weekly full
DECLARE @diff_max_hours int = 24;       -- daily differential
DECLARE @log_max_minutes int = 30;      -- log every 30 minutes (FULL recovery only)

WITH last_backup AS (
    SELECT
        bs.database_name,
        MAX(CASE WHEN bs.type = 'D' THEN bs.backup_finish_date END) AS last_full,
        MAX(CASE WHEN bs.type = 'I' THEN bs.backup_finish_date END) AS last_diff,
        MAX(CASE WHEN bs.type = 'L' THEN bs.backup_finish_date END) AS last_log,
        MAX(CASE WHEN bs.type = 'D' THEN CAST(bs.is_copy_only AS int) END) AS last_full_copy_only,
        MAX(CASE WHEN bs.key_algorithm IS NOT NULL THEN 1 ELSE 0 END) AS any_encrypted
    FROM msdb.dbo.backupset AS bs
    GROUP BY bs.database_name
)
SELECT
    d.name                                   AS database_name,
    d.recovery_model_desc,
    lb.last_full,
    lb.last_diff,
    lb.last_log,
    lb.any_encrypted                         AS has_encrypted_backups,
    CASE
        WHEN lb.last_full IS NULL THEN 'NO FULL BACKUP'
        WHEN lb.last_full < DATEADD(HOUR, -@full_max_hours, GETDATE()) THEN 'FULL TOO OLD'
        WHEN d.recovery_model_desc = 'FULL'
             AND (lb.last_log IS NULL OR lb.last_log < DATEADD(MINUTE, -@log_max_minutes, GETDATE()))
             THEN 'LOG BACKUP OVERDUE'
        WHEN lb.last_diff IS NOT NULL
             AND lb.last_diff < DATEADD(HOUR, -@diff_max_hours, GETDATE())
             AND lb.last_full < DATEADD(HOUR, -@diff_max_hours, GETDATE())
             THEN 'DIFF OVERDUE'
        ELSE 'OK'
    END                                      AS status
FROM sys.databases AS d
LEFT JOIN last_backup AS lb
    ON lb.database_name = d.name
WHERE d.name <> 'tempdb'
  AND d.state_desc = 'ONLINE'
ORDER BY CASE WHEN lb.last_full IS NULL THEN 0 ELSE 1 END, status DESC, d.name;
