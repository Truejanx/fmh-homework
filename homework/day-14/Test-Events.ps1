# Day 14 - end-to-end test of all three endpoint types + the P1 publisher. Output -> test-events.txt
$ErrorActionPreference = 'Stop'
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
$t = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$h = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0'; Prefer = 'return=representation' }
$stamp = (Get-Date).ToString('HHmmss'); $started = (Get-Date).ToUniversalTime().AddSeconds(-5).ToString('o')
$log = [System.Collections.Generic.List[string]]::new()
function Log($s) { $line = "[{0:HH:mm:ss}] {1}" -f (Get-Date), $s; $log.Add($line); Write-Host $line }
function Create($set, $obj) { Invoke-RestMethod "$api/$set" -Method Post -Headers $h -Body ($obj | ConvertTo-Json) -ContentType 'application/json' }

$asset = (Invoke-RestMethod "$api/fmh_assets?`$select=fmh_assetid,fmh_name&`$top=1" -Headers $h).value[0]
Log "Using asset '$($asset.fmh_name)' for the P1 work order (ValidateWorkOrderCreate requires one)"

$p1 = Create 'fmh_workorders?$select=fmh_workorderid,fmh_number' @{ fmh_name = "D14-TEST P1 $stamp"; fmh_priority = 1; fmh_status = 1; 'fmh_Asset@odata.bind' = "/fmh_assets($($asset.fmh_assetid))" }
Log "1. Created P1 work order $($p1.fmh_number) -> expect: webhook (sync) + PublishP1ToServiceBus posts to the queue"
$p3 = Create 'fmh_workorders?$select=fmh_workorderid,fmh_number' @{ fmh_name = "D14-TEST P3 $stamp"; fmh_priority = 3; fmh_status = 1 }
Log "2. Created P3 work order $($p3.fmh_number) -> expect: webhook only; the plug-in publishes nothing"

$h2 = $h.Clone(); $h2.Remove('Prefer')
Invoke-RestMethod "$api/fmh_workorders($($p3.fmh_workorderid))" -Method Patch -Headers $h2 -Body '{"fmh_status":2}' -ContentType 'application/json' | Out-Null
Log "3. Status of $($p3.fmh_number) New -> In Progress -> expect: Service Bus async step posts to the queue"

1..3 | ForEach-Object {
    Create 'fmh_sensorreadings' @{ fmh_name = "D14-EH-$stamp-$_"; fmh_assetid = 'SENSOR-EH'; fmh_value = 20 + $_; fmh_readingtime = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') } | Out-Null
}
Log "4. Created 3 sensor readings D14-EH-$stamp-* -> expect: 3 events in Event Hub fmh-telemetry"
@{ stamp = $stamp; p1 = $p1.fmh_number; p3 = $p3.fmh_number; started = $started } | ConvertTo-Json | Set-Content (Join-Path $PSScriptRoot 'last-test.json')
$log | Set-Content (Join-Path $PSScriptRoot 'test-events.txt') -Encoding utf8
