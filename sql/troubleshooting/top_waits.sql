/*
    top_waits.sql
    Top wait types since the last restart (or last wait-stats clear),
    with benign/idle waits filtered out. Read it as "where SQL Server
    spends its time waiting".
*/
SET NOCOUNT ON;

WITH waits AS (
    SELECT
        wait_type,
        wait_time_ms / 1000.0                        AS wait_s,
        (wait_time_ms - signal_wait_time_ms) / 1000.0 AS resource_wait_s,
        signal_wait_time_ms / 1000.0                 AS signal_wait_s,
        waiting_tasks_count
    FROM sys.dm_os_wait_stats
    WHERE waiting_tasks_count > 0
      AND wait_type NOT IN (
        'BROKER_EVENTHANDLER','BROKER_RECEIVE_WAITFOR','BROKER_TASK_STOP','BROKER_TO_FLUSH',
        'BROKER_TRANSMITTER','CHECKPOINT_QUEUE','CHKPT','CLR_AUTO_EVENT','CLR_MANUAL_EVENT',
        'CLR_SEMAPHORE','DBMIRROR_DBM_EVENT','DBMIRROR_EVENTS_QUEUE','DBMIRROR_WORKER_QUEUE',
        'DBMIRRORING_CMD','DIRTY_PAGE_POLL','DISPATCHER_QUEUE_SEMAPHORE','EXECSYNC',
        'FSAGENT','FT_IFTS_SCHEDULER_IDLE_WAIT','FT_IFTSHC_MUTEX','HADR_CLUSAPI_CALL',
        'HADR_FILESTREAM_IOMGR_IOCOMPLETION','HADR_LOGCAPTURE_WAIT','HADR_NOTIFICATION_DEQUEUE',
        'HADR_TIMER_TASK','HADR_WORK_QUEUE','KSOURCE_WAKEUP','LAZYWRITER_SLEEP','LOGMGR_QUEUE',
        'MEMORY_ALLOCATION_EXT','ONDEMAND_TASK_QUEUE','PARALLEL_REDO_DRAIN_WORKER',
        'PARALLEL_REDO_LOG_CACHE','PARALLEL_REDO_TRAN_LIST','PARALLEL_REDO_WORKER_SYNC',
        'PARALLEL_REDO_WORKER_WAIT_WORK','PREEMPTIVE_XE_GETTARGETSTATE','PWAIT_ALL_COMPONENTS_INITIALIZED',
        'PWAIT_DIRECTLOGCONSUMER_GETNEXT','QDS_PERSIST_TASK_MAIN_LOOP_SLEEP','QDS_ASYNC_QUEUE',
        'QDS_CLEANUP_STALE_QUERIES_TASK_MAIN_LOOP_SLEEP','QDS_SHUTDOWN_QUEUE','REDO_THREAD_PENDING_WORK',
        'REQUEST_FOR_DEADLOCK_SEARCH','RESOURCE_QUEUE','SERVER_IDLE_CHECK','SLEEP_BPOOL_FLUSH',
        'SLEEP_DBSTARTUP','SLEEP_DCOMSTARTUP','SLEEP_MASTERDBREADY','SLEEP_MASTERMDREADY',
        'SLEEP_MASTERUPGRADED','SLEEP_MSDBSTARTUP','SLEEP_SYSTEMTASK','SLEEP_TASK','SLEEP_TEMPDBSTARTUP',
        'SNI_HTTP_ACCEPT','SOS_WORK_DISPATCHER','SP_SERVER_DIAGNOSTICS_SLEEP','SQLTRACE_BUFFER_FLUSH',
        'SQLTRACE_INCREMENTAL_FLUSH_SLEEP','SQLTRACE_WAIT_ENTRIES','VDI_CLIENT_OTHER','WAIT_FOR_RESULTS',
        'WAITFOR','WAITFOR_TASKSHUTDOWN','WAIT_XTP_RECOVERY','WAIT_XTP_HOST_WAIT',
        'WAIT_XTP_OFFLINE_CKPT_NEW_LOG','WAIT_XTP_CKPT_CLOSE','XE_DISPATCHER_JOIN',
        'XE_DISPATCHER_WAIT','XE_TIMER_EVENT')
)
SELECT TOP (15)
    wait_type,
    CAST(wait_s AS decimal(18,1))          AS wait_s,
    CAST(100.0 * wait_s / SUM(wait_s) OVER () AS decimal(5,1)) AS pct_of_total,
    CAST(resource_wait_s AS decimal(18,1)) AS resource_wait_s,
    CAST(signal_wait_s AS decimal(18,1))   AS signal_wait_s,
    waiting_tasks_count,
    CAST(wait_s * 1000 / waiting_tasks_count AS decimal(18,2)) AS avg_wait_ms
FROM waits
ORDER BY wait_s DESC;

/*
    Quick reading guide
    PAGEIOLATCH_*      reading data pages from disk: memory pressure or slow storage
    WRITELOG           log flush latency: check log-drive latency
    LCK_M_*            blocking: run blocking_chains.sql
    CXPACKET/CXCONSUMER parallelism: review MAXDOP and cost threshold
    HADR_SYNC_COMMIT   synchronous AG replicas slowing commits
    SOS_SCHEDULER_YIELD CPU pressure: run top_queries_by_cpu.sql
    RESOURCE_SEMAPHORE queries waiting for memory grants
*/
