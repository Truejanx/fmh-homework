# Day 17 Task 2 - a minimal MCP client (Streamable HTTP, JSON-RPC 2.0) for the Dataverse MCP server.
# Signs in as the current Az PowerShell user (delegated token, client app 1950a258... which is on the
# FMH-Dev Allowed MCP Clients list). Every request/response is appended to a transcript file.
# Usage:  . .\Mcp-Client.ps1 ; Mcp-Init ; Mcp 'tools/list' @{} ; Mcp-Tool 'read_query' @{ querytext = '...' }
param([string]$Server = 'https://fmhdevcliff26.crm.dynamics.com/api/mcp',
      [string]$Transcript = (Join-Path $PSScriptRoot 'task2-mcp-transcript.md'))

function Get-DvToken {
    $t = Get-AzAccessToken -ResourceUrl ($Server -replace '/api/mcp.*$', '')
    if ($t.Token -is [securestring]) { [System.Net.NetworkCredential]::new('', $t.Token).Password } else { $t.Token }
}
$script:McpSession = $null
$script:McpId = 0

function Write-Transcript([string]$text) { Add-Content -Path $Transcript -Value $text -Encoding utf8 }

function Mcp([string]$method, $params, [switch]$Notify, [string]$Note) {
    $msg = [ordered]@{ jsonrpc = '2.0'; method = $method }
    if (-not $Notify) { $script:McpId++; $msg.id = $script:McpId }
    if ($null -ne $params) { $msg.params = $params }
    $json = $msg | ConvertTo-Json -Depth 20 -Compress
    $headers = @{ Authorization = "Bearer $(Get-DvToken)"; Accept = 'application/json, text/event-stream'; 'MCP-Protocol-Version' = '2025-06-18' }
    if ($script:McpSession) { $headers['Mcp-Session-Id'] = $script:McpSession }
    Write-Transcript "`n### $(if($Note){$Note}else{$method})`n``````json`n>> $json`n``````"
    try {
        $r = Invoke-WebRequest $Server -Method Post -Headers $headers -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -UseBasicParsing
        $status = $r.StatusCode
        if ($r.Headers['Mcp-Session-Id']) { $script:McpSession = $r.Headers['Mcp-Session-Id'] }
        $content = if ($r.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($r.Content) } else { $r.Content }
        if ("$($r.Headers['Content-Type'])" -like 'text/event-stream*') {
            # SSE: keep the JSON-RPC message(s) from the data: lines
            $content = (($content -split "`n") | Where-Object { $_ -like 'data:*' } | ForEach-Object { $_.Substring(5).Trim() }) -join "`n"
        }
    } catch {
        $status = [int]$_.Exception.Response.StatusCode
        $content = $_.ErrorDetails.Message
    }
    $shown = if ($content -and $content.Length -gt 6000) { $content.Substring(0, 6000) + ' ...(truncated)' } else { $content }
    Write-Transcript "``````json`n<< HTTP $status $shown`n``````"
    if ($Notify -or -not $content) { return [pscustomobject]@{ status = $status } }
    try { $obj = $content | ConvertFrom-Json } catch { $obj = $null }
    [pscustomobject]@{ status = $status; raw = $content; result = $obj.result; error = $obj.error }
}

function Mcp-Init {
    $r = Mcp 'initialize' @{ protocolVersion = '2025-06-18'; capabilities = @{}; clientInfo = @{ name = 'fmh-day17-pwsh-client'; version = '1.0' } }
    if ($r.result) { Mcp 'notifications/initialized' $null -Notify | Out-Null }
    $r
}

function Mcp-Tool([string]$name, [hashtable]$arguments, [string]$Note) {
    Mcp 'tools/call' @{ name = $name; arguments = $arguments } -Note $(if($Note){$Note}else{"tools/call $name"})
}
