# Day 16 - Task 4: environment variable fmh_VendorApiBaseUrl (Text) in the FacilitiesMaintenanceHub solution.
# Definition = the variable (moves with the solution). Value = this environment's setting (the Function host, no https://).
$ErrorActionPreference = 'Stop'
$n = Get-Content (Join-Path $PSScriptRoot 'names.json') | ConvertFrom-Json
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
$t = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$h = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0'; 'MSCRM.SolutionUniqueName' = 'FacilitiesMaintenanceHub'; Prefer = 'return=representation' }

$def = (Invoke-RestMethod "$api/environmentvariabledefinitions?`$select=environmentvariabledefinitionid&`$filter=schemaname eq 'fmh_VendorApiBaseUrl'" -Headers $h).value | Select-Object -First 1
if (-not $def) {
    $def = Invoke-RestMethod "$api/environmentvariabledefinitions" -Method Post -Headers $h -ContentType 'application/json; charset=utf-8' -Body (@{
        schemaname = 'fmh_VendorApiBaseUrl'; displayname = 'Vendor API base URL'; type = 100000000   # 100000000 = Text
        description = 'Host name of the Vendor Pricing API used by the FMH Vendor Pricing custom connectors (no https://, no path). Re-save the connectors after changing it.'
    } | ConvertTo-Json)
    "Created definition fmh_VendorApiBaseUrl ($($def.environmentvariabledefinitionid))"
} else { "Definition fmh_VendorApiBaseUrl exists" }

$val = (Invoke-RestMethod "$api/environmentvariablevalues?`$select=environmentvariablevalueid,value&`$filter=_environmentvariabledefinitionid_value eq $($def.environmentvariabledefinitionid)" -Headers $h).value | Select-Object -First 1
if ($val) {
    "Previous current value = '$($val.value)'"   # look before overwriting
    Invoke-RestMethod "$api/environmentvariablevalues($($val.environmentvariablevalueid))" -Method Patch -Headers $h -ContentType 'application/json' -Body (@{ value = $n.host } | ConvertTo-Json) | Out-Null
} else {
    Invoke-RestMethod "$api/environmentvariablevalues" -Method Post -Headers $h -ContentType 'application/json' -Body (@{
        schemaname = 'fmh_VendorApiBaseUrl_value'; value = $n.host
        'EnvironmentVariableDefinitionId@odata.bind' = "/environmentvariabledefinitions($($def.environmentvariabledefinitionid))" } | ConvertTo-Json) | Out-Null
}
"Current value = $($n.host)"
