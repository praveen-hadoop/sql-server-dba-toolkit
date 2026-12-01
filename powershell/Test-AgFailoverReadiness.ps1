<#
.SYNOPSIS
    Pre-failover checklist for an Always On Availability Group. Read-only.

.DESCRIPTION
    Before a planned failover, confirms that the target replica can take
    over cleanly:
      1. Every database is SYNCHRONIZED and HEALTHY on the target
      2. Redo queues on the target are below a threshold
      3. Every SQL login on the primary exists on the target with the same SID
         (prevents orphaned users after failover)
      4. Every SQL Agent job on the primary exists on the target
      5. Linked servers on the primary exist on the target

    Nothing is changed. The script prints PASS/FAIL per check and returns
    the results as objects so they can be piped or exported.

.EXAMPLE
    .\Test-AgFailoverReadiness.ps1 -PrimaryInstance SQL01 -TargetInstance SQL02 -AvailabilityGroup AG_Sales
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $PrimaryInstance,
    [Parameter(Mandatory)] [string] $TargetInstance,
    [Parameter(Mandatory)] [string] $AvailabilityGroup,
    [int] $MaxRedoQueueKB = 10240,
    [pscredential] $Credential
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module SqlServer -ErrorAction Stop

function Invoke-Q {
    param([string]$Instance, [string]$Query, [hashtable]$Variables)
    $p = @{
        ServerInstance = $Instance; Query = $Query; TrustServerCertificate = $true
        QueryTimeout = 60; ErrorAction = 'Stop'
    }
    if ($Credential) { $p.Credential = $Credential }
    if ($Variables) { $p.Variable = $Variables.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" } }
    Invoke-Sqlcmd @p
}

$results = New-Object System.Collections.Generic.List[object]
function Add-Result([string]$Check, [bool]$Passed, [string]$Detail) {
    $results.Add([pscustomobject]@{ Check = $Check; Result = $(if ($Passed) {'PASS'} else {'FAIL'}); Detail = $Detail })
}

# 1 + 2: database state on the target replica
$dbState = Invoke-Q -Instance $PrimaryInstance -Variables @{ ag = $AvailabilityGroup; target = $TargetInstance } -Query @"
SELECT DB_NAME(drs.database_id) AS database_name,
       drs.synchronization_state_desc, drs.synchronization_health_desc,
       drs.redo_queue_size, drs.is_suspended
FROM sys.dm_hadr_database_replica_states AS drs
JOIN sys.availability_replicas AS ar ON ar.replica_id = drs.replica_id
JOIN sys.availability_groups  AS ag ON ag.group_id  = drs.group_id
WHERE ag.name = N'`$(ag)' AND ar.replica_server_name = N'`$(target)';
"@

if (-not $dbState) {
    Add-Result 'Target replica found' $false "No databases for replica '$TargetInstance' in AG '$AvailabilityGroup'."
} else {
    $notSynced = @($dbState | Where-Object { $_.synchronization_state_desc -ne 'SYNCHRONIZED' -or $_.synchronization_health_desc -ne 'HEALTHY' -or $_.is_suspended })
    Add-Result 'Databases synchronized & healthy' ($notSynced.Count -eq 0) $(if ($notSynced) { ($notSynced.database_name -join ', ') } else { "$(@($dbState).Count) database(s) OK" })

    $bigRedo = @($dbState | Where-Object { [long]$_.redo_queue_size -gt $MaxRedoQueueKB })
    Add-Result "Redo queue < $MaxRedoQueueKB KB" ($bigRedo.Count -eq 0) $(if ($bigRedo) { ($bigRedo | ForEach-Object { "$($_.database_name)=$($_.redo_queue_size)KB" }) -join ', ' } else { 'OK' })
}

# 3: SQL logins with matching SIDs
$loginQuery = "SELECT name, CONVERT(varchar(100), sid, 1) AS sid FROM sys.sql_logins WHERE name NOT LIKE '##%' AND name <> 'sa';"
$pLogins = @(Invoke-Q -Instance $PrimaryInstance -Query $loginQuery)
$tLogins = @(Invoke-Q -Instance $TargetInstance  -Query $loginQuery)
$tIndex = @{}; foreach ($l in $tLogins) { $tIndex[$l.name] = $l.sid }
$loginIssues = foreach ($l in $pLogins) {
    if (-not $tIndex.ContainsKey($l.name)) { "$($l.name) (missing)" }
    elseif ($tIndex[$l.name] -ne $l.sid)   { "$($l.name) (SID differs)" }
}
Add-Result 'SQL logins match (name + SID)' (-not $loginIssues) $(if ($loginIssues) { $loginIssues -join ', ' } else { "$($pLogins.Count) login(s) OK" })

# 4: Agent jobs
$jobQuery = "SELECT name FROM msdb.dbo.sysjobs;"
$pJobs = @(Invoke-Q -Instance $PrimaryInstance -Query $jobQuery | ForEach-Object name)
$tJobs = @(Invoke-Q -Instance $TargetInstance  -Query $jobQuery | ForEach-Object name)
$missingJobs = @($pJobs | Where-Object { $_ -notin $tJobs })
Add-Result 'Agent jobs present on target' ($missingJobs.Count -eq 0) $(if ($missingJobs) { $missingJobs -join ', ' } else { "$($pJobs.Count) job(s) OK" })

# 5: Linked servers
$lsQuery = "SELECT name FROM sys.servers WHERE is_linked = 1;"
$pLs = @(Invoke-Q -Instance $PrimaryInstance -Query $lsQuery | ForEach-Object name)
$tLs = @(Invoke-Q -Instance $TargetInstance  -Query $lsQuery | ForEach-Object name)
$missingLs = @($pLs | Where-Object { $_ -notin $tLs })
Add-Result 'Linked servers present on target' ($missingLs.Count -eq 0) $(if ($missingLs) { $missingLs -join ', ' } else { "$($pLs.Count) linked server(s) OK" })

# Output
$results | Format-Table -AutoSize | Out-String | Write-Host
$failed = @($results | Where-Object Result -eq 'FAIL').Count
if ($failed) {
    Write-Host "$failed check(s) failed. Fix them before failing over to $TargetInstance." -ForegroundColor Red
} else {
    Write-Host "All checks passed. $TargetInstance is ready to take over $AvailabilityGroup." -ForegroundColor Green
}
$results
