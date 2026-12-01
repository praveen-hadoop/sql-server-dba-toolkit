/*
    tempdb_usage.sql
    What is filling tempdb: overall usage by category, then the
    sessions allocating the most user objects, internal objects and
    version store space.
*/
SET NOCOUNT ON;

-- Overall
SELECT
    CAST(SUM(unallocated_extent_page_count)      * 8 / 1024.0 AS decimal(18,1)) AS free_mb,
    CAST(SUM(user_object_reserved_page_count)    * 8 / 1024.0 AS decimal(18,1)) AS user_objects_mb,
    CAST(SUM(internal_object_reserved_page_count)* 8 / 1024.0 AS decimal(18,1)) AS internal_objects_mb,
    CAST(SUM(version_store_reserved_page_count)  * 8 / 1024.0 AS decimal(18,1)) AS version_store_mb
FROM tempdb.sys.dm_db_file_space_usage;

-- Top sessions
SELECT TOP (15)
    su.session_id,
    s.login_name,
    s.host_name,
    s.program_name,
    CAST((su.user_objects_alloc_page_count + tu.user_alloc) * 8 / 1024.0 AS decimal(18,1))         AS user_objects_mb,
    CAST((su.internal_objects_alloc_page_count + tu.internal_alloc) * 8 / 1024.0 AS decimal(18,1)) AS internal_objects_mb,
    LEFT(t.text, 300) AS current_sql
FROM tempdb.sys.dm_db_session_space_usage AS su
JOIN sys.dm_exec_sessions AS s
    ON s.session_id = su.session_id
CROSS APPLY (
    SELECT COALESCE(SUM(user_objects_alloc_page_count), 0)     AS user_alloc,
           COALESCE(SUM(internal_objects_alloc_page_count), 0) AS internal_alloc
    FROM tempdb.sys.dm_db_task_space_usage AS ts
    WHERE ts.session_id = su.session_id
) AS tu
LEFT JOIN sys.dm_exec_requests AS r
    ON r.session_id = su.session_id
OUTER APPLY sys.dm_exec_sql_text(r.sql_handle) AS t
WHERE s.is_user_process = 1
ORDER BY (su.user_objects_alloc_page_count + su.internal_objects_alloc_page_count
          + tu.user_alloc + tu.internal_alloc) DESC;

-- Oldest active transactions holding the version store
SELECT TOP (10)
    at.transaction_id,
    at.elapsed_time_seconds,
    st.session_id
FROM sys.dm_tran_active_snapshot_database_transactions AS at
LEFT JOIN sys.dm_tran_session_transactions AS st
    ON st.transaction_id = at.transaction_id
ORDER BY at.elapsed_time_seconds DESC;
