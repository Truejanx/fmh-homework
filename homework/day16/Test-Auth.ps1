# Day 16 - Task 3: prove who gets in to the Vendor Pricing API. Output -> task3-auth-tests.txt (no secret is ever printed)
$ErrorActionPreference = 'Stop'
$n = Get-Content (Join-Path $PSScriptRoot 'names.json') | ConvertFrom-Json
$url = "https://$($n.host)/api"
function Tok($r) { $t = Get-AzAccessToken -ResourceUrl $r; if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token } }
$apiKey = (Invoke-RestMethod "https://$($n.keyVault).vault.azure.net/secrets/PricingApiKey?api-version=7.4" -Headers @{ Authorization = "Bearer $(Tok 'https://vault.azure.net')" }).value

# App-only Entra token for the API, as the FMH-Dev test client, signed with the Day 11 certificate (client assertion, no secret).
function CertToken($clientId, $thumb, $scope) {
    $cert = Get-Item "Cert:\CurrentUser\My\$thumb"
    $b64u = { param($bytes) [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
    $aud = "https://login.microsoftonline.com/$($n.tenantId)/oauth2/v2.0/token"; $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $hdr = @{ alg = 'RS256'; typ = 'JWT'; x5t = (& $b64u $cert.GetCertHash()) } | ConvertTo-Json -Compress
    $pl = @{ aud = $aud; iss = $clientId; sub = $clientId; jti = [guid]::NewGuid().ToString(); nbf = $now; exp = $now + 600 } | ConvertTo-Json -Compress
    $unsigned = (& $b64u ([Text.Encoding]::UTF8.GetBytes($hdr))) + '.' + (& $b64u ([Text.Encoding]::UTF8.GetBytes($pl)))
    $rsa = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($cert)
    $sig = $rsa.SignData([Text.Encoding]::UTF8.GetBytes($unsigned), [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    (Invoke-RestMethod $aud -Method Post -ContentType 'application/x-www-form-urlencoded' -Body @{
        client_id = $clientId; scope = $scope; grant_type = 'client_credentials'
        client_assertion_type = 'urn:ietf:params:oauth:client-assertion-type:jwt-bearer'; client_assertion = "$unsigned.$(& $b64u $sig)" }).access_token
}
function Claims($jwt) { $p = $jwt.Split('.')[1].Replace('-', '+').Replace('_', '/'); $p += '=' * ((4 - $p.Length % 4) % 4); [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p)) | ConvertFrom-Json }

function Try-Call($label, $path, $headers) {
    try {
        $r = Invoke-WebRequest "$url/$path" -Headers $headers -UseBasicParsing
        "{0,-58} {1}  {2}" -f $label, $r.StatusCode, ($r.Content -replace '\s+', ' ').Substring(0, [Math]::Min(150, $r.Content.Length))
    } catch {
        $code = [int]$_.Exception.Response.StatusCode
        "{0,-58} {1}  {2}" -f $label, $code, ($_.ErrorDetails.Message -replace '\s+', ' ')
    }
}

$entra = CertToken 'fc9ee1a7-0ba6-4478-8438-0d3224783c1c' '6F83302FAD9FE7E9FC8D659D8FD987E530A50831' "api://$($n.apiAppId)/.default"
$c = Claims $entra
$out = @("Vendor Pricing API: $url   (Easy Auth = AllowAnonymous + CallerAuth in code)", "",
    "Test token claims (no signature shown): aud=$($c.aud) iss=$($c.iss) azp=$($c.azp) ver=$($c.ver)", "")
$out += Try-Call '1. No credentials' 'prices/GRA-319131' @{}
$out += Try-Call '2. Forged X-MS-CLIENT-PRINCIPAL-ID header, no token' 'prices/GRA-319131' @{ 'X-MS-CLIENT-PRINCIPAL-ID' = 'attacker'; 'X-MS-CLIENT-PRINCIPAL-NAME' = 'attacker' }
$out += Try-Call '3. Wrong API key' 'prices/GRA-319131' @{ 'x-api-key' = 'not-the-key' }
$out += Try-Call '4. Correct API key (from Key Vault)' 'prices/GRA-319131' @{ 'x-api-key' = $apiKey }
$out += Try-Call '5. Entra token for the WRONG audience (Dataverse)' 'prices/GRA-319131' @{ Authorization = "Bearer $(Tok 'https://fmhdevcliff26.crm.dynamics.com')" }
$out += Try-Call '6. Entra token for api://<pricing API> (allowed client)' 'prices/GRA-319131' @{ Authorization = "Bearer $entra" }
$out += Try-Call '7. Same token, v2 route' 'v2/prices/GRA-319131?vendorId=V03' @{ Authorization = "Bearer $entra" }
$out += Try-Call '8. swagger.json (anonymous, real host substituted)' 'swagger.json' @{}
$apiKey = $null; $entra = $null
$out | Set-Content (Join-Path $PSScriptRoot 'task3-auth-tests.txt') -Encoding utf8
$out
