# Day 16 - create (or update) both custom connectors in the FacilitiesMaintenanceHub solution with pac.
#   connector\         FMH Vendor Pricing           OAuth 2.0 (Microsoft Entra ID)   <- the one we keep
#   connector-apikey\  FMH Vendor Pricing ApiKey     API key in header x-api-key     <- comparison; generated from connector\
# Same policies and the same script.csx in both, so the only difference is authentication.
$ErrorActionPreference = 'Stop'
$env = 'https://fmhdevcliff26.crm.dynamics.com/'
$root = $PSScriptRoot; $main = Join-Path $root 'connector'; $alt = Join-Path $root 'connector-apikey'
New-Item -ItemType Directory -Force $alt | Out-Null

# --- generate the API-key variant ---
$def = Get-Content "$main\apiDefinition.swagger.json" -Raw | ConvertFrom-Json
$def.info.title = 'FMH Vendor Pricing ApiKey'
$def.securityDefinitions = [pscustomobject]@{ API_Key = [pscustomobject]@{ type = 'apiKey'; in = 'header'; name = 'x-api-key' } }
$def.security = @([pscustomobject]@{ API_Key = @() })
$def | ConvertTo-Json -Depth 30 | Set-Content "$alt\apiDefinition.swagger.json" -Encoding utf8
$props = Get-Content "$main\apiProperties.json" -Raw | ConvertFrom-Json
$props.properties.connectionParameters = [pscustomobject]@{ api_key = [pscustomobject]@{
        type = 'securestring'
        uiDefinition = [pscustomobject]@{ displayName = 'API key'; description = 'The Vendor Pricing API key (Key Vault secret PricingApiKey)'; tooltip = 'Sent as the x-api-key header'
            constraints = [pscustomobject]@{ tabIndex = 2; clearText = $false; required = 'true' } } } }
$props | ConvertTo-Json -Depth 30 | Set-Content "$alt\apiProperties.json" -Encoding utf8
Copy-Item "$main\script.csx" "$alt\script.csx" -Force

# --- create or update (settings.json remembers the connector ID after the first create) ---
foreach ($dir in $main, $alt) {
    $settings = Join-Path $dir 'settings.json'
    $s = if (Test-Path $settings) { Get-Content $settings | ConvertFrom-Json } else { $null }
    $pacArgs = @('--environment', $env, '--api-definition-file', "$dir\apiDefinition.swagger.json", '--api-properties-file', "$dir\apiProperties.json", '--script-file', "$dir\script.csx")
    if ($s.connectorId) {
        Write-Host "Updating $dir ($($s.connectorId))"
        pac connector update @pacArgs --connector-id $s.connectorId 2>&1 | Select-Object -Last 3
    } else {
        Write-Host "Creating $dir"
        $out = pac connector create @pacArgs --solution-unique-name FacilitiesMaintenanceHub 2>&1
        $out | Select-Object -Last 4
        $id = ([regex]::Match(($out -join "`n"), '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}')).Value
        if ($id) { @{ connectorId = $id; environment = $env } | ConvertTo-Json | Set-Content $settings }
    }
}
