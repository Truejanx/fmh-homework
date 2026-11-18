# Day 13 homework: Application Insights (Log Analytics) query for one SlaSweep run.
# Usage: .\Query-AppInsights.ps1 [-WaitForRows] [-OutFile task2-appinsights-slasweep.txt]
param([switch]$WaitForRows, [string]$OutFile = 'task2-appinsights-slasweep.txt')
$ErrorActionPreference = 'Stop'
$n = Get-Content (Join-Path $PSScriptRoot 'names.json') | ConvertFrom-Json
$t = Get-AzAccessToken -ResourceUrl 'https://api.loganalytics.io'
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }

# KQL: every log line written by the latest SlaSweep invocation, in order.
$kql = @'
let lastRun = AppTraces
    | where TimeGenerated > ago(1d)
    | where Message startswith "SlaSweep started"
    | top 1 by TimeGenerated desc
    | project OperationId;
AppTraces
| where OperationId in (lastRun)
| project TimeGenerated, SeverityLevel, Message
| order by TimeGenerated asc
'@

for ($i = 0; $i -lt 40; $i++) {
    $res = Invoke-RestMethod "https://api.loganalytics.io/v1/workspaces/$($n.workspaceCustomerId)/query" -Method Post `
        -Headers @{ Authorization = "Bearer $tok" } -ContentType 'application/json' -Body (@{ query = $kql } | ConvertTo-Json)
    $rows = $res.tables[0].rows
    if ($rows.Count -gt 0 -and ($rows | Where-Object { $_[2] -like 'SlaSweep finished*' }) -or -not $WaitForRows) { break }
    Start-Sleep 20
}

$out = @("Workspace: $($n.workspace) (Application Insights: $($n.insights))", "", "KQL:", $kql, "", "Results ($($rows.Count) rows):")
$out += $rows | ForEach-Object { "{0:u}  sev {1}  {2}" -f ([datetime]$_[0]).ToUniversalTime(), $_[1], $_[2] }
$out | Set-Content (Join-Path $PSScriptRoot $OutFile) -Encoding utf8
$out
