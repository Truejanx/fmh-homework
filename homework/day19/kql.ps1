# Day 19 helper: run a KQL query against log-fmh-dev (workspace behind appi-fmh-dev). Usage: .\kql.ps1 "<query>"
param([Parameter(Mandatory)][string]$Query)
$sub = 'f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4'
$ws = (Invoke-AzRestMethod -Method GET -Path "/subscriptions/$sub/resourceGroups/rg-fmh-dev/providers/Microsoft.OperationalInsights/workspaces/log-fmh-dev?api-version=2022-10-01").Content | ConvertFrom-Json
$tok = (Get-AzAccessToken -ResourceUrl 'https://api.loganalytics.io').Token
if ($tok -is [securestring]) { $tok = [System.Net.NetworkCredential]::new('', $tok).Password }
$body = @{ query = $Query } | ConvertTo-Json
$r = Invoke-RestMethod -Method Post -Uri "https://api.loganalytics.io/v1/workspaces/$($ws.properties.customerId)/query" -Headers @{ Authorization = "Bearer $tok" } -ContentType 'application/json' -Body $body
$cols = $r.tables[0].columns.name
($cols -join ' | ')
foreach ($row in $r.tables[0].rows) { ($row -join ' | ') }
"rows: $($r.tables[0].rows.Count)"
