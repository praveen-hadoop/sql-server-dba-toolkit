/*
    top_queries_by_cpu.sql
    Most expensive cached queries by total CPU, with average CPU,
    duration and reads per execution. Plan cache is reset by restarts
    and memory pressure, so treat this as "recent history".
*/
SET NOCOUNT ON;

DECLARE @top int = 20;

SELECT TOP (@top)
    DB_NAME(CAST(pa.value AS int))                            AS database_name,
    qs.execution_count,
    CAST(qs.total_worker_time / 1000.0 AS decimal(18,0))      AS total_cpu_ms,
    CAST(qs.total_worker_time / 1000.0 / qs.execution_count AS decimal(18,2)) AS avg_cpu_ms,
    CAST(qs.total_elapsed_time / 1000.0 / qs.execution_count AS decimal(18,2)) AS avg_duration_ms,
    qs.total_logical_reads / qs.execution_count               AS avg_logical_reads,
    qs.last_execution_time,
    SUBSTRING(st.text,
              (qs.statement_start_offset / 2) + 1,
              ((CASE qs.statement_end_offset
                    WHEN -1 THEN DATALENGTH(st.text)
                    ELSE qs.statement_end_offset
                END - qs.statement_start_offset) / 2) + 1)    AS statement_text,
    qp.query_plan
FROM sys.dm_exec_query_stats AS qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) AS st
CROSS APPLY sys.dm_exec_query_plan(qs.plan_handle) AS qp
OUTER APPLY (
    SELECT value FROM sys.dm_exec_plan_attributes(qs.plan_handle)
    WHERE attribute = 'dbid'
) AS pa
ORDER BY qs.total_worker_time DESC;
