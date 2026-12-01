/*
    04_failed_jobs.sql
    SQL Agent jobs that failed in the last N hours, plus enabled jobs
    that have not run at all recently.
*/
SET NOCOUNT ON;

DECLARE @hours int = 24;
DECLARE @since datetime = DATEADD(HOUR, -@hours, GETDATE());

-- Failed job outcomes (step_id = 0 is the job outcome row)
SELECT
    j.name                                         AS job_name,
    msdb.dbo.agent_datetime(h.run_date, h.run_time) AS run_at,
    h.run_duration                                 AS duration_hhmmss,
    LEFT(h.message, 400)                           AS message
FROM msdb.dbo.sysjobhistory AS h
JOIN msdb.dbo.sysjobs AS j
    ON j.job_id = h.job_id
WHERE h.step_id = 0
  AND h.run_status = 0           -- 0 = failed
  AND msdb.dbo.agent_datetime(h.run_date, h.run_time) >= @since
ORDER BY run_at DESC;

-- Enabled, scheduled jobs with no history in the window
SELECT
    j.name AS job_name,
    MAX(msdb.dbo.agent_datetime(h.run_date, h.run_time)) AS last_run
FROM msdb.dbo.sysjobs AS j
JOIN msdb.dbo.sysjobschedules AS js
    ON js.job_id = j.job_id
LEFT JOIN msdb.dbo.sysjobhistory AS h
    ON h.job_id = j.job_id AND h.step_id = 0
WHERE j.enabled = 1
GROUP BY j.name
HAVING MAX(msdb.dbo.agent_datetime(h.run_date, h.run_time)) < @since
    OR MAX(h.run_date) IS NULL
ORDER BY last_run;
