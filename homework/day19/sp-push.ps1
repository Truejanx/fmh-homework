# Day 19 Task 7 - push the code app as the service principal (no user sign-in). The secret is read from Key Vault into
# this process's environment only and is never printed.  Usage: .\sp-push.ps1 [-Share]   (-Share: share the app with the SP first)
param([switch]$Share)
$sp = Get-Content (Join-Path $PSScriptRoot 'sp.json') | ConvertFrom-Json
$t = (Get-AzAccessToken -ResourceUrl 'https://vault.azure.net').Token; if ($t -is [securestring]) { $t = [System.Net.NetworkCredential]::new('', $t).Password }
$secret = (Invoke-RestMethod -Headers @{ Authorization = "Bearer $t" } -Uri 'https://kv-fmh-dev-3dba0.vault.azure.net/secrets/CodeAppDeployerSecret?api-version=7.4').value

Set-Location 'C:\Users\mainm\homework\day-18\fmh-technician'
if ($Share) {
  # as the USER (normal auth): give the SP's enterprise-app object ID edit access to the app
  npx pa app share --non-interactive --principal $sp.spObjectId --access edit 2>&1 | ForEach-Object { "$_" }
}
try {
  $env:PA_CLI_USE_SP_AUTH = 'true'
  $env:PA_CLI_SP_CLIENT_ID = $sp.appId
  $env:PA_CLI_SP_TENANT_ID = 'adbe50e1-0aa3-42fe-94e0-7053a07c06bf'
  $env:PA_CLI_SP_CLIENT_SECRET = $secret
  npx pa app push --non-interactive --solution-id b10d6f3f-2ed3-f111-a059-6045bd07a47f 2>&1 |
    ForEach-Object { ("$_" -replace [regex]::Escape($secret), '***') -replace '&hint=.*', '' }
} finally {
  Remove-Item Env:PA_CLI_USE_SP_AUTH, Env:PA_CLI_SP_CLIENT_ID, Env:PA_CLI_SP_TENANT_ID, Env:PA_CLI_SP_CLIENT_SECRET -ErrorAction SilentlyContinue
  $secret = $null
}
