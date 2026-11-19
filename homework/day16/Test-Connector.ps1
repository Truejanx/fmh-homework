# Day 16 - call the custom connector through the Power Platform connector runtime (APIM), like a flow or app does.
# Uses the API-key variant (its connection can be created by script). Same policies + script as the OAuth connector.
# Output -> task5-6-connector-test.txt. The API key is read from Key Vault and never printed.
param([string]$ConnectorName = 'new_fmh-20vendor-20pricing-20-2D-20api-20key')
$ErrorActionPreference = 'Stop'
$n = Get-Content (Join-Path $PSScriptRoot 'names.json') | ConvertFrom-Json
$envId = 'ba0894ab-0a84-ecb0-8cfc-5ade5bec6914'
function Tok($r) { $t = Get-AzAccessToken -ResourceUrl $r; if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token } }
$org = 'https://fmhdevcliff26.crm.dynamics.com'
$internal = (Invoke-RestMethod "$org/api/data/v9.2/connectors?`$select=connectorinternalid&`$filter=name eq '$ConnectorName'" -Headers @{ Authorization = "Bearer $(Tok $org)"; Accept = 'application/json' }).value[0].connectorinternalid
$paH = @{ Authorization = "Bearer $(Tok 'https://service.powerapps.com/')" }
$q = "api-version=2016-11-01&`$filter=environment eq '$envId'"
$apiBase = "https://api.powerapps.com/providers/Microsoft.PowerApps/apis/$internal"

# Reuse a connection if this script made one before, else create it
$conns = (Invoke-RestMethod "$apiBase/connections?$q" -Headers $paH).value
$conn = $conns | Where-Object { $_.properties.displayName -eq 'Day16 script test' } | Select-Object -First 1
if (-not $conn) {
    $key = (Invoke-RestMethod "https://$($n.keyVault).vault.azure.net/secrets/PricingApiKey?api-version=7.4" -Headers @{ Authorization = "Bearer $(Tok 'https://vault.azure.net')" }).value
    $id = [guid]::NewGuid().ToString('N')
    $conn = Invoke-RestMethod "$apiBase/connections/${id}?$q" -Method Put -Headers $paH -ContentType 'application/json' -Body (@{ properties = @{
                displayName = 'Day16 script test'; environment = @{ id = "/providers/Microsoft.PowerApps/environments/$envId"; name = $envId }
                connectionParameters = @{ api_key = $key } } } | ConvertTo-Json -Depth 5)
    $key = $null
}
# Runtime URL = the connector's runtimeUrl (APIM in front of our API) + /{connection name}
$apiInfo = Invoke-RestMethod "${apiBase}?$q" -Headers $paH
$runtime = "$($apiInfo.properties.runtimeUrls[0])/$($conn.name)"
$hubH = @{ Authorization = "Bearer $(Tok 'https://apihub.azure.com')" }
$out = @("Connector $ConnectorName -> connection '$($conn.properties.displayName)' status=$($conn.properties.statuses[0].status)", "Runtime URL: $runtime", "")

function Call($label, $path) {
    try { $r = Invoke-WebRequest "$runtime$path" -Headers $hubH -UseBasicParsing; "== $label  GET {runtime}$path -> $($r.StatusCode)"; $r.Content }
    catch { "== $label  GET {runtime}$path -> $([int]$_.Exception.Response.StatusCode) $($_.ErrorDetails.Message)" }
}
$out += Call 'GetPartPrice (policies + script)' '/prices/GRA-319131'
$out += Call 'GetPartPrice with vendorId from the dynamic list' '/prices/FER-350557?vendorId=V03'
$out += Call 'ListVendors (script passes it through unchanged)' '/vendors'
$out | Set-Content (Join-Path $PSScriptRoot 'task5-6-connector-test.txt') -Encoding utf8
$out
