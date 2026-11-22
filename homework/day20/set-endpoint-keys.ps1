# Day 20 Task 5 - service-endpoint secrets don't travel in a solution. Copy them into FMH-Prod (never printed):
#   "FMH WorkOrderWebhook"            authtype 4 (WebhookKey) -> function key of WorkOrderWebhook
#   "FMH Service Bus fmh-workorders"  authtype 2 (SASKey)     -> SAS rule dataverse-send
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'dv.ps1')
$rg = '/subscriptions/f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4/resourceGroups/rg-fmh-dev/providers'

$fk = ((Invoke-AzRestMethod -Method POST -Path "$rg/Microsoft.Web/sites/func-fmh-dev-l2m83/functions/WorkOrderWebhook/listkeys?api-version=2023-12-01").Content | ConvertFrom-Json).default
$sb = Invoke-AzRestMethod -Method POST -Path "$rg/Microsoft.ServiceBus/namespaces/sb-fmh-dev-98rvt/queues/fmh-workorders/authorizationRules/dataverse-send/listKeys?api-version=2022-10-01-preview"
if ($sb.StatusCode -ge 300) { $sb = Invoke-AzRestMethod -Method POST -Path "$rg/Microsoft.ServiceBus/namespaces/sb-fmh-dev-98rvt/authorizationRules/dataverse-send/listKeys?api-version=2022-10-01-preview" }
$sbKey = ($sb.Content | ConvertFrom-Json).primaryKey
if (-not $fk -or -not $sbKey) { throw "could not read keys (function key: $([bool]$fk), SAS: $([bool]$sbKey))" }

$eps = (Invoke-Dv prod 'serviceendpoints?$select=serviceendpointid,name,authtype').value
$wh = $eps | Where-Object name -eq 'FMH WorkOrderWebhook'
$q  = $eps | Where-Object name -eq 'FMH Service Bus fmh-workorders'
Invoke-Dv prod "serviceendpoints($($wh.serviceendpointid))" -Method Patch -Body @{ authvalue = $fk } | Out-Null
'webhook key set'
Invoke-Dv prod "serviceendpoints($($q.serviceendpointid))" -Method Patch -Body @{ saskeyname = 'dataverse-send'; saskey = $sbKey } | Out-Null
'service bus SAS key set'
$fk = $null; $sbKey = $null
