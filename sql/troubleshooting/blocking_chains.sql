/*
    blocking_chains.sql
    Shows who is blocking whom right now, with the head blocker first,
    the SQL each session is running and how long it has been waiting.
*/
SET NOCOUNT ON;

WITH sessions AS (
    SELECT
        s.session_id,
        r.blocking_session_id,
        s.login_name,
        s.host_name,
        s.program_name,
        DB_NAME(COALESCE(r.database_id, s.database_id)) AS database_name,
        r.status,
        r.command,
        r.wait_type,
        r.wait_time                AS wait_ms,
        r.wait_resource,
        s.open_transaction_count,
        COALESCE(r.sql_handle, c.most_recent_sql_handle) AS sql_handle
    FROM sys.dm_exec_sessions AS s
    LEFT JOIN sys.dm_exec_requests AS r
        ON r.session_id = s.session_id
    LEFT JOIN sys.dm_exec_connections AS c
        ON c.session_id = s.session_id
    WHERE s.is_user_process = 1
),
chain AS (
    -- Head blockers: block others but are not blocked themselves
    SELECT s.*, 0 AS level,
           CAST(RIGHT('00000' + CAST(s.session_id AS varchar(5)), 5) AS varchar(1000)) AS path
    FROM sessions AS s
    WHERE COALESCE(s.blocking_session_id, 0) = 0
      AND EXISTS (SELECT 1 FROM sessions AS b WHERE b.blocking_session_id = s.session_id)
    UNION ALL
    SELECT s.*, c.level + 1,
           CAST(c.path + '>' + RIGHT('00000' + CAST(s.session_id AS varchar(5)), 5) AS varchar(1000))
    FROM sessions AS s
    JOIN chain AS c
        ON s.blocking_session_id = c.session_id
)
SELECT
    REPLICATE('    ', ch.level) + CAST(ch.session_id AS varchar(10)) AS blocking_tree,
    ch.level,
    ch.database_name,
    ch.login_name,
    ch.host_name,
    ch.program_name,
    ch.status,
    ch.wait_type,
    ch.wait_ms,
    ch.wait_resource,
    ch.open_transaction_count,
    LEFT(t.text, 500) AS sql_text
FROM chain AS ch
OUTER APPLY sys.dm_exec_sql_text(ch.sql_handle) AS t
ORDER BY ch.path
OPTION (MAXRECURSION 100);
