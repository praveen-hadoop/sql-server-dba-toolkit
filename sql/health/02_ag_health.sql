/*
    02_ag_health.sql
    Always On Availability Group health: role, sync state, send/redo queues
    and estimated data-loss window for every replica and database.
    Run on any replica; the primary returns the most complete picture.
*/
SET NOCOUNT ON;

IF SERVERPROPERTY('IsHadrEnabled') = 0
BEGIN
    SELECT 'Always On is not enabled on this instance.' AS message;
    RETURN;
END;

-- Replica-level view
SELECT
    ag.name                                  AS ag_name,
    ar.replica_server_name,
    ars.role_desc,
    ar.availability_mode_desc,
    ar.failover_mode_desc,
    ars.connected_state_desc,
    ars.synchronization_health_desc,
    ars.operational_state_desc
FROM sys.availability_groups AS ag
JOIN sys.availability_replicas AS ar
    ON ar.group_id = ag.group_id
LEFT JOIN sys.dm_hadr_availability_replica_states AS ars
    ON ars.replica_id = ar.replica_id
ORDER BY ag.name, ars.role_desc, ar.replica_server_name;

-- Database-level view with queue sizes and lag
SELECT
    ag.name                                   AS ag_name,
    ar.replica_server_name,
    DB_NAME(drs.database_id)                  AS database_name,
    drs.is_primary_replica,
    drs.synchronization_state_desc,
    drs.synchronization_health_desc,
    drs.is_suspended,
    drs.suspend_reason_desc,
    drs.log_send_queue_size                   AS log_send_queue_kb,
    drs.log_send_rate                         AS log_send_rate_kb_s,
    drs.redo_queue_size                       AS redo_queue_kb,
    drs.redo_rate                             AS redo_rate_kb_s,
    CASE WHEN drs.redo_rate > 0
         THEN CAST(drs.redo_queue_size * 1.0 / drs.redo_rate AS decimal(18,1))
    END                                       AS est_redo_catchup_sec,
    drs.last_commit_time,
    DATEDIFF(SECOND, drs.last_commit_time,
             MAX(drs.last_commit_time) OVER (PARTITION BY drs.group_id, drs.database_id))
                                              AS commit_lag_sec_vs_latest
FROM sys.dm_hadr_database_replica_states AS drs
JOIN sys.availability_replicas AS ar
    ON ar.replica_id = drs.replica_id
JOIN sys.availability_groups AS ag
    ON ag.group_id = drs.group_id
ORDER BY ag.name, database_name, drs.is_primary_replica DESC;

-- Distributed Availability Groups (if any)
SELECT
    ag.name                AS distributed_ag_name,
    ar.replica_server_name AS member_ag,
    ar.availability_mode_desc,
    ar.failover_mode_desc
FROM sys.availability_groups AS ag
JOIN sys.availability_replicas AS ar
    ON ar.group_id = ag.group_id
WHERE ag.is_distributed = 1;
