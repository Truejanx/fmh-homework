# Day 14 - collect the evidence for the last Test-Events.ps1 run. Output -> verify-events.txt
param([int]$MaxWaitSeconds = 600)
$ErrorActionPreference = 'Stop'
$sub = 'f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4'
$n = Get-Content (Join-Path $PSScriptRoot 'names.json') | ConvertFrom-Json
$n13 = Get-Content (Join-Path $PSScriptRoot '..\day-13\names.json') | ConvertFrom-Json
$run = Get-Content (Join-Path $PSScriptRoot 'last-test.json') | ConvertFrom-Json
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
function Tok($r) { $t = Get-AzAccessToken -ResourceUrl $r; if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token } }
$dvH = @{ Authorization = "Bearer $(Tok $org)"; Accept = 'application/json'; Prefer = 'odata.include-annotations="OData.Community.Display.V1.FormattedValue"' }
$laH = @{ Authorization = "Bearer $(Tok 'https://api.loganalytics.io')" }
$f = '@OData.Community.Display.V1.FormattedValue'

$kql = @"
AppTraces
| where TimeGenerated > datetime($($run.started))
| where Message startswith "QueueConsumer message" or Message startswith "Webhook received"
| project TimeGenerated, Message
| order by TimeGenerated asc
"@
$deadline = (Get-Date).AddSeconds($MaxWaitSeconds)
do {
    $jobs = (Invoke-RestMethod "$api/asyncoperations?`$select=name,statuscode,message,createdon,completedon&`$filter=createdon ge $($run.started) and operationtype eq 1&`$orderby=createdon asc" -Headers $dvH).value
    $rows = (Invoke-RestMethod "https://api.loganalytics.io/v1/workspaces/$($n13.workspaceCustomerId)/query" -Method Post -Headers $laH -ContentType 'application/json' -Body (@{ query = $kql } | ConvertTo-Json)).tables[0].rows
    $metric = (Invoke-AzRestMethod -Method GET -Path "/subscriptions/$sub/resourceGroups/rg-fmh-dev/providers/Microsoft.EventHub/namespaces/$($n.eventHubs)/providers/Microsoft.Insights/metrics?api-version=2023-10-01&metricnames=IncomingMessages&timespan=PT1H&interval=PT1M&aggregation=Total").Content | ConvertFrom-Json
    $ehIn = ($metric.value[0].timeseries.data | Measure-Object -Property total -Sum).Sum
    $queueLines = @($rows | Where-Object { $_[1] -like 'QueueConsumer*' }).Count
    $pending = @($jobs | Where-Object { $_.statuscode -lt 30 }).Count
    if ($queueLines -ge 2 -and $ehIn -ge 3 -and $pending -eq 0) { break }
    Start-Sleep 20
} while ((Get-Date) -lt $deadline)

$out = @("Test run $($run.stamp): P1 = $($run.p1), P3 = $($run.p3), started $($run.started)", "",
         "== Dataverse async jobs (system jobs) created by the steps ==")
$out += $jobs | ForEach-Object { "  {0,-70} {1,-10} {2}" -f $_.name, $_."statuscode$f", ($_.message -replace '\s+', ' ').Substring(0, [Math]::Min(120, ($_.message -replace '\s+', ' ').Length)) }
$out += "", "== Application Insights: WorkOrderWebhook + QueueConsumer ==", $kql
$out += $rows | ForEach-Object { "  {0:u}  {1}" -f ([datetime]$_[0]).ToUniversalTime(), $_[1] }
$out += "", "== Event Hubs $($n.eventHubs): IncomingMessages in the last hour = $ehIn (expected >= 3) =="
$out | Set-Content (Join-Path $PSScriptRoot 'verify-events.txt') -Encoding utf8
$out
