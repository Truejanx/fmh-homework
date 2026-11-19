# Day 15 - Task 1: alternate keys on Part, then wait until the index job makes them Active. Output -> task1-keys.txt
$ErrorActionPreference = 'Stop'
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
$t = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$h = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0'; 'MSCRM.SolutionUniqueName' = 'FacilitiesMaintenanceHub' }
$log = [System.Collections.Generic.List[string]]::new()
function Log($s) { $line = "[{0:HH:mm:ss}] {1}" -f (Get-Date), $s; $log.Add($line); Write-Host $line }
function Label($text) { @{ LocalizedLabels = @(@{ Label = $text; LanguageCode = 1033 }) } }

$keys = @(
    @{ SchemaName = 'fmh_ErpPartNumberKey'; DisplayName = (Label 'ERP Part Number'); KeyAttributes = @('fmh_erppartnumber') },
    @{ SchemaName = 'fmh_VendorSkuKey';     DisplayName = (Label 'Vendor + Vendor SKU'); KeyAttributes = @('fmh_vendor', 'fmh_vendorsku') }
)
$existing = (Invoke-RestMethod "$api/EntityDefinitions(LogicalName='fmh_part')/Keys?`$select=SchemaName" -Headers $h).value.SchemaName
foreach ($k in $keys) {
    if ($existing -contains $k.SchemaName) { Log "$($k.SchemaName) already exists"; continue }
    Invoke-RestMethod "$api/EntityDefinitions(LogicalName='fmh_part')/Keys" -Method Post -Headers $h -ContentType 'application/json' `
        -Body (@{ '@odata.type' = 'Microsoft.Dynamics.CRM.EntityKeyMetadata' } + $k | ConvertTo-Json -Depth 6) | Out-Null
    Log "Created key $($k.SchemaName) on [$($k.KeyAttributes -join ' + ')] -> Dataverse queues a system job to build the unique index"
}

# Poll EntityKeyIndexStatus: Pending -> InProgress -> Active (or Failed if existing rows hold duplicates)
$deadline = (Get-Date).AddMinutes(15)
do {
    $state = (Invoke-RestMethod "$api/EntityDefinitions(LogicalName='fmh_part')/Keys?`$select=SchemaName,KeyAttributes,EntityKeyIndexStatus,AsyncJob" -Headers $h).value
    Log (($state | ForEach-Object { "$($_.SchemaName)=$($_.EntityKeyIndexStatus)" }) -join '  ')
    if (@($state | Where-Object { $_.EntityKeyIndexStatus -notin 'Active', 'Failed' }).Count -eq 0) { break }
    Start-Sleep 15
} while ((Get-Date) -lt $deadline)
$hf = $h + @{ Prefer = 'odata.include-annotations="OData.Community.Display.V1.FormattedValue"' }
foreach ($s in $state) {
    $job = if ($s.AsyncJob.Id) { Invoke-RestMethod "$api/asyncoperations($($s.AsyncJob.Id))?`$select=name,statuscode,completedon" -Headers $hf }
    Log "FINAL $($s.SchemaName) [$($s.KeyAttributes -join ', ')] status=$($s.EntityKeyIndexStatus) | $(if ($job) { "system job '$($job.name)' = $($job.'statuscode@OData.Community.Display.V1.FormattedValue')" } else { 'index job finished (AsyncJob is cleared once the key is Active)' })"
}
$log | Set-Content (Join-Path $PSScriptRoot 'task1-keys.txt') -Encoding utf8
