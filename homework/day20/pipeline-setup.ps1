# Day 20 Task 1 - custom-host pipeline "FMH Release": FMH-Dev -> Deploy to Test -> Deploy to Prod (pre-deployment step required).
# Idempotent: re-running finds existing rows by name.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'dv.ps1')

function Get-OrCreate($set, $filter, $body) {
  $hit = (Invoke-Dv host "$set`?`$filter=$filter").value | Select-Object -First 1
  if ($hit) { return $hit."$($set.TrimEnd('s'))id" }
  return Invoke-Dv host $set -Method Post -Body $body
}

$envs = @(
  @{ name = 'FMH-Dev';  environmentid = 'ba0894ab-0a84-ecb0-8cfc-5ade5bec6914'; environmenttype = 200000000 }
  @{ name = 'FMH-Test'; environmentid = '29d42f3b-60a3-e201-9273-ab595b76f202'; environmenttype = 200000001 }
  @{ name = 'FMH-Prod'; environmentid = '815a5b03-6aca-ef84-b566-e9975ec6e211'; environmenttype = 200000001 }
)
$ids = @{}
foreach ($e in $envs) { $ids[$e.name] = Get-OrCreate 'deploymentenvironments' "name eq '$($e.name)'" $e; "env $($e.name) -> $($ids[$e.name])" }

$pipe = Get-OrCreate 'deploymentpipelines' "name eq 'FMH Release'" @{ name = 'FMH Release'; description = 'AB-400 Day 20: FacilitiesMaintenanceHub Dev -> Test -> Prod' }
"pipeline FMH Release -> $pipe"

# link the development (source) environment to the pipeline (N:N)
try {
  Invoke-Dv host "deploymentpipelines($pipe)/deploymentpipeline_deploymentenvironment/`$ref" -Method Post -Body @{ '@odata.id' = "$($script:DvOrgs.host)/api/data/v9.2/deploymentenvironments($($ids['FMH-Dev']))" } | Out-Null
  'linked FMH-Dev as development environment'
} catch { if ("$_" -match 'duplicate|already') { 'FMH-Dev already linked' } else { throw } }

$test = Get-OrCreate 'deploymentstages' "name eq 'Deploy to Test' and _deploymentpipelineid_value eq $pipe" @{
  name = 'Deploy to Test'; 'deploymentpipelineid@odata.bind' = "/deploymentpipelines($pipe)"
  'targetdeploymentenvironmentid@odata.bind' = "/deploymentenvironments($($ids['FMH-Test']))"
}
"stage Deploy to Test -> $test"
$prod = Get-OrCreate 'deploymentstages' "name eq 'Deploy to Prod' and _deploymentpipelineid_value eq $pipe" @{
  name = 'Deploy to Prod'; 'deploymentpipelineid@odata.bind' = "/deploymentpipelines($pipe)"
  'targetdeploymentenvironmentid@odata.bind' = "/deploymentenvironments($($ids['FMH-Prod']))"
  'previousdeploymentstageid@odata.bind' = "/deploymentstages($test)"
  predeploymentsteprequired = $true
}
"stage Deploy to Prod -> $prod (pre-deployment step required)"

# environment validation status (the host checks each environment asynchronously)
(Invoke-Dv host 'deploymentenvironments?$select=name,validationstatus,ismanageddenvironment,errormessage').value |
  ForEach-Object { "  $($_.name): validation=$($_.validationstatus) managed=$($_.ismanageddenvironment) $($_.errormessage)" }
