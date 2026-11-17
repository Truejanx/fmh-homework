# Day 12 - Task 1 (Web API): run the fmh_AssignTechnician custom API as a BACKGROUND OPERATION.
#   Prefer: respond-async  ->  202 Accepted + Location header  ->  poll the backgroundoperation row.
# Uses your signed-in Az PowerShell account (delegated). Prints token claims never; writes a trace file.
$ErrorActionPreference = 'Stop'
$org  = 'https://fmhdevcliff26.crm.dynamics.com'
$api  = "$org/api/data/v9.2"
$woId = '7e101b5e-0be2-f111-84ea-7ced8d6eecf6'   # WO-202611-0011 "THIS TEST" (BU North)
$out  = Join-Path $PSScriptRoot 'task1-webapi-trace.txt'

$t   = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$base = @{ Authorization = "Bearer $tok"; 'OData-Version' = '4.0'; 'OData-MaxVersion' = '4.0'; Accept = 'application/json' }
$url  = "$api/fmh_workorders($woId)/Microsoft.Dynamics.CRM.fmh_AssignTechnician"
$body = '{ "SkillTag": "HVAC" }'
$log  = [System.Collections.Generic.List[string]]::new()
function Log($s) { $line = "[{0:HH:mm:ss.fff}] {1}" -f (Get-Date), $s; $log.Add($line); $line }

Log "=== A. SYNCHRONOUS call (no Prefer header) - the caller waits for the answer ==="
Log "POST $url"
Log "Body: $body"
$sw = [Diagnostics.Stopwatch]::StartNew()
$r  = Invoke-WebRequest $url -Method Post -Headers $base -Body $body -ContentType 'application/json' -UseBasicParsing
Log "-> HTTP $($r.StatusCode) after $($sw.ElapsedMilliseconds) ms"
Log "-> Body: $($r.Content)"
Log ""

Log "=== B. BACKGROUND call (Prefer: respond-async) - the caller gets a ticket and leaves ==="
$h = $base.Clone(); $h['Prefer'] = 'respond-async'
Log "POST $url"
Log "Prefer: respond-async"
Log "Body: $body"
$sw.Restart()
$r  = Invoke-WebRequest $url -Method Post -Headers $h -Body $body -ContentType 'application/json' -UseBasicParsing
$loc = $r.Headers['Location']
Log "-> HTTP $($r.StatusCode) $($r.StatusDescription) after $($sw.ElapsedMilliseconds) ms"
Log "-> Body length: $($r.Content.Length) (empty - no result yet)"
Log "-> Location: $loc"
$bgId = $loc.Split('/')[-1]
Log ""

Log "=== C. POLL the backgroundoperation row until it finishes ==="
$ph = $base.Clone(); $ph['Prefer'] = 'odata.include-annotations="OData.Community.Display.V1.FormattedValue"'
$f  = '@OData.Community.Display.V1.FormattedValue'
$sel = 'name,displayname,backgroundoperationstatecode,backgroundoperationstatuscode,starttime,endtime,retrycount,runas,inputparameters,outputparameters,errorcode,errormessage'
$pollUrl = "$api/backgroundoperations($bgId)?`$select=$sel"
Log "GET $api/backgroundoperations($bgId)"
for ($i = 1; $i -le 30; $i++) {
    $b = Invoke-RestMethod $pollUrl -Headers $ph
    Log ("poll {0,2}: state = {1} ({2}), status = {3} ({4})" -f $i,
        $b."backgroundoperationstatecode$f", $b.backgroundoperationstatecode,
        $b."backgroundoperationstatuscode$f", $b.backgroundoperationstatuscode)
    if ($b.backgroundoperationstatuscode -ge 30) { break }   # 30 Succeeded, 40+ = failed/cancelled
    Start-Sleep -Seconds 2
}
Log ""
Log "Final row:"
Log "  name             = $($b.name)"
Log "  starttime        = $($b.starttime)"
Log "  endtime          = $($b.endtime)"
Log "  retrycount       = $($b.retrycount)"
Log "  runas (user id)  = $($b.runas)"
Log "  inputparameters  = $($b.inputparameters)"
Log "  errorcode        = $($b.errorcode)"
Log "  errormessage     = $($b.errormessage)"
Log "  outputparameters = $($b.outputparameters)"

$wo = Invoke-RestMethod "$api/fmh_workorders($woId)?`$select=fmh_number,_fmh_assignedtechnician_value" -Headers $ph -ErrorAction SilentlyContinue
if ($wo) { Log "Work order $($wo.fmh_number) technician now: $($wo."_fmh_assignedtechnician_value$f")" }

$log | Set-Content $out -Encoding utf8
"`nTrace written to $out"
