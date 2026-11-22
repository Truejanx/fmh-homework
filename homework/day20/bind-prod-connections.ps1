# Day 20 Task 5 - bind FMH-Prod connection references to the user's own OAuth connections (runs as the signed-in user,
# who owns them; a service principal can't use another user's OAuth connection - allowSharing=False), then turn on flows.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'dv.ps1')
$map = (Get-Content (Join-Path $PSScriptRoot 'ado\fmh\settings\prod.deploymentsettings.user-run.json') -Raw | ConvertFrom-Json).ConnectionReferences
$refs = (Invoke-Dv prod 'connectionreferences?$select=connectionreferenceid,connectionreferencelogicalname,connectionid').value
foreach ($m in $map) {
  $r = $refs | Where-Object connectionreferencelogicalname -eq $m.LogicalName
  if (-not $r) { "not in Prod: $($m.LogicalName)"; continue }
  if ($r.connectionid -eq $m.ConnectionId) { "already bound: $($m.LogicalName)"; continue }
  Invoke-Dv prod "connectionreferences($($r.connectionreferenceid))" -Method Patch -Body @{ connectionid = $m.ConnectionId } | Out-Null
  "bound: $($m.LogicalName)"
}
# turn on the FMH cloud flows that are off (statecode 0 = Draft/Off, 1 = Activated)
foreach ($f in (Invoke-Dv prod "workflows?`$select=workflowid,name,statecode&`$filter=category eq 5 and statecode eq 0 and startswith(name,'FMH')").value) {
  try { Invoke-Dv prod "workflows($($f.workflowid))" -Method Patch -Body @{ statecode = 1; statuscode = 2 } | Out-Null; "flow on: $($f.name)" }
  catch { "flow FAILED to turn on: $($f.name) :: $($_.ErrorDetails.Message)" }
}
