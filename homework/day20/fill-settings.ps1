# Day 20 Task 4 - fill fmh/settings/prod.deploymentsettings.json with FMH-Prod values:
#  * environment variable values (the secret type holds only a Key Vault *reference*, never the secret)
#  * ConnectionId for every connection reference = a connection that exists in FMH-Prod for that connector
#  * custom connector ConnectorId rewritten to FMH-Prod's own internal id (the suffix is per environment)
$ErrorActionPreference = 'Stop'
$file = Join-Path $PSScriptRoot 'ado\fmh\settings\prod.deploymentsettings.json'
$prodEnv = '815a5b03-6aca-ef84-b566-e9975ec6e211'
$s = Get-Content $file -Raw | ConvertFrom-Json

$values = @{
  fmh_FeatureFlags     = '{"agent":true}'
  fmh_SlaHoursP1       = '4'
  fmh_VendorApiBaseUrl = 'func-fmh-pricing-ljf6u.azurewebsites.net'
  fmh_VendorAPIKey     = '/subscriptions/f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4/resourceGroups/rg-fmh/providers/Microsoft.KeyVault/vaults/kv-fmh-cliff26/secrets/vendor-api-key'
}
foreach ($v in $s.EnvironmentVariables) { if ($values[$v.SchemaName]) { $v.Value = $values[$v.SchemaName] } }

$t = (Get-AzAccessToken -ResourceUrl 'https://service.powerapps.com/').Token; if ($t -is [securestring]) { $t = [System.Net.NetworkCredential]::new('', $t).Password }
$pa = @{ Authorization = "Bearer $t" }
$conns = (Invoke-RestMethod -Headers $pa -Uri "https://api.powerapps.com/providers/Microsoft.PowerApps/connections?api-version=2016-11-01&`$filter=environment eq '$prodEnv'").value |
  Where-Object { ($_.properties.statuses | ForEach-Object status) -notcontains 'Error' }
# FMH-Prod's own custom connector ids (exist only after the solution has been imported once)
$apis = (Invoke-RestMethod -Headers $pa -Uri "https://api.powerapps.com/providers/Microsoft.PowerApps/apis?api-version=2016-11-01&`$filter=environment eq '$prodEnv'").value |
  Where-Object { $_.properties.isCustomApi }

foreach ($c in $s.ConnectionReferences) {
  $api = $c.ConnectorId.Split('/')[-1]
  if ($api -like 'shared_new-5ffmh-*') {
    $stem = $api -replace '-[0-9a-f]{18}$', ''          # strip the Dev suffix
    $prodApi = $apis | Where-Object { $_.name -like "$stem-*" -and $_.name -notlike "$stem-20apikey-*" } | Select-Object -First 1
    if ($prodApi) { $api = $prodApi.name; $c.ConnectorId = "/providers/Microsoft.PowerApps/apis/$api" }
  }
  $hit = $conns | Where-Object { $_.properties.apiId -like "*/apis/$api" } | Select-Object -First 1
  $c.ConnectionId = if ($hit) { $hit.name } else { '' }
  '{0,-70} {1}' -f $c.LogicalName.Substring(0, [Math]::Min(70, $c.LogicalName.Length)), $(if ($hit) { $hit.name } else { 'MISSING - create a connection in FMH-Prod' })
}
$s | ConvertTo-Json -Depth 10 | Set-Content -Encoding utf8 $file
"saved $file"
