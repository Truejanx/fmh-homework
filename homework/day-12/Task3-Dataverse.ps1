# Day 12 - Task 3 (Dataverse side): plug-in type, custom API to trigger it, managedidentity record, link to the assembly.
# Runs as you (Az PowerShell, delegated). Safe to re-run: it reuses what already exists.
$ErrorActionPreference = 'Stop'
$org        = 'https://fmhdevcliff26.crm.dynamics.com'
$api        = "$org/api/data/v9.2"
$assemblyId = 'd4b5a799-5869-4beb-bc7c-4fe564be044f'      # FMH.Plugins
$miClientId = '9f9bbdad-2afa-4547-bd27-98a867b39c05'      # id-fmh-plugins (user-assigned managed identity) - client ID
$tenantId   = 'adbe50e1-0aa3-42fe-94e0-7053a07c06bf'
$solution   = 'FacilitiesMaintenanceHub'

$t   = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$h   = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0'; 'Content-Type' = 'application/json; charset=utf-8'
          'MSCRM.SolutionUniqueName' = $solution; Prefer = 'return=representation' }
function Get1($path) { (Invoke-RestMethod "$api/$path" -Headers $h).value | Select-Object -First 1 }

# 1. Plug-in type for the new class
$pt = Get1 "plugintypes?`$select=plugintypeid,typename&`$filter=typename eq 'FMH.Plugins.GetVendorKey'"
if (-not $pt) {
    $pt = Invoke-RestMethod "$api/plugintypes" -Method Post -Headers $h -Body (@{
        typename = 'FMH.Plugins.GetVendorKey'; name = 'FMH.Plugins.GetVendorKey'; friendlyname = 'GetVendorKey'
        'pluginassemblyid@odata.bind' = "/pluginassemblies($assemblyId)" } | ConvertTo-Json)
    "Plug-in type created: $($pt.plugintypeid)"
} else { "Plug-in type exists: $($pt.plugintypeid)" }

# 2. Custom API fmh_TestVendorKey (unbound action) + 4 response properties
$ca = Get1 "customapis?`$select=customapiid&`$filter=uniquename eq 'fmh_TestVendorKey'"
if (-not $ca) {
    $resp = { param($n, $type, $desc) @{ uniquename = $n; name = $n; displayname = $n; description = $desc; type = $type } }
    $ca = Invoke-RestMethod "$api/customapis" -Method Post -Headers $h -Body (@{
        uniquename = 'fmh_TestVendorKey'; name = 'fmh_TestVendorKey'; displayname = 'Test Vendor Key'
        description = 'Day 12: reads the vendor API key from Key Vault via Power Platform managed identity. Never returns the key.'
        bindingtype = 0; isfunction = $false; isprivate = $false; allowedcustomprocessingsteptype = 0
        'PluginTypeId@odata.bind' = "/plugintypes($($pt.plugintypeid))"
        CustomAPIResponseProperties = @(
            (& $resp 'KeyFound'   0  'True when the secret was read'),
            (& $resp 'KeyLength'  7  'Length of the secret'),
            (& $resp 'KeyPreview' 10 'Masked preview, e.g. FMH-*****xy'),
            (& $resp 'Message'    10 'What happened')) } | ConvertTo-Json -Depth 5)
    "Custom API created: $($ca.customapiid)"
} else { "Custom API exists: $($ca.customapiid)" }

# 3. managedidentity record (version 2) - points at the user-assigned managed identity's client ID
$mi = Get1 "managedidentities?`$select=managedidentityid,applicationid,version&`$filter=applicationid eq $miClientId"
if (-not $mi) {
    $mi = Invoke-RestMethod "$api/managedidentities" -Method Post -Headers $h -Body (@{
        applicationid = $miClientId; managedidentityid = [guid]::NewGuid().ToString(); credentialsource = 2; subjectscope = 1
        tenantid = $tenantId; version = 2; name = 'id-fmh-plugins' } | ConvertTo-Json)
    "managedidentity created: $($mi.managedidentityid)"
} else { "managedidentity exists: $($mi.managedidentityid) (version $($mi.version))" }

# 4. Link the plug-in assembly to it
$h2 = $h.Clone(); $h2.Remove('Prefer')
Invoke-RestMethod "$api/pluginassemblies($assemblyId)" -Method Patch -Headers $h2 -Body (@{
    'managedidentityid@odata.bind' = "/managedidentities($($mi.managedidentityid))" } | ConvertTo-Json) | Out-Null
$a = Invoke-RestMethod "$api/pluginassemblies($assemblyId)?`$select=name,_managedidentityid_value" -Headers $h
"Assembly $($a.name) -> managed identity $($a._managedidentityid_value)"
