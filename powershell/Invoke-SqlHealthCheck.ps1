<#
.SYNOPSIS
    Runs the toolkit's health-check scripts against one or many SQL Server
    instances and writes CSV results plus a one-page HTML summary.

.DESCRIPTION
    Read-only. Every query in sql/health is executed against each instance.
    Results are saved per instance and per check, and the summary flags:
      - databases with missing or overdue backups
      - failed SQL Agent jobs in the last 24 hours
      - Availability Group replicas or databases that are not HEALTHY
      - volumes below the free-space threshold

    Works fully offline: it needs only the SqlServer PowerShell module
    (Install-Module SqlServer, or copy the module folder on air-gapped hosts).

.PARAMETER SqlInstance
    One or more instance names, e.g. "SQL01", "SQL02\INST2", "aglistener,1433".

.PARAMETER ServerListPath
    Text file with one instance per line (lines starting with # are ignored).

.PARAMETER OutputPath
    Folder for results. A timestamped sub-folder is created on each run.

.PARAMETER FreeSpaceThresholdPct
    Volumes with less free space than this are flagged. Default 15.

.EXAMPLE
    .\Invoke-SqlHealthCheck.ps1 -ServerListPath .\servers.txt -OutputPath D:\HealthChecks

.EXAMPLE
    .\Invoke-SqlHealthCheck.ps1 -SqlInstance SQL01,SQL02 -Credential (Get-Credential)
#>
[CmdletBinding(DefaultParameterSetName = 'ByName')]
param(
    [Parameter(Mandatory, ParameterSetName = 'ByName')]
    [string[]] $SqlInstance,

    [Parameter(Mandatory, ParameterSetName = 'ByFile')]
    [string] $ServerListPath,

    [string] $OutputPath = (Join-Path $PSScriptRoot 'output'),

    [int] $FreeSpaceThresholdPct = 15,

    [pscredential] $Credential,

    [int] $QueryTimeoutSeconds = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Get-Module -ListAvailable -Name SqlServer)) {
    throw "The SqlServer module is required. Run: Install-Module SqlServer -Scope CurrentUser"
}
Import-Module SqlServer -ErrorAction Stop

if ($PSCmdlet.ParameterSetName -eq 'ByFile') {
    $SqlInstance = Get-Content -Path $ServerListPath |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith('#') }
}

$healthScripts = Get-ChildItem -Path (Join-Path $PSScriptRoot '..\sql\health') -Filter '*.sql' | Sort-Object Name
if (-not $healthScripts) { throw "No health scripts found under sql\health." }

$runFolder = Join-Path $OutputPath (Get-Date -Format 'yyyyMMdd_HHmmss')
New-Item -ItemType Directory -Path $runFolder -Force | Out-Null

$findings = New-Object System.Collections.Generic.List[object]

function Add-Finding {
    param([string]$Instance, [string]$Severity, [string]$Check, [string]$Detail)
    $findings.Add([pscustomobject]@{
        Instance = $Instance; Severity = $Severity; Check = $Check; Detail = $Detail
    })
}

foreach ($instance in $SqlInstance) {
    Write-Host "Checking $instance ..." -ForegroundColor Cyan
    $safeName = $instance -replace '[\\/:,]', '_'
    $instanceFolder = Join-Path $runFolder $safeName
    New-Item -ItemType Directory -Path $instanceFolder -Force | Out-Null

    foreach ($script in $healthScripts) {
        $sqlParams = @{
            ServerInstance         = $instance
            InputFile              = $script.FullName
            QueryTimeout           = $QueryTimeoutSeconds
            OutputAs               = 'DataTables'
            TrustServerCertificate = $true
            ErrorAction            = 'Stop'
        }
        if ($Credential) { $sqlParams.Credential = $Credential }

        try {
            $tables = @(Invoke-Sqlcmd @sqlParams)
        }
        catch {
            Add-Finding $instance 'ERROR' $script.BaseName $_.Exception.Message
            continue
        }

        for ($i = 0; $i -lt $tables.Count; $i++) {
            $csv = Join-Path $instanceFolder ("{0}_{1}.csv" -f $script.BaseName, ($i + 1))
            $tables[$i].Rows |
                Select-Object * -ExcludeProperty RowError, RowState, Table, ItemArray, HasErrors |
                Export-Csv -Path $csv -NoTypeInformation -Encoding UTF8
        }

        switch -Wildcard ($script.BaseName) {
            '*backup_status' {
                foreach ($row in $tables[0].Rows) {
                    if ($row.status -ne 'OK') {
                        Add-Finding $instance 'HIGH' 'Backups' ("{0}: {1}" -f $row.database_name, $row.status)
                    }
                }
            }
            '*failed_jobs' {
                foreach ($row in $tables[0].Rows) {
                    Add-Finding $instance 'MEDIUM' 'Agent jobs' ("{0} failed at {1}" -f $row.job_name, $row.run_at)
                }
            }
            '*ag_health' {
                if ($tables.Count -ge 2) {
                    foreach ($row in $tables[0].Rows) {
                        if ($row.synchronization_health_desc -and $row.synchronization_health_desc -ne 'HEALTHY') {
                            Add-Finding $instance 'HIGH' 'AG replica' ("{0} / {1}: {2}" -f $row.ag_name, $row.replica_server_name, $row.synchronization_health_desc)
                        }
                    }
                    foreach ($row in $tables[1].Rows) {
                        if ($row.synchronization_health_desc -ne 'HEALTHY' -or $row.is_suspended -eq $true) {
                            Add-Finding $instance 'HIGH' 'AG database' ("{0} on {1}: {2}" -f $row.database_name, $row.replica_server_name, $row.synchronization_state_desc)
                        }
                    }
                }
            }
            '*disk_and_files' {
                foreach ($row in $tables[0].Rows) {
                    if ([double]$row.free_pct -lt $FreeSpaceThresholdPct) {
                        Add-Finding $instance 'HIGH' 'Disk space' ("{0} has {1}% free ({2} GB)" -f $row.volume_mount_point, $row.free_pct, $row.free_gb)
                    }
                }
            }
        }
    }
}

# ---- Summary ---------------------------------------------------------------
$findingsCsv = Join-Path $runFolder 'findings.csv'
$findings | Export-Csv -Path $findingsCsv -NoTypeInformation -Encoding UTF8

$rows = if ($findings.Count) {
    ($findings | Sort-Object Severity, Instance | ForEach-Object {
        $cls = $_.Severity.ToLower()
        "<tr class='$cls'><td>$($_.Severity)</td><td>$([System.Net.WebUtility]::HtmlEncode($_.Instance))</td><td>$($_.Check)</td><td>$([System.Net.WebUtility]::HtmlEncode($_.Detail))</td></tr>"
    }) -join "`n"
} else {
    "<tr><td colspan='4'>No issues found.</td></tr>"
}

$html = @"
<!doctype html>
<html><head><meta charset="utf-8"><title>SQL Server health check</title>
<style>
 body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#222}
 table{border-collapse:collapse;width:100%} th,td{padding:6px 10px;border-bottom:1px solid #ddd;text-align:left}
 th{background:#f3f3f3} tr.high td:first-child{color:#b00020;font-weight:600}
 tr.medium td:first-child{color:#b26a00;font-weight:600} tr.error td:first-child{color:#6a1b9a;font-weight:600}
</style></head><body>
<h1>SQL Server health check</h1>
<p>Run: $(Get-Date -Format 'yyyy-MM-dd HH:mm') &middot; Instances: $($SqlInstance.Count) &middot; Findings: $($findings.Count)</p>
<table><tr><th>Severity</th><th>Instance</th><th>Check</th><th>Detail</th></tr>
$rows
</table></body></html>
"@
$summaryPath = Join-Path $runFolder 'summary.html'
$html | Set-Content -Path $summaryPath -Encoding UTF8

Write-Host "`nDone. $($findings.Count) finding(s)." -ForegroundColor Green
Write-Host "Summary : $summaryPath"
Write-Host "Details : $runFolder"
