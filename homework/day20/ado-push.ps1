# Day 20 - push local files under day-20\ado\ to the PL400-ALM repo (main) and register the FMH pipelines.
#   .\ado-push.ps1 -Message "..." [-Files fmh/pipelines/build.yml,...]   (default: every file under ado\)
#   .\ado-push.ps1 -RegisterPipelines
param([string]$Message = 'FMH: update pipeline files', [string[]]$Files, [switch]$RegisterPipelines)
$ErrorActionPreference = 'Stop'
$t = (Get-AzAccessToken -ResourceUrl '499b84ac-1321-427f-aa17-267ca6975798').Token; if ($t -is [securestring]) { $t = [System.Net.NetworkCredential]::new('', $t).Password }
$ado = @{ Authorization = "Bearer $t" }
$proj = 'https://dev.azure.com/cliffbradshaw/PL400-ALM'
$repo = "$proj/_apis/git/repositories/PL400-ALM"
$root = Join-Path $PSScriptRoot 'ado'

if ($RegisterPipelines) {
  $repoId = (Invoke-RestMethod -Headers $ado -Uri "$repo`?api-version=7.1").id
  $have = (Invoke-RestMethod -Headers $ado -Uri "$proj/_apis/pipelines?api-version=7.1").value
  foreach ($p in @(@{ name = 'FMH-build'; path = '/fmh/pipelines/build.yml' }, @{ name = 'FMH-release'; path = '/fmh/pipelines/release.yml' })) {
    $hit = $have | Where-Object name -eq $p.name
    if ($hit) { "$($p.name): exists id=$($hit.id)"; continue }
    $body = @{ name = $p.name; folder = '\FMH'; configuration = @{ type = 'yaml'; path = $p.path; repository = @{ id = $repoId; type = 'azureReposGit' } } } | ConvertTo-Json -Depth 5
    $r = Invoke-RestMethod -Headers $ado -Method Post -Uri "$proj/_apis/pipelines?api-version=7.1" -ContentType 'application/json' -Body $body
    "$($p.name): created id=$($r.id)"
  }
  return
}

if (-not $Files) { $Files = Get-ChildItem $root -Recurse -File | ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') } }
$head = (Invoke-RestMethod -Headers $ado -Uri "$repo/refs?filter=heads/main&api-version=7.1").value[0].objectId
$changes = foreach ($f in $Files) {
  $exists = $true
  try { Invoke-RestMethod -Headers $ado -Uri "$repo/items?path=/$f&api-version=7.1" | Out-Null } catch { $exists = $false }
  @{ changeType = $(if ($exists) { 'edit' } else { 'add' }); item = @{ path = "/$f" }
     newContent = @{ content = [IO.File]::ReadAllText((Join-Path $root $f)); contentType = 'rawtext' } }
}
$body = @{ refUpdates = @(@{ name = 'refs/heads/main'; oldObjectId = $head }); commits = @(@{ comment = $Message; changes = @($changes) }) } | ConvertTo-Json -Depth 8
$r = Invoke-RestMethod -Headers $ado -Method Post -Uri "$repo/pushes?api-version=7.1" -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($body))
"pushed $($Files.Count) file(s) -> commit $($r.commits[0].commitId.Substring(0,8))"
