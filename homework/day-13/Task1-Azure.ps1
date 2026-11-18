# Day 13 - Task 1 (Azure side): storage, Log Analytics + Application Insights, Flex Consumption Function App
# with a SYSTEM-ASSIGNED managed identity. Uses Invoke-AzRestMethod (ARM REST) - only Az.Accounts is needed.
# Re-runnable: PUTs are idempotent. Names are saved to names.json.
$ErrorActionPreference = 'Stop'
$sub = 'f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4'; $rg = 'rg-fmh-dev'; $loc = 'eastus'
$base = "/subscriptions/$sub/resourceGroups/$rg/providers"
$namesFile = Join-Path $PSScriptRoot 'names.json'
if (Test-Path $namesFile) { $n = Get-Content $namesFile | ConvertFrom-Json }
else {
    $rand = -join ((48..57) + (97..122) | Get-Random -Count 5 | ForEach-Object { [char]$_ })
    $n = [pscustomobject]@{ storage = "stfmhdev$rand"; workspace = 'log-fmh-dev'; insights = 'appi-fmh-dev'; plan = 'asp-fmh-flex'; func = "func-fmh-dev-$rand" }
    $n | ConvertTo-Json | Set-Content $namesFile
}
$n | Format-List

function Arm($method, $path, $body) {
    $r = if ($body) { Invoke-AzRestMethod -Method $method -Path $path -Payload ($body | ConvertTo-Json -Depth 12) } else { Invoke-AzRestMethod -Method $method -Path $path }
    if ($r.StatusCode -ge 300) { throw "$method $path -> $($r.StatusCode): $($r.Content)" }
    if ($r.Content) { $r.Content | ConvertFrom-Json } else { $null }
}
function WaitFor($path, [scriptblock]$ready, $what) {
    for ($i = 0; $i -lt 40; $i++) { $x = Arm GET $path; if (& $ready $x) { return $x }; Start-Sleep 5 }
    throw "$what did not become ready"
}

foreach ($p in 'Microsoft.Storage', 'Microsoft.Web', 'Microsoft.Insights', 'Microsoft.OperationalInsights') {
    Arm POST "/subscriptions/$sub/providers/$p/register?api-version=2021-04-01" | Out-Null
}
"Providers registered"

# Storage account (required by every Function App) + a container for Flex Consumption deployment packages
$stPath = "$base/Microsoft.Storage/storageAccounts/$($n.storage)?api-version=2023-05-01"
Arm PUT $stPath @{ location = $loc; sku = @{ name = 'Standard_LRS' }; kind = 'StorageV2'
    properties = @{ minimumTlsVersion = 'TLS1_2'; allowBlobPublicAccess = $false; supportsHttpsTrafficOnly = $true } } | Out-Null
WaitFor $stPath { param($x) $x.properties.provisioningState -eq 'Succeeded' } 'storage' | Out-Null
Arm PUT "$base/Microsoft.Storage/storageAccounts/$($n.storage)/blobServices/default/containers/deploy?api-version=2023-05-01" @{ properties = @{} } | Out-Null
$key = (Arm POST "$base/Microsoft.Storage/storageAccounts/$($n.storage)/listKeys?api-version=2023-05-01").keys[0].value
$stConn = "DefaultEndpointsProtocol=https;AccountName=$($n.storage);AccountKey=$key;EndpointSuffix=core.windows.net"
"Storage $($n.storage) ready (key not shown)"

# Log Analytics workspace (daily cap 0.1 GB so logging can never run up a bill) + workspace-based Application Insights
$ws = Arm PUT "$base/Microsoft.OperationalInsights/workspaces/$($n.workspace)?api-version=2022-10-01" @{
    location = $loc; properties = @{ sku = @{ name = 'PerGB2018' }; retentionInDays = 30; workspaceCapping = @{ dailyQuotaGb = 0.1 } } }
$wsPath = "$base/Microsoft.OperationalInsights/workspaces/$($n.workspace)?api-version=2022-10-01"
$ws = WaitFor $wsPath { param($x) $x.properties.provisioningState -eq 'Succeeded' } 'workspace'
$ai = Arm PUT "$base/Microsoft.Insights/components/$($n.insights)?api-version=2020-02-02" @{
    location = $loc; kind = 'web'; properties = @{ Application_Type = 'web'; WorkspaceResourceId = $ws.id } }
"App Insights $($n.insights) ready (workspace customerId $($ws.properties.customerId))"

# Flex Consumption plan + Function App (Linux, .NET 8 isolated) with a system-assigned identity
Arm PUT "$base/Microsoft.Web/serverfarms/$($n.plan)?api-version=2024-04-01" @{
    location = $loc; kind = 'functionapp'; sku = @{ name = 'FC1'; tier = 'FlexConsumption' }; properties = @{ reserved = $true } } | Out-Null
"Plan $($n.plan) (FC1 Flex Consumption) ready"

$site = Arm PUT "$base/Microsoft.Web/sites/$($n.func)?api-version=2024-04-01" @{
    location = $loc; kind = 'functionapp,linux'; identity = @{ type = 'SystemAssigned' }
    properties = @{
        serverFarmId = "$base/Microsoft.Web/serverfarms/$($n.plan)"; httpsOnly = $true
        siteConfig = @{ minTlsVersion = '1.2'; appSettings = @(
            @{ name = 'AzureWebJobsStorage'; value = $stConn },
            @{ name = 'DEPLOYMENT_STORAGE_CONNECTION_STRING'; value = $stConn },
            @{ name = 'APPLICATIONINSIGHTS_CONNECTION_STRING'; value = $ai.properties.ConnectionString },
            @{ name = 'DataverseUrl'; value = 'https://fmhdevcliff26.crm.dynamics.com' }) }
        functionAppConfig = @{
            deployment = @{ storage = @{ type = 'blobContainer'; value = "https://$($n.storage).blob.core.windows.net/deploy"
                    authentication = @{ type = 'StorageAccountConnectionString'; storageAccountConnectionStringName = 'DEPLOYMENT_STORAGE_CONNECTION_STRING' } } }
            scaleAndConcurrency = @{ maximumInstanceCount = 40; instanceMemoryMB = 2048 }
            runtime = @{ name = 'dotnet-isolated'; version = '10.0' } } } }
"Function App $($n.func) created: https://$($site.properties.defaultHostName)"
"System-assigned identity principalId (object ID): $($site.identity.principalId)"

# The identity's APPLICATION (client) ID is what Dataverse needs for the application user.
$g = Get-AzAccessToken -ResourceUrl 'https://graph.microsoft.com'
$gt = if ($g.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $g.Token).Password } else { $g.Token }
for ($i = 0; $i -lt 12; $i++) {
    try { $sp = Invoke-RestMethod "https://graph.microsoft.com/v1.0/servicePrincipals/$($site.identity.principalId)?`$select=appId,displayName" -Headers @{ Authorization = "Bearer $gt" }; break }
    catch { Start-Sleep 5 }
}
"Managed identity service principal: $($sp.displayName)  appId (Application ID): $($sp.appId)"
$n | Add-Member -Force principalId $site.identity.principalId
$n | Add-Member -Force appId $sp.appId
$n | Add-Member -Force workspaceCustomerId $ws.properties.customerId
$n | ConvertTo-Json | Set-Content $namesFile
