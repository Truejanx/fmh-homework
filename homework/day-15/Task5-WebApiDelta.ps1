# Day 15 - Task 5: change tracking over the Web API.
#   First run (no delta-link.txt): GET with  Prefer: odata.track-changes  -> all rows + @odata.deltaLink (contains $deltatoken)
#   Later runs: GET the saved deltaLink -> only rows changed since, plus $deletedEntity entries for deletes
# Output -> task5-initial.txt / task5-delta.txt ; the link is persisted in delta-link.txt
$ErrorActionPreference = 'Stop'
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
$t = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$h = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0'; Prefer = 'odata.track-changes' }
$linkFile = Join-Path $PSScriptRoot 'delta-link.txt'
$initial = -not (Test-Path $linkFile)
$url = if ($initial) { "$api/fmh_parts?`$select=fmh_erppartnumber,fmh_name,fmh_vendor,fmh_vendorsku" } else { (Get-Content $linkFile -Raw).Trim() }
$out = @("GET $url", "Prefer: odata.track-changes", "")

$items = @()
do {
    $page = Invoke-RestMethod $url -Headers $h
    $items += $page.value
    $url = $page.'@odata.nextLink'          # a big initial sync is paged; the deltaLink comes on the LAST page
} while ($url)
$delta = $page.'@odata.deltaLink'

$deleted = @($items | Where-Object { $_.'@odata.context' -like '*$deletedEntity' })
$changed = @($items | Where-Object { $_.'@odata.context' -notlike '*$deletedEntity' })
if ($initial) {
    $out += "Initial sync: $($changed.Count) rows returned (not listed). This is the baseline."
} else {
    $changed | ForEach-Object { $out += "  new/updated  {0,-9} name='{1}' id={2}" -f $_.fmh_erppartnumber, $_.fmh_name, $_.fmh_partid }
    $deleted | ForEach-Object { $out += "  `$deletedEntity id={0} reason={1}" -f $_.id, $_.reason }
}
$out += "", "Result: $($changed.Count) new/updated, $($deleted.Count) deleted"
$out += "@odata.deltaLink saved to delta-link.txt -> `$deltatoken=" + ([regex]::Match($delta, '\$deltatoken=([^&]+)').Groups[1].Value)
Set-Content $linkFile $delta -Encoding utf8
$out | Set-Content (Join-Path $PSScriptRoot $(if ($initial) { 'task5-initial.txt' } else { 'task5-delta.txt' })) -Encoding utf8
$out
