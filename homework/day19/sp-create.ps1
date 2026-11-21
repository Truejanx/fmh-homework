# Day 19 Task 7 - app registration "FMH Code App Deployer" + service principal + 7-day secret (stored in Key Vault, never printed).
$ErrorActionPreference = 'Stop'
function Get-Tok($res) { $t = (Get-AzAccessToken -ResourceUrl $res).Token; if ($t -is [securestring]) { $t = [System.Net.NetworkCredential]::new('', $t).Password }; @{ Authorization = "Bearer $t" } }
$g = Get-Tok 'https://graph.microsoft.com'
$name = 'FMH Code App Deployer'

$app = (Invoke-RestMethod -Headers $g -Uri "https://graph.microsoft.com/v1.0/applications?`$filter=displayName eq '$name'").value | Select-Object -First 1
if (-not $app) {
  $app = Invoke-RestMethod -Headers $g -Method Post -Uri 'https://graph.microsoft.com/v1.0/applications' -ContentType 'application/json' `
    -Body (@{ displayName = $name; signInAudience = 'AzureADMyOrg' } | ConvertTo-Json)
}
$sp = (Invoke-RestMethod -Headers $g -Uri "https://graph.microsoft.com/v1.0/servicePrincipals?`$filter=appId eq '$($app.appId)'").value | Select-Object -First 1
if (-not $sp) {
  $sp = Invoke-RestMethod -Headers $g -Method Post -Uri 'https://graph.microsoft.com/v1.0/servicePrincipals' -ContentType 'application/json' -Body (@{ appId = $app.appId } | ConvertTo-Json)
}

$end = (Get-Date).ToUniversalTime().AddDays(7)
$pwd = Invoke-RestMethod -Headers $g -Method Post -Uri "https://graph.microsoft.com/v1.0/applications/$($app.id)/addPassword" -ContentType 'application/json' `
  -Body (@{ passwordCredential = @{ displayName = 'day19-push'; endDateTime = $end.ToString('o') } } | ConvertTo-Json)

$kv = Get-Tok 'https://vault.azure.net'
$exp = [int][double]::Parse((Get-Date $end -UFormat %s))
Invoke-RestMethod -Headers $kv -Method Put -Uri 'https://kv-fmh-dev-3dba0.vault.azure.net/secrets/CodeAppDeployerSecret?api-version=7.4' -ContentType 'application/json' `
  -Body (@{ value = $pwd.secretText; attributes = @{ exp = $exp } } | ConvertTo-Json) | Out-Null
$pwd = $null

$o = [pscustomobject]@{ appId = $app.appId; appObjectId = $app.id; spObjectId = $sp.id; secret = "kv-fmh-dev-3dba0/CodeAppDeployerSecret (expires $($end.ToString('yyyy-MM-dd')))" }
$o | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $PSScriptRoot 'sp.json')
$o
