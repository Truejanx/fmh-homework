# Day 14 - Dataverse side: service endpoints + steps. Re-runnable. SAS keys are read from Azure and never printed.
#  Task 1: webhook endpoint (from Day 13) - re-enable its sync PostOperation step on Work Order Create (rollback test step stays off)
#  Task 2: Service Bus queue endpoint + ASYNC step on Work Order Update (filtering fmh_status); then try to make it SYNC
#  Task 4: Event Hub endpoint + ASYNC step on Sensor Reading Create
#  Task 5: PublishP1ToServiceBus plug-in steps (Create + Update of fmh_priority, async), unsecure config = SB endpoint ID
$ErrorActionPreference = 'Stop'
$sub = 'f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4'
$n = Get-Content (Join-Path $PSScriptRoot 'names.json') | ConvertFrom-Json
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
$assemblyId = 'd4b5a799-5869-4beb-bc7c-4fe564be044f'
$log = [System.Collections.Generic.List[string]]::new(); function Log($s) { $log.Add($s); Write-Host $s }

$sig = Get-AuthenticodeSignature 'C:\Users\mainm\FMH.Plugins\bin\Debug\net462\FMH.Plugins.dll'
if ($sig.SignerCertificate.Thumbprint -ne 'FE657D96D9DCC35233A835313EB3752D8DDA3AE7') { throw 'FMH.Plugins.dll is not signed with the managed-identity cert - re-sign before pushing!' }

function SasKey($path) { ((Invoke-AzRestMethod -Method POST -Path "$path/listKeys?api-version=2024-01-01").Content | ConvertFrom-Json).primaryKey }
$rgp = "/subscriptions/$sub/resourceGroups/rg-fmh-dev/providers"
$sbKey = SasKey "$rgp/Microsoft.ServiceBus/namespaces/$($n.serviceBus)/queues/$($n.queue)/authorizationRules/dataverse-send"
$ehKey = SasKey "$rgp/Microsoft.EventHub/namespaces/$($n.eventHubs)/eventhubs/$($n.hub)/authorizationRules/dataverse-send"
if (-not $sbKey -or -not $ehKey) { throw 'Could not read SAS keys' }

$t = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$h = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0'; 'Content-Type' = 'application/json; charset=utf-8'
        'MSCRM.SolutionUniqueName' = 'FacilitiesMaintenanceHub'; Prefer = 'return=representation' }
function Get1($path) { (Invoke-RestMethod "$api/$path" -Headers $h).value | Select-Object -First 1 }
function Post($set, $obj) { Invoke-RestMethod "$api/$set" -Method Post -Headers $h -Body ($obj | ConvertTo-Json -Depth 5) }
function Patch($path, $obj) { $h2 = $h.Clone(); $h2.Remove('Prefer'); Invoke-RestMethod "$api/$path" -Method Patch -Headers $h2 -Body ($obj | ConvertTo-Json -Depth 5) | Out-Null }

function Endpoint($name, $contract, $ns, $path, $key, $desc) {
    $e = Get1 "serviceendpoints?`$select=serviceendpointid&`$filter=name eq '$name'"
    if ($e) { Log "Endpoint exists: $name ($($e.serviceendpointid))"; return $e.serviceendpointid }
    $e = Post 'serviceendpoints' @{ name = $name; contract = $contract; connectionmode = 1; authtype = 2   # 2 = SASKey
        namespaceaddress = "sb://$ns.servicebus.windows.net/"; path = $path; saskeyname = 'dataverse-send'; saskey = $key
        messageformat = 2; userclaim = 1; description = $desc }                                          # 2 = JSON
    Log "Endpoint created: $name ($($e.serviceendpointid))"; $e.serviceendpointid
}
$sbId = Endpoint 'FMH Service Bus fmh-workorders' 6 $n.serviceBus $n.queue $sbKey 'Day 14: Service Bus queue (contract PersistentQueue = PRT 'Queue', JSON, SAS send-only)'
$ehId = Endpoint 'FMH Event Hub fmh-telemetry' 7 $n.eventHubs $n.hub $ehKey 'Day 14: Event Hub (JSON, SAS send-only)'

function MsgId($m) { (Get1 "sdkmessages?`$select=sdkmessageid&`$filter=name eq '$m'").sdkmessageid }
function FilterId($m, $table) { (Get1 "sdkmessagefilters?`$select=sdkmessagefilterid&`$filter=primaryobjecttypecode eq '$table' and _sdkmessageid_value eq $(MsgId $m)").sdkmessagefilterid }
function Step([string]$name, [string]$message, [string]$table, [int]$mode, [string]$bindName, [string]$bindValue, [string]$filtering, [string]$config) {
    $s = Get1 "sdkmessageprocessingsteps?`$select=sdkmessageprocessingstepid&`$filter=name eq '$name'"
    if ($s) { Log "Step exists: $name"; return $s.sdkmessageprocessingstepid }
    $body = @{ name = $name; stage = 40; mode = $mode; rank = 1; supporteddeployment = 0; asyncautodelete = $false
        'sdkmessageid@odata.bind' = "/sdkmessages($(MsgId $message))"; 'sdkmessagefilterid@odata.bind' = "/sdkmessagefilters($(FilterId $message $table))" }
    $body[$bindName] = $bindValue
    if ($filtering) { $body['filteringattributes'] = $filtering }
    if ($config) { $body['configuration'] = $config }
    $s = Post 'sdkmessageprocessingsteps' $body
    Log "Step created: $name ($(if($mode -eq 1){'async'}else{'sync'}))"; $s.sdkmessageprocessingstepid
}

# Task 1 - webhook step back on, rollback test stays off
Patch 'sdkmessageprocessingsteps(382aaadf-95e3-f111-84ea-7ced8d6eecf6)' @{ statecode = 0; statuscode = 1 }
Log "Webhook step 'FMH WorkOrderWebhook: Create of fmh_workorder' re-enabled (sync PostOperation)"

# Task 2 - Service Bus, async, Update of Status
$sbStep = Step 'FMH Service Bus: Update of fmh_workorder status (async)' 'Update' 'fmh_workorder' 1 'eventhandler_serviceendpoint@odata.bind' "/serviceendpoints($sbId)" 'fmh_status' ''
Log "Trying to switch the Service Bus step to SYNCHRONOUS..."
try { Patch "sdkmessageprocessingsteps($sbStep)" @{ mode = 0 }; Log "-> accepted (unexpected!)" }
catch { Log ("-> REJECTED: " + (($_.ErrorDetails.Message | ConvertFrom-Json).error.message)) }

# Task 4 - Event Hub, async, Sensor Reading Create
Step 'FMH Event Hub: Create of fmh_sensorreading (async)' 'Create' 'fmh_sensorreading' 1 'eventhandler_serviceendpoint@odata.bind' "/serviceendpoints($ehId)" '' '' | Out-Null

# Task 5 - P1 publisher plug-in
$pt = Get1 "plugintypes?`$select=plugintypeid&`$filter=typename eq 'FMH.Plugins.PublishP1ToServiceBus'"
if (-not $pt) { $pt = Post 'plugintypes' @{ typename = 'FMH.Plugins.PublishP1ToServiceBus'; name = 'FMH.Plugins.PublishP1ToServiceBus'; friendlyname = 'PublishP1ToServiceBus'
    'pluginassemblyid@odata.bind' = "/pluginassemblies($assemblyId)" }; Log "Plug-in type created: PublishP1ToServiceBus" }
Step 'FMH.Plugins.PublishP1ToServiceBus: Create of fmh_workorder (async)' 'Create' 'fmh_workorder' 1 'eventhandler_plugintype@odata.bind' "/plugintypes($($pt.plugintypeid))" '' $sbId | Out-Null
Step 'FMH.Plugins.PublishP1ToServiceBus: Update of fmh_workorder priority (async)' 'Update' 'fmh_workorder' 1 'eventhandler_plugintype@odata.bind' "/plugintypes($($pt.plugintypeid))" 'fmh_priority' $sbId | Out-Null

$log | Set-Content (Join-Path $PSScriptRoot 'registration-log.txt') -Encoding utf8
