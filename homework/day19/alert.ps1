# Day 19 Task 6 - action group (email) + log search alert "Failed requests - P1 Notifier" on appi-fmh-dev.
# Cost: action group email = free; log alert at 15-min frequency ~ $0.50/month, prorated -> delete with -Remove after the screenshot.
#   .\alert.ps1 -Email <address>     create / update
#   .\alert.ps1 -Remove              delete both
param([string]$Email, [switch]$Remove)
$ErrorActionPreference = 'Stop'
$sub = 'f4ca9ab3-4d4e-41e0-bd45-75e6ac074cb4'; $rg = 'rg-fmh-dev'
$base = "/subscriptions/$sub/resourceGroups/$rg/providers"
$agPath = "$base/Microsoft.Insights/actionGroups/ag-fmh-dev-email?api-version=2023-01-01"
$rulePath = "$base/Microsoft.Insights/scheduledQueryRules/fmh-failed-requests-p1-notifier?api-version=2023-03-15-preview"
$appi = "$base/Microsoft.Insights/components/appi-fmh-dev"

if ($Remove) {
  foreach ($p in $rulePath, $agPath) { $r = Invoke-AzRestMethod -Method DELETE -Path $p; "DELETE $($p.Split('/')[-1].Split('?')[0]) -> $($r.StatusCode)" }
  return
}
if (-not $Email) { throw 'Pass -Email' }

# 1. action group (short name max 12 chars)
$ag = @{ location = 'Global'; properties = @{ groupShortName = 'FMHDevMail'; enabled = $true
  emailReceivers = @(@{ name = 'Owner email'; emailAddress = $Email; useCommonAlertSchema = $true }) } } | ConvertTo-Json -Depth 6
$r = Invoke-AzRestMethod -Method PUT -Path $agPath -Payload $ag
"action group -> $($r.StatusCode)"; if ($r.StatusCode -ge 300) { $r.Content; return }
$agId = ($r.Content | ConvertFrom-Json).id

# 2. log search alert - classic App Insights schema (requests + customDimensions) because the rule is scoped to the App Insights resource.
#    Power Platform data export writes each cloud flow RUN as a request; resourceId = flow ID (also matched on the Dataverse workflowid).
$kql = @'
requests
| where tostring(customDimensions['resourceProvider']) == 'Cloud Flow'
| where tostring(customDimensions['signalCategory']) == 'Cloud flow runs'
| where tostring(customDimensions['resourceId']) in~ ('680c3b36-f491-38cc-aadb-585b91ba30e8', '62385f8c-e7e1-f111-84e8-6045bd07a47f')
| where success == false
'@
$rule = @{ location = 'eastus'; properties = @{
  displayName = 'Failed requests - P1 Notifier'; description = 'Day 19: a failed run of the FMH - P1 Notifier cloud flow (Power Platform data export -> appi-fmh-dev)'
  severity = 2; enabled = $true; scopes = @($appi); evaluationFrequency = 'PT15M'; windowSize = 'PT15M'
  criteria = @{ allOf = @(@{ query = $kql; timeAggregation = 'Count'; operator = 'GreaterThan'; threshold = 0
    failingPeriods = @{ numberOfEvaluationPeriods = 1; minFailingPeriodsToAlert = 1 } }) }
  autoMitigate = $true; actions = @{ actionGroups = @($agId) } } } | ConvertTo-Json -Depth 10
$r = Invoke-AzRestMethod -Method PUT -Path $rulePath -Payload $rule
"alert rule -> $($r.StatusCode)"; if ($r.StatusCode -ge 300) { $r.Content }
