# Day 14 - Azure side: Service Bus (Basic) queue fmh-workorders + Event Hubs (Basic) hub fmh-telemetry.
# Least privilege: Dataverse gets SEND-only SAS rules; the Function gets a LISTEN-only rule. Keys are never printed.
# Re-runnable. Names saved to names.json.
$ErrorActionPreference = 'Stop'
$sub = 'f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4'; $rg = 'rg-fmh-dev'; $loc = 'eastus'
$base = "/subscriptions/$sub/resourceGroups/$rg/providers"
$namesFile = Join-Path $PSScriptRoot 'names.json'
if (Test-Path $namesFile) { $n = Get-Content $namesFile | ConvertFrom-Json }
else {
    $rand = -join ((48..57) + (97..122) | Get-Random -Count 5 | ForEach-Object { [char]$_ })
    $n = [pscustomobject]@{ serviceBus = "sb-fmh-dev-$rand"; queue = 'fmh-workorders'; eventHubs = "evhns-fmh-dev-$rand"; hub = 'fmh-telemetry' }
    $n | ConvertTo-Json | Set-Content $namesFile
}
$n | Format-List

function Arm($method, $path, $body) {
    $r = if ($body) { Invoke-AzRestMethod -Method $method -Path $path -Payload ($body | ConvertTo-Json -Depth 10) } else { Invoke-AzRestMethod -Method $method -Path $path }
    if ($r.StatusCode -ge 300) { throw "$method $path -> $($r.StatusCode): $($r.Content)" }
    if ($r.Content) { $r.Content | ConvertFrom-Json } else { $null }
}
function WaitFor($path, $what) {
    for ($i = 0; $i -lt 60; $i++) { $x = Arm GET $path; if ($x.properties.provisioningState -eq 'Succeeded') { return $x }; Start-Sleep 5 }
    throw "$what did not finish provisioning"
}
foreach ($p in 'Microsoft.ServiceBus', 'Microsoft.EventHub') { Arm POST "/subscriptions/$sub/providers/$p/register?api-version=2021-04-01" | Out-Null }

# ---- Service Bus ----
$sbNs = "$base/Microsoft.ServiceBus/namespaces/$($n.serviceBus)"
Arm PUT "${sbNs}?api-version=2022-10-01-preview" @{ location = $loc; sku = @{ name = 'Basic'; tier = 'Basic' }; properties = @{ minimumTlsVersion = '1.2' } } | Out-Null
WaitFor "${sbNs}?api-version=2022-10-01-preview" 'Service Bus namespace' | Out-Null
Arm PUT "$sbNs/queues/$($n.queue)?api-version=2022-10-01-preview" @{ properties = @{ maxDeliveryCount = 5; defaultMessageTimeToLive = 'P7D'; lockDuration = 'PT1M' } } | Out-Null
Arm PUT "$sbNs/queues/$($n.queue)/authorizationRules/dataverse-send?api-version=2022-10-01-preview" @{ properties = @{ rights = @('Send') } } | Out-Null
Arm PUT "$sbNs/queues/$($n.queue)/authorizationRules/func-listen?api-version=2022-10-01-preview" @{ properties = @{ rights = @('Listen') } } | Out-Null
"Service Bus $($n.serviceBus) / queue $($n.queue) ready (rules: dataverse-send = Send, func-listen = Listen)"

# ---- Event Hubs ----
$ehNs = "$base/Microsoft.EventHub/namespaces/$($n.eventHubs)"
Arm PUT "${ehNs}?api-version=2024-01-01" @{ location = $loc; sku = @{ name = 'Basic'; tier = 'Basic'; capacity = 1 }; properties = @{ minimumTlsVersion = '1.2' } } | Out-Null
WaitFor "${ehNs}?api-version=2024-01-01" 'Event Hubs namespace' | Out-Null
Arm PUT "$ehNs/eventhubs/$($n.hub)?api-version=2024-01-01" @{ properties = @{ partitionCount = 2; messageRetentionInDays = 1 } } | Out-Null
Arm PUT "$ehNs/eventhubs/$($n.hub)/authorizationRules/dataverse-send?api-version=2024-01-01" @{ properties = @{ rights = @('Send') } } | Out-Null
"Event Hubs $($n.eventHubs) / hub $($n.hub) ready (rule: dataverse-send = Send)"
