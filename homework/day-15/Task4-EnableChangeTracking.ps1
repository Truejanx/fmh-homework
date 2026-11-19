# Day 15 - Task 4 setup: turn on change tracking for Part (same as the "Track changes" box in the table's Advanced options).
# Web API: GET the full EntityMetadata, flip ChangeTrackingEnabled, PUT it back (MergeLabels keeps other languages), publish.
$ErrorActionPreference = 'Stop'
$org = 'https://fmhdevcliff26.crm.dynamics.com'; $api = "$org/api/data/v9.2"
$t = Get-AzAccessToken -ResourceUrl $org
$tok = if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
$h = @{ Authorization = "Bearer $tok"; Accept = 'application/json'; 'OData-Version' = '4.0'; 'MSCRM.SolutionUniqueName' = 'FacilitiesMaintenanceHub'; 'MSCRM.MergeLabels' = 'true' }

$e = (Invoke-WebRequest "$api/EntityDefinitions(LogicalName='fmh_part')" -Headers $h -UseBasicParsing).Content | ConvertFrom-Json
"Before: ChangeTrackingEnabled=$($e.ChangeTrackingEnabled)"
$e.ChangeTrackingEnabled = $true
$body = $e | Select-Object * -ExcludeProperty '@odata.context' | ConvertTo-Json -Depth 20
Invoke-RestMethod "$api/EntityDefinitions($($e.MetadataId))" -Method Put -Headers $h -Body $body -ContentType 'application/json; charset=utf-8' | Out-Null
Invoke-RestMethod "$api/PublishXml" -Method Post -Headers $h -ContentType 'application/json' `
    -Body (@{ ParameterXml = '<importexportxml><entities><entity>fmh_part</entity></entities></importexportxml>' } | ConvertTo-Json) | Out-Null
"After:  ChangeTrackingEnabled=" + (Invoke-RestMethod "$api/EntityDefinitions(LogicalName='fmh_part')?`$select=ChangeTrackingEnabled" -Headers $h).ChangeTrackingEnabled
