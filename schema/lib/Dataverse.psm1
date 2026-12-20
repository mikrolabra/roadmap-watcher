#Requires -Version 7.0
# Shared helpers for AIT Roadmap Watch scripts: tool lookup, environment guard, Web API calls.

Set-StrictMode -Version Latest

$script:Context = $null

function Find-Tool {
    param([Parameter(Mandatory)][string]$Name)
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    $candidates = switch ($Name) {
        'pac' { Get-ChildItem "$env:LOCALAPPDATA\Microsoft\PowerAppsCli" -Recurse -Filter pac.exe -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -ExpandProperty FullName }
        'az'  { @("${env:ProgramFiles(x86)}\Microsoft SDKs\Azure\CLI2\wbin\az.cmd", "$env:ProgramFiles\Microsoft SDKs\Azure\CLI2\wbin\az.cmd") | Where-Object { Test-Path $_ } }
    }
    $found = @($candidates) | Select-Object -First 1
    if (-not $found) { throw "Cannot find '$Name'. Install it or add it to PATH." }
    return $found
}

function Get-PacOrg {
    # Returns the active environment from `pac org who`. Never hard-code the URL.
    $pac = Find-Tool pac
    $out = & $pac org who 2>&1 | Out-String
    $url = [regex]::Match($out, 'Org URL:\s+(\S+)').Groups[1].Value
    $name = [regex]::Match($out, 'Friendly Name:\s+(.+)').Groups[1].Value.Trim()
    if (-not $url) { throw "pac org who returned no environment. Run 'pac org select' first.`n$out" }
    [pscustomobject]@{ Url = $url.TrimEnd('/'); FriendlyName = $name }
}

function Connect-Dataverse {
    [CmdletBinding()]
    param(
        # Optional. When given, it must match `pac org who`; the script never writes to any other environment.
        [string]$EnvironmentUrl
    )
    $org = Get-PacOrg
    if ($EnvironmentUrl -and ($EnvironmentUrl.TrimEnd('/') -ne $org.Url)) {
        throw "Environment '$EnvironmentUrl' does not match pac org who ('$($org.Url)'). Stopping."
    }
    $az = Find-Tool az
    $token = & $az account get-access-token --resource $org.Url --query accessToken -o tsv 2>&1
    if ($LASTEXITCODE -ne 0 -or -not $token) { throw "az could not get a token for $($org.Url). Run 'az login'.`n$token" }
    $script:Context = [pscustomobject]@{
        Url     = $org.Url
        Name    = $org.FriendlyName
        Api     = "$($org.Url)/api/data/v9.2"
        Token   = "$token".Trim()
        Expires = (Get-Date).AddMinutes(50)
    }
    Write-Host "Connected to $($org.FriendlyName) ($($org.Url))"
    $script:Context
}

function Invoke-Dv {
    # Web API call with retry on throttling and transient errors. Returns $null on 404 when -AllowNotFound.
    [CmdletBinding()]
    param(
        [ValidateSet('GET', 'POST', 'PATCH', 'PUT', 'DELETE')][string]$Method = 'GET',
        [Parameter(Mandatory)][string]$Path,
        $Body,
        [hashtable]$Headers = @{},
        [string]$Solution,
        [switch]$AllowNotFound
    )
    if (-not $script:Context) { throw 'Call Connect-Dataverse first.' }
    if ((Get-Date) -gt $script:Context.Expires) { Connect-Dataverse -EnvironmentUrl $script:Context.Url | Out-Null }
    $h = @{
        Authorization      = "Bearer $($script:Context.Token)"
        Accept             = 'application/json'
        'OData-MaxVersion' = '4.0'
        'OData-Version'    = '4.0'
    }
    foreach ($k in $Headers.Keys) { $h[$k] = $Headers[$k] }
    if ($Solution) { $h['MSCRM.SolutionUniqueName'] = $Solution }
    $uri = if ($Path -match '^https://') { $Path } else { "$($script:Context.Api)/$($Path.TrimStart('/'))" }
    $json = if ($null -ne $Body) { if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 30 -Compress } } else { $null }

    for ($attempt = 1; ; $attempt++) {
        try {
            $params = @{ Method = $Method; Uri = $uri; Headers = $h; ResponseHeadersVariable = 'rh'; StatusCodeVariable = 'sc' }
            if ($null -ne $json) { $params.Body = [Text.Encoding]::UTF8.GetBytes($json); $params.ContentType = 'application/json; charset=utf-8' }
            $result = Invoke-RestMethod @params
            if ($null -eq $result -and $rh -and $rh['OData-EntityId']) { return [pscustomobject]@{ EntityId = $rh['OData-EntityId'][0] } }
            return $result
        }
        catch {
            $status = $_.Exception.Response.StatusCode.value__
            if ($status -eq 404 -and $AllowNotFound) { return $null }
            $retryable = $status -in 429, 502, 503, 504 -or ($status -eq 500 -and "$($_.ErrorDetails.Message)" -match 'concurren|deadlock|timeout')
            if ($retryable -and $attempt -lt 6) {
                $wait = [math]::Min(60, [math]::Pow(2, $attempt))
                $ra = $_.Exception.Response.Headers.RetryAfter
                if ($ra -and $ra.Delta) { $wait = [math]::Ceiling($ra.Delta.TotalSeconds) }
                Start-Sleep -Seconds $wait
                continue
            }
            $msg = $_.ErrorDetails.Message
            try { $msg = ($msg | ConvertFrom-Json).error.message } catch { }
            throw "$Method $Path failed ($status): $msg"
        }
    }
}

function Get-DvAll {
    # GET with paging; returns every row.
    param([Parameter(Mandatory)][string]$Path)
    $rows = [System.Collections.Generic.List[object]]::new()
    $next = $Path
    while ($next) {
        $page = Invoke-Dv -Path $next -Headers @{ Prefer = 'odata.maxpagesize=5000' }
        if ($page.value) { $rows.AddRange([object[]]$page.value) }
        $next = $page.PSObject.Properties['@odata.nextLink']?.Value
    }
    , $rows.ToArray()
}

function New-Label {
    param([Parameter(Mandatory)][string]$Text, [int]$LanguageCode = 1033)
    @{
        '@odata.type'     = 'Microsoft.Dynamics.CRM.Label'
        LocalizedLabels = @(@{ '@odata.type' = 'Microsoft.Dynamics.CRM.LocalizedLabel'; Label = $Text; LanguageCode = $LanguageCode })
    }
}

function ConvertTo-ODataString {
    # Quote a value for use in an OData key or filter: 'O''Brien'.
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    "'" + $Value.Replace("'", "''") + "'"
}

function ConvertTo-KeySegment {
    # URL-encode a key value; parentheses and spaces in product names must survive the path.
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    [uri]::EscapeDataString((ConvertTo-ODataString $Value))
}

Export-ModuleMember -Function Find-Tool, Get-PacOrg, Connect-Dataverse, Invoke-Dv, Get-DvAll, New-Label, ConvertTo-ODataString, ConvertTo-KeySegment
