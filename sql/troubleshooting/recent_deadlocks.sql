/*
    recent_deadlocks.sql
    Reads deadlock graphs captured by the built-in system_health
    Extended Events session. No extra tracing needed.
    Open deadlock_graph in SSMS (save as .xdl) to see it visually.
*/
SET NOCOUNT ON;

DECLARE @file_path nvarchar(260);

SELECT @file_path = CAST(t.target_data AS xml).value('(EventFileTarget/File/@name)[1]', 'nvarchar(260)')
FROM sys.dm_xe_session_targets AS t
JOIN sys.dm_xe_sessions AS s
    ON s.address = t.event_session_address
WHERE s.name = 'system_health'
  AND t.target_name = 'event_file';

-- Read every rollover file of the session, not just the current one
SET @file_path = LEFT(@file_path, LEN(@file_path) - CHARINDEX('\', REVERSE(@file_path)) + 1)
               + 'system_health*.xel';

SELECT
    x.event_data.value('(event/@timestamp)[1]', 'datetime2') AS deadlock_time_utc,
    x.event_data.query('(event/data/value/deadlock)[1]')     AS deadlock_graph
FROM (
    SELECT CAST(event_data AS xml) AS event_data
    FROM sys.fn_xe_file_target_read_file(@file_path, NULL, NULL, NULL)
    WHERE object_name = 'xml_deadlock_report'
) AS x
ORDER BY deadlock_time_utc DESC;
