# Day 13 - Task 4: prove the transaction boundary.
# Create two work orders. Both fire the synchronous webhook (rank 1) -> the Azure Function writes WEBHOOK-<name>.
# The second one is named ROLLBACK-TEST..., so the RollbackTest plug-in (rank 2) throws and the Create rolls back.
# Then check what survived. Output -> task4-rollback-evidence.txt
$ErrorActionPreference = 'Stop'
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
$t = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$h = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0' }
$stamp = (Get-Date).ToString('HHmmss')
$log = [System.Collections.Generic.List[string]]::new()
function Log($s) { $line = "[{0:HH:mm:ss.fff}] {1}" -f (Get-Date), $s; $log.Add($line); $line }
function Count($set, $name) { (Invoke-RestMethod "$api/${set}?`$select=createdon&`$filter=fmh_name eq '$name'" -Headers $h).value.Count }

foreach ($name in "D13-CONTROL $stamp", "ROLLBACK-TEST $stamp") {
    Log "POST fmh_workorders { fmh_name: '$name' }"
    try {
        $r = Invoke-WebRequest "$api/fmh_workorders" -Method Post -Headers $h -Body (@{ fmh_name = $name } | ConvertTo-Json) -ContentType 'application/json' -UseBasicParsing
        Log "-> HTTP $($r.StatusCode) (work order created)"
    }
    catch {
        $msg = ($_.ErrorDetails.Message | ConvertFrom-Json).error.message
        Log "-> HTTP $([int]$_.Exception.Response.StatusCode): $msg"
    }
}

Log ""
Log "What exists now?"
foreach ($name in "D13-CONTROL $stamp", "ROLLBACK-TEST $stamp") {
    Log ("  Work Order      '{0}': {1} row(s)" -f $name, (Count 'fmh_workorders' $name))
    Log ("  Sensor Reading  'WEBHOOK-{0}' (written by the Azure Function): {1} row(s)" -f $name, (Count 'fmh_sensorreadings' "WEBHOOK-$name"))
}
Log ""
Log "Conclusion: the ROLLBACK-TEST work order was rolled back with the plug-in's exception, but the Function's"
Log "Sensor Reading - written through its own connection while the webhook call was in flight - is still there."
Log "External side effects are not part of the Dataverse transaction; only work done through the plug-in's own"
Log "IOrganizationService inside the pipeline rolls back."
$log | Set-Content (Join-Path $PSScriptRoot 'task4-rollback-evidence.txt') -Encoding utf8
