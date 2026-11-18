# Day 13 - Task 4 setup: on fmh_workorder Create (synchronous PostOperation)
#   rank 1 = webhook -> WorkOrderWebhook Azure Function (writes a WEBHOOK-<name> Sensor Reading via its own connection)
#   rank 2 = RollbackTest plug-in (throws for names starting ROLLBACK-TEST)
# The function key is read from Azure and stored only in the service endpoint (never printed). Re-runnable.
$ErrorActionPreference = 'Stop'
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
$assemblyId = 'd4b5a799-5869-4beb-bc7c-4fe564be044f'
$n = Get-Content (Join-Path $PSScriptRoot 'names.json') | ConvertFrom-Json
$fnPath = "/subscriptions/f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4/resourceGroups/rg-fmh-dev/providers/Microsoft.Web/sites/$($n.func)/functions/WorkOrderWebhook/listkeys?api-version=2024-04-01"
$fnKey = ((Invoke-AzRestMethod -Method POST -Path $fnPath).Content | ConvertFrom-Json).default
if (-not $fnKey) { throw 'Could not read the function key' }

$t = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$h = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0'; 'Content-Type' = 'application/json; charset=utf-8'
        'MSCRM.SolutionUniqueName' = 'FacilitiesMaintenanceHub'; Prefer = 'return=representation' }
function Get1($path) { (Invoke-RestMethod "$api/$path" -Headers $h).value | Select-Object -First 1 }
function Post($set, $obj) { Invoke-RestMethod "$api/$set" -Method Post -Headers $h -Body ($obj | ConvertTo-Json -Depth 5) }

# Webhook service endpoint (contract 8 = Webhook, authtype 4 = WebhookKey -> sent as ?code=<key>)
$se = Get1 "serviceendpoints?`$select=serviceendpointid&`$filter=name eq 'FMH WorkOrderWebhook'"
if (-not $se) {
    $se = Post 'serviceendpoints' @{ name = 'FMH WorkOrderWebhook'; contract = 8; authtype = 4; authvalue = $fnKey
        url = "https://$($n.func).azurewebsites.net/api/workorderwebhook"; messageformat = 2; userclaim = 1
        description = 'Day 13/14: Azure Function WorkOrderWebhook (function key auth)' }
    "Service endpoint created: $($se.serviceendpointid)"
} else { "Service endpoint exists: $($se.serviceendpointid)" }

# Plug-in type for RollbackTest
$pt = Get1 "plugintypes?`$select=plugintypeid&`$filter=typename eq 'FMH.Plugins.RollbackTest'"
if (-not $pt) {
    $pt = Post 'plugintypes' @{ typename = 'FMH.Plugins.RollbackTest'; name = 'FMH.Plugins.RollbackTest'; friendlyname = 'RollbackTest'
        'pluginassemblyid@odata.bind' = "/pluginassemblies($assemblyId)" }
    "Plug-in type created: $($pt.plugintypeid)"
} else { "Plug-in type exists: $($pt.plugintypeid)" }

$msg = Get1 "sdkmessages?`$select=sdkmessageid&`$filter=name eq 'Create'"
$flt = Get1 "sdkmessagefilters?`$select=sdkmessagefilterid&`$filter=primaryobjecttypecode eq 'fmh_workorder' and _sdkmessageid_value eq $($msg.sdkmessageid)"

function Step([string]$name, [int]$rank, [string]$bindName, [string]$bindValue) {
    $s = Get1 "sdkmessageprocessingsteps?`$select=sdkmessageprocessingstepid&`$filter=name eq '$name'"
    if ($s) { return "Step exists: $name" }
    $body = @{ name = $name; stage = 40; mode = 0; rank = $rank; supporteddeployment = 0; asyncautodelete = $false
        'sdkmessageid@odata.bind' = "/sdkmessages($($msg.sdkmessageid))"
        'sdkmessagefilterid@odata.bind' = "/sdkmessagefilters($($flt.sdkmessagefilterid))" }
    $body[$bindName] = $bindValue
    $s = Post 'sdkmessageprocessingsteps' $body
    "Step created: $name ($($s.sdkmessageprocessingstepid))"
}
Step 'FMH WorkOrderWebhook: Create of fmh_workorder (sync post-op, rank 1)' 1 'eventhandler_serviceendpoint@odata.bind' "/serviceendpoints($($se.serviceendpointid))"
Step 'FMH.Plugins.RollbackTest: Create of fmh_workorder (sync post-op, rank 2)' 2 'eventhandler_plugintype@odata.bind' "/plugintypes($($pt.plugintypeid))"
