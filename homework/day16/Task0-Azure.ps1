# Day 16 - Azure side of the Vendor Pricing API. Re-runnable. Names -> names.json. Secrets go to Key Vault only, never to the screen.
#  1. Flex Consumption Function App func-fmh-pricing-* (own FC1 plan; shares Day 13 storage + App Insights) with a system-assigned identity
#  2. Key Vault secret PricingApiKey (random) -> app setting VendorApiKey as a Key Vault REFERENCE
#  3. Entra app registrations: "FMH Vendor Pricing API" (the resource, scope user_impersonation)
#                              "FMH Vendor Pricing Connector" (the OAuth client the custom connector uses; its secret -> Key Vault)
#  4. Easy Auth (authsettingsV2) on the Function App: validate Entra tokens for the API, allow only the connector (+ test client)
$ErrorActionPreference = 'Stop'
$sub = 'f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4'; $rg = 'rg-fmh-dev'; $loc = 'eastus'
$base = "/subscriptions/$sub/resourceGroups/$rg/providers"
$tenant = (Get-AzContext).Tenant.Id
$d13 = Get-Content (Join-Path $PSScriptRoot '..\day-13\names.json') | ConvertFrom-Json
$kv = (Get-Content (Join-Path $PSScriptRoot '..\day-12\kv-name.txt') -Raw).Trim()
$namesFile = Join-Path $PSScriptRoot 'names.json'
$testClientId = 'fc9ee1a7-0ba6-4478-8438-0d3224783c1c'   # FMH-Dev app registration (Day 11 certificate) - used only to test Easy Auth from a script
if (Test-Path $namesFile) { $n = Get-Content $namesFile | ConvertFrom-Json }
else {
    $rand = -join ((48..57) + (97..122) | Get-Random -Count 5 | ForEach-Object { [char]$_ })
    $n = [pscustomobject]@{ func = "func-fmh-pricing-$rand"; plan = 'asp-fmh-pricing'; container = 'deploy-pricing'; keyVault = $kv }
    $n | ConvertTo-Json | Set-Content $namesFile
}
function Arm($method, $path, $body) {
    $r = if ($body) { Invoke-AzRestMethod -Method $method -Path $path -Payload ($body | ConvertTo-Json -Depth 15) } else { Invoke-AzRestMethod -Method $method -Path $path }
    if ($r.StatusCode -ge 300) { throw "$method $path -> $($r.StatusCode): $($r.Content)" }
    if ($r.Content) { $r.Content | ConvertFrom-Json } else { $null }
}
function Tok($resource) { $t = Get-AzAccessToken -ResourceUrl $resource; if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token } }
$gH = @{ Authorization = "Bearer $(Tok 'https://graph.microsoft.com')" }
$kvH = @{ Authorization = "Bearer $(Tok 'https://vault.azure.net')" }
function Graph($method, $path, $body) {
    $p = @{ Uri = "https://graph.microsoft.com/v1.0$path"; Method = $method; Headers = $gH }
    if ($body) { $p.Body = ($body | ConvertTo-Json -Depth 10); $p.ContentType = 'application/json' }
    Invoke-RestMethod @p
}
function NewSecretValue { $b = [byte[]]::new(32); [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
function KvSet($name, $value, $note) {
    Invoke-RestMethod "https://$kv.vault.azure.net/secrets/${name}?api-version=7.4" -Method Put -Headers $kvH -ContentType 'application/json' `
        -Body (@{ value = $value; contentType = $note } | ConvertTo-Json) | Out-Null
    "Key Vault secret '$name' written (value not shown)"
}
function KvExists($name) { try { Invoke-RestMethod "https://$kv.vault.azure.net/secrets/${name}?api-version=7.4" -Headers $kvH | Out-Null; $true } catch { $false } }

# ---------- 1. Function App ----------
Arm PUT "$base/Microsoft.Storage/storageAccounts/$($d13.storage)/blobServices/default/containers/$($n.container)?api-version=2023-05-01" @{ properties = @{} } | Out-Null
$stKey = (Arm POST "$base/Microsoft.Storage/storageAccounts/$($d13.storage)/listKeys?api-version=2023-05-01").keys[0].value
$stConn = "DefaultEndpointsProtocol=https;AccountName=$($d13.storage);AccountKey=$stKey;EndpointSuffix=core.windows.net"
$ai = Arm GET "$base/Microsoft.Insights/components/$($d13.insights)?api-version=2020-02-02"
Arm PUT "$base/Microsoft.Web/serverfarms/$($n.plan)?api-version=2024-04-01" @{
    location = $loc; kind = 'functionapp'; sku = @{ name = 'FC1'; tier = 'FlexConsumption' }; properties = @{ reserved = $true } } | Out-Null

if (-not (KvExists 'PricingApiKey')) { KvSet 'PricingApiKey' (NewSecretValue) 'Vendor Pricing API key (x-api-key) - Day 16' }
$site = Arm PUT "$base/Microsoft.Web/sites/$($n.func)?api-version=2024-04-01" @{
    location = $loc; kind = 'functionapp,linux'; identity = @{ type = 'SystemAssigned' }
    properties = @{
        serverFarmId = "$base/Microsoft.Web/serverfarms/$($n.plan)"; httpsOnly = $true
        siteConfig = @{ minTlsVersion = '1.2'; appSettings = @(
            @{ name = 'AzureWebJobsStorage'; value = $stConn },
            @{ name = 'DEPLOYMENT_STORAGE_CONNECTION_STRING'; value = $stConn },
            @{ name = 'APPLICATIONINSIGHTS_CONNECTION_STRING'; value = $ai.properties.ConnectionString },
            # Key Vault reference: the platform fetches the secret with the app's managed identity. The value never sits in config.
            @{ name = 'VendorApiKey'; value = "@Microsoft.KeyVault(SecretUri=https://$kv.vault.azure.net/secrets/PricingApiKey/)" }) }
        functionAppConfig = @{
            deployment = @{ storage = @{ type = 'blobContainer'; value = "https://$($d13.storage).blob.core.windows.net/$($n.container)"
                    authentication = @{ type = 'StorageAccountConnectionString'; storageAccountConnectionStringName = 'DEPLOYMENT_STORAGE_CONNECTION_STRING' } } }
            scaleAndConcurrency = @{ maximumInstanceCount = 40; instanceMemoryMB = 2048 }
            runtime = @{ name = 'dotnet-isolated'; version = '10.0' } } } }
"Function App $($n.func): https://$($site.properties.defaultHostName)"

# Managed identity may read secrets from the vault (vault uses access policies, not RBAC)
Arm PUT "$base/Microsoft.KeyVault/vaults/$kv/accessPolicies/add?api-version=2023-07-01" @{ properties = @{ accessPolicies = @(
            @{ tenantId = $tenant; objectId = $site.identity.principalId; permissions = @{ secrets = @('get') } }) } } | Out-Null
"Key Vault access policy: $($n.func) identity -> secrets/get"

# ---------- 3. App registrations ----------
function EnsureApp($name, $body) {
    $existing = (Graph GET "/applications?`$filter=displayName eq '$name'&`$select=id,appId,api,identifierUris").value
    $app = if ($existing) { $existing[0] } else { Graph POST '/applications' (@{ displayName = $name; signInAudience = 'AzureADMyOrg' } + $body) }
    if (-not (Graph GET "/servicePrincipals?`$filter=appId eq '$($app.appId)'&`$select=id").value) { Graph POST '/servicePrincipals' @{ appId = $app.appId } | Out-Null }
    $app
}
$scopeId = if ($n.PSObject.Properties['scopeId']) { $n.scopeId } else { [guid]::NewGuid().ToString() }
$api = EnsureApp 'FMH Vendor Pricing API' @{
    api = @{ requestedAccessTokenVersion = 2; oauth2PermissionScopes = @(@{
                id = $scopeId; value = 'user_impersonation'; type = 'User'; isEnabled = $true
                adminConsentDisplayName = 'Access the FMH Vendor Pricing API'; adminConsentDescription = 'Lets the app read part prices and vendors as the signed-in user.'
                userConsentDisplayName = 'Access the FMH Vendor Pricing API'; userConsentDescription = 'Read part prices and vendors as you.' }) } }
$found = ($api.api.oauth2PermissionScopes | Where-Object value -eq 'user_impersonation').id
if ($found) { $scopeId = $found }
Graph PATCH "/applications/$($api.id)" @{ identifierUris = @("api://$($api.appId)") } | Out-Null
"API app 'FMH Vendor Pricing API' appId=$($api.appId) identifierUri=api://$($api.appId) scope=user_impersonation"

$conn = EnsureApp 'FMH Vendor Pricing Connector' @{
    web = @{ redirectUris = @('https://global.consent.azure-apim.net/redirect') }
    requiredResourceAccess = @(@{ resourceAppId = $api.appId; resourceAccess = @(@{ id = $scopeId; type = 'Scope' }) }) }
"Connector app 'FMH Vendor Pricing Connector' appId=$($conn.appId)"

# Pre-authorize the connector on the API: users signing in through the connector aren't asked to consent to this scope.
Graph PATCH "/applications/$($api.id)" @{ api = @{ preAuthorizedApplications = @(@{ appId = $conn.appId; delegatedPermissionIds = @($scopeId) }) } } | Out-Null
"Pre-authorized the connector for user_impersonation"

if (-not (KvExists 'PricingConnectorClientSecret')) {
    $pw = Graph POST "/applications/$($conn.id)/addPassword" @{ passwordCredential = @{ displayName = 'custom connector (Day 16)'; endDateTime = (Get-Date).AddDays(90).ToUniversalTime().ToString('o') } }
    KvSet 'PricingConnectorClientSecret' $pw.secretText "Client secret of FMH Vendor Pricing Connector ($($conn.appId)), expires $($pw.endDateTime)"
    $pw = $null
}

# ---------- 4. Easy Auth ----------
Arm PUT "$base/Microsoft.Web/sites/$($n.func)/config/authsettingsV2?api-version=2024-04-01" @{ properties = @{
        platform = @{ enabled = $true; runtimeVersion = '~1' }
        # AllowAnonymous: Easy Auth validates any token it gets, but lets token-less calls reach the code,
        # so the API-key variant still works. CallerAuth in the code then rejects calls that have neither.
        globalValidation = @{ requireAuthentication = $false; unauthenticatedClientAction = 'AllowAnonymous' }
        identityProviders = @{ azureActiveDirectory = @{ enabled = $true
                registration = @{ openIdIssuer = "https://login.microsoftonline.com/$tenant/v2.0"; clientId = $api.appId }
                validation = @{ allowedAudiences = @("api://$($api.appId)", $api.appId)
                    defaultAuthorizationPolicy = @{ allowedApplications = @($conn.appId, $testClientId) } } } }
        login = @{ tokenStore = @{ enabled = $false } } } } | Out-Null
"Easy Auth on: issuer v2, audience api://$($api.appId), allowed client apps = connector + test client"

$n | Add-Member -Force host $site.properties.defaultHostName
$n | Add-Member -Force principalId $site.identity.principalId
$n | Add-Member -Force apiAppId $api.appId
$n | Add-Member -Force scopeId $scopeId
$n | Add-Member -Force connectorAppId $conn.appId
$n | Add-Member -Force tenantId $tenant
$n | ConvertTo-Json | Set-Content $namesFile
$n | Format-List
