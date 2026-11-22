# Day 20 helper: Dataverse Web API call as the signed-in user (Az token). Usage:
#   . .\dv.ps1 ; Invoke-Dv -Org host -Path 'deploymentpipelines?$select=name'           (GET)
#   Invoke-Dv -Org host -Method Post -Path 'deploymentpipelines' -Body @{ name = 'x' }   (returns the created id)
$script:DvOrgs = @{
  dev   = 'https://fmhdevcliff26.crm.dynamics.com'
  test  = 'https://org662c751b.crm.dynamics.com'
  prod  = 'https://fmhprodcliff26.crm.dynamics.com'
  host  = 'https://fmhpipelinescliff26.crm.dynamics.com'
}
function Invoke-Dv {
  param([Parameter(Mandatory)][string]$Org, [Parameter(Mandatory)][string]$Path, [string]$Method = 'Get', $Body)
  $ErrorActionPreference = 'Stop'
  $base = $script:DvOrgs[$Org]; if (-not $base) { $base = $Org }
  $tok = (Get-AzAccessToken -ResourceUrl $base).Token
  if ($tok -is [securestring]) { $tok = [System.Net.NetworkCredential]::new('', $tok).Password }
  $hdr = @{ Authorization = "Bearer $tok"; 'OData-Version' = '4.0'; 'OData-MaxVersion' = '4.0'; Accept = 'application/json' }
  $uri = "$base/api/data/v9.2/$Path"
  if ($Method -eq 'Get') { return Invoke-RestMethod -Headers $hdr -Uri $uri }
  if ($null -eq $Body) { Invoke-RestMethod -Headers $hdr -Method $Method -Uri $uri | Out-Null; return }
  $json = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 10 }
  $resp = Invoke-WebRequest -UseBasicParsing -Headers $hdr -Method $Method -Uri $uri -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($json))
  $id = $resp.Headers['OData-EntityId']
  if ($id -match '\(([0-9a-f-]{36})\)') { return $Matches[1] }
  if ($resp.Content) { return $resp.Content | ConvertFrom-Json }
}
