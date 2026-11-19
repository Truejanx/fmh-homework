# Day 15 - Task 3: Upsert over the Web API = PATCH to the alternate-key URL. Output -> task3-webapi.txt
#   PATCH fmh_parts(fmh_erppartnumber='P-10045')            -> create if missing, update if found
#   + If-None-Match: *                                       -> create ONLY (412 if the row exists)
#   + If-Match: *                                            -> update ONLY (404 if the row doesn't exist)
$ErrorActionPreference = 'Stop'
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
$t = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$base = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0'; Prefer = 'return=representation' }
$csv = Import-Csv (Join-Path $PSScriptRoot 'erp_parts.csv')
$log = [System.Collections.Generic.List[string]]::new()
function Log($s) { $log.Add($s); Write-Host $s }

function Upsert($key, $body, $extra = @{}) {
    $h = $base.Clone(); $extra.GetEnumerator() | ForEach-Object { $h[$_.Key] = $_.Value }
    $url = "$api/fmh_parts(fmh_erppartnumber='$key')?`$select=fmh_partid,fmh_name"
    try {
        $r = Invoke-WebRequest $url -Method Patch -Headers $h -Body ($body | ConvertTo-Json) -ContentType 'application/json; charset=utf-8' -UseBasicParsing
        $rec = $r.Content | ConvertFrom-Json
        $what = if ($r.StatusCode -eq 201) { 'CREATED' } else { 'UPDATED' }
        "{0} {1,-9} {2} {3,-7} id={4} name='{5}'" -f $r.StatusCode, $key, ($extra.Keys -join ''), $what, $rec.fmh_partid, $rec.fmh_name
    } catch {
        $code = [int]$_.Exception.Response.StatusCode
        $msg = (($_.ErrorDetails.Message | ConvertFrom-Json).error.message -split "`n")[0]
        "{0} {1,-9} {2} REFUSED  {3}" -f $code, $key, (($extra.GetEnumerator() | ForEach-Object { "$($_.Key): $($_.Value)" }) -join ''), $msg
    }
}

Log "== 10 upserts by alternate key (PATCH fmh_parts(fmh_erppartnumber='...'), Prefer: return=representation -> 201 created / 200 updated) =="
$rows = @($csv | Where-Object { $_.ErpPartNumber -in (10045..10053 | ForEach-Object { "P-$_" }) })
foreach ($r in $rows) { Log (Upsert $r.ErpPartNumber @{ fmh_name = "$($r.Name) (WebAPI)"; fmh_vendor = $r.Vendor; fmh_vendorsku = $r.VendorSku }) }
Log (Upsert 'P-20000' @{ fmh_name = 'Expansion Tank 2gal (WebAPI new)'; fmh_vendor = 'Grainger'; fmh_vendorsku = 'GRA-WEB001' })

Log ""
Log "== If-None-Match: * = create-only. P-10045 already exists, so Dataverse refuses instead of overwriting =="
Log (Upsert 'P-10045' @{ fmh_name = 'SHOULD NOT OVERWRITE' } @{ 'If-None-Match' = '*' })
Log "== Same header on a key that doesn't exist yet (observed: 404 - on a KEY url If-None-Match only guards, it doesn't create) =="
Log (Upsert 'P-20001' @{ fmh_name = 'Sump Pump Float (create-only)'; fmh_vendor = 'Ferguson'; fmh_vendorsku = 'FER-WEB001' } @{ 'If-None-Match' = '*' })
Log "== Create-only that works with a key: POST with the key column in the body; a duplicate is rejected =="
foreach ($try in 1, 2) {
    try {
        $r = Invoke-WebRequest "$api/fmh_parts?`$select=fmh_partid" -Method Post -Headers $base -UseBasicParsing -ContentType 'application/json; charset=utf-8' `
            -Body (@{ fmh_erppartnumber = 'P-20001'; fmh_name = 'Sump Pump Float (create-only)'; fmh_vendor = 'Ferguson'; fmh_vendorsku = 'FER-WEB001' } | ConvertTo-Json)
        Log ("{0} P-20001   POST try {1} CREATED id={2}" -f $r.StatusCode, $try, ($r.Content | ConvertFrom-Json).fmh_partid)
    } catch {
        $e = ($_.ErrorDetails.Message | ConvertFrom-Json).error
        Log ("{0} P-20001   POST try {1} REFUSED  {2} ({3})" -f [int]$_.Exception.Response.StatusCode, $try, ($e.message -split "`n")[0], $e.code)
    }
}
Log ""
Log "== Bonus: If-Match: * = update-only. P-29999 doesn't exist, so nothing is created =="
Log (Upsert 'P-29999' @{ fmh_name = 'SHOULD NOT CREATE' } @{ 'If-Match' = '*' })

$check = Invoke-RestMethod "$api/fmh_parts(fmh_erppartnumber='P-10045')?`$select=fmh_name" -Headers $base
Log ""
Log "Check: P-10045 name is still '$($check.fmh_name)' (the create-only call did not overwrite it)"
$log | Set-Content (Join-Path $PSScriptRoot 'task3-webapi.txt') -Encoding utf8
