# Day 20 - Azure DevOps "Power Platform" (powerplatform-spn) service connections for FMH-Dev and FMH-Prod,
# using the FMH Code App Deployer service principal. Secret: Key Vault -> ADO (stored as a secret there), never printed.
$ErrorActionPreference = 'Stop'
function Get-Tok($res) { $t = (Get-AzAccessToken -ResourceUrl $res).Token; if ($t -is [securestring]) { $t = [System.Net.NetworkCredential]::new('', $t).Password }; $t }
$ado = @{ Authorization = 'Bearer ' + (Get-Tok '499b84ac-1321-427f-aa17-267ca6975798') }
$org = 'https://dev.azure.com/cliffbradshaw'; $projectId = 'ac599f1b-1535-45fe-829f-9c6426358338'
$sp = Get-Content 'C:\Users\mainm\homework\day-19\sp.json' | ConvertFrom-Json
$secret = (Invoke-RestMethod -Headers @{ Authorization = 'Bearer ' + (Get-Tok 'https://vault.azure.net') } -Uri 'https://kv-fmh-dev-3dba0.vault.azure.net/secrets/CodeAppDeployerSecret?api-version=7.4').value

$existing = (Invoke-RestMethod -Headers $ado -Uri "$org/PL400-ALM/_apis/serviceendpoint/endpoints?api-version=7.1").value
foreach ($c in @(@{ name = 'FMH-Dev SPN'; url = 'https://fmhdevcliff26.crm.dynamics.com/' }, @{ name = 'FMH-Prod SPN'; url = 'https://fmhprodcliff26.crm.dynamics.com/' })) {
  if ($existing.name -contains $c.name) { "$($c.name): exists"; continue }
  $body = @{
    name = $c.name; type = 'powerplatform-spn'; url = $c.url; isShared = $false
    description = 'AB-400 Day 20 - FMH Code App Deployer service principal'
    authorization = @{ scheme = 'None'; parameters = @{ tenantId = 'adbe50e1-0aa3-42fe-94e0-7053a07c06bf'; applicationId = $sp.appId; clientSecret = $secret } }
    serviceEndpointProjectReferences = @(@{ projectReference = @{ id = $projectId; name = 'PL400-ALM' }; name = $c.name })
  } | ConvertTo-Json -Depth 6
  $r = Invoke-RestMethod -Headers $ado -Method Post -Uri "$org/_apis/serviceendpoint/endpoints?api-version=7.1" -ContentType 'application/json' -Body $body
  "$($c.name): created id=$($r.id) ready=$($r.isReady)"
  # let every pipeline in the project use it (otherwise the first run waits for a manual "Permit")
  Invoke-RestMethod -Headers $ado -Method Patch -Uri "$org/PL400-ALM/_apis/pipelines/pipelinepermissions/endpoint/$($r.id)?api-version=7.1-preview.1" -ContentType 'application/json' -Body (@{ allPipelines = @{ authorized = $true } } | ConvertTo-Json) | Out-Null
}
$secret = $null
