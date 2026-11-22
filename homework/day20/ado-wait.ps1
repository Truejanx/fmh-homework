# Day 20 - wait for an Azure DevOps build to finish, then print each task's result and the log of any failed task.
param([Parameter(Mandatory)][int]$BuildId, [int]$TimeoutMin = 30)
$base = 'https://dev.azure.com/cliffbradshaw/PL400-ALM/_apis/build/builds'
function Get-Ado($uri) { $t = (Get-AzAccessToken -ResourceUrl '499b84ac-1321-427f-aa17-267ca6975798').Token; if ($t -is [securestring]) { $t = [System.Net.NetworkCredential]::new('', $t).Password }; Invoke-RestMethod -Headers @{ Authorization = "Bearer $t" } -Uri $uri }
$end = (Get-Date).AddMinutes($TimeoutMin)
do { $b = Get-Ado "$base/$BuildId`?api-version=7.1"; if ($b.status -eq 'completed') { break }; Start-Sleep 30 } while ((Get-Date) -lt $end)
"build $BuildId : status=$($b.status) result=$($b.result)"
$tl = Get-Ado "$base/$BuildId/timeline?api-version=7.1"
$tl.records | Where-Object type -eq 'Task' | Sort-Object order | ForEach-Object { "  [$($_.result)] $($_.name)" + $(if ($_.issues) { ' :: ' + (($_.issues | ForEach-Object message) -join ' | ') } else { '' }) }
foreach ($r in $tl.records | Where-Object { $_.type -eq 'Task' -and $_.result -eq 'failed' -and $_.log }) {
  "----- log: $($r.name)"; (Get-Ado $r.log.url) -split "`n" | Select-Object -Last 25
}
