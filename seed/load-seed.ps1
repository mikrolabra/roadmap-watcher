#Requires -Version 7.0
<#
.SYNOPSIS
    Upserts the AIT Roadmap Watch seed rows (products, packs, pack-to-product links, classification rules).

.DESCRIPTION
    Rows are matched by alternate key: product name, pack code, rule flag + phrase. A product or pack without
    "source" is Microsoft 365; Azure packs also carry the Azure category whose new products Catalog Refresh adds. Only the seeded columns are
    compared and written, so admin changes to other columns (for example ait_isactive) survive. Links are only
    added, never removed. A second run changes nothing. The target is always the environment `pac org who` shows.
    Supports -WhatIf.

.EXAMPLE
    pwsh ./seed/load-seed.ps1 -WhatIf
    pwsh ./seed/load-seed.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    # Optional safety check: must equal the Org URL from `pac org who`.
    [string]$EnvironmentUrl,
    [string]$SeedPath = $PSScriptRoot,
    [string]$SchemaPath = (Join-Path $PSScriptRoot '../schema/schema.json')
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../schema/lib/Dataverse.psm1') -Force

$products = Get-Content (Join-Path $SeedPath 'products.json') -Raw | ConvertFrom-Json
$packs = Get-Content (Join-Path $SeedPath 'packs.json') -Raw | ConvertFrom-Json
$rules = Get-Content (Join-Path $SeedPath 'rules.json') -Raw | ConvertFrom-Json
$schema = Get-Content $SchemaPath -Raw | ConvertFrom-Json
$script:changes = [System.Collections.Generic.List[string]]::new()

# ---------------------------------------------------------------- validate seed files
$problems = [System.Collections.Generic.List[string]]::new()
$productNames = @{}
foreach ($p in $products) {
    if ($productNames.ContainsKey($p.name.ToLowerInvariant())) { $problems.Add("Duplicate product '$($p.name)'") }
    $productNames[$p.name.ToLowerInvariant()] = $p.name
}
$packCodes = @{}
foreach ($k in $packs) {
    if ($k.code -notmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { $problems.Add("Pack code '$($k.code)' must be one lowercase word (hyphens allowed)") }
    if ($packCodes.ContainsKey($k.code)) { $problems.Add("Duplicate pack code '$($k.code)'") }
    $packCodes[$k.code] = $true
    foreach ($n in $k.products) { if (-not $productNames.ContainsKey($n.ToLowerInvariant())) { $problems.Add("Pack '$($k.code)' lists unknown product '$n'") } }
}
# Aliases are matched after pack codes and exact names, so they must not repeat either.
$aliasOwner = @{}
foreach ($p in $products) {
    foreach ($a in ($p.aliases -split ',' | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })) {
        if ($packCodes.ContainsKey($a)) { $problems.Add("Alias '$a' of '$($p.name)' equals a pack code") }
        if ($productNames.ContainsKey($a) -and $productNames[$a] -ne $p.name) { $problems.Add("Alias '$a' of '$($p.name)' equals another product name") }
        if ($aliasOwner.ContainsKey($a)) { $problems.Add("Alias '$a' is used by '$($aliasOwner[$a])' and '$($p.name)'") }
        $aliasOwner[$a] = $p.name
    }
}
$ruleKeys = @{}
foreach ($r in $rules) {
    $rk = "$($r.flag)|$($r.phrase.ToLowerInvariant())"
    if ($ruleKeys.ContainsKey($rk)) { $problems.Add("Duplicate rule $rk") }
    $ruleKeys[$rk] = $true
}
if ($problems.Count -gt 0) { throw "Seed files are inconsistent:`n  " + ($problems -join "`n  ") }
$linkCount = ($packs | ForEach-Object { $_.products.Count } | Measure-Object -Sum).Sum
Write-Host "Seed files OK: $($packs.Count) packs, $($products.Count) products, $linkCount links, $($rules.Count) rules."

foreach ($x in @($products) + @($packs)) {
    if ($x.PSObject.Properties['source'] -and $x.source -notin 'Microsoft 365', 'Azure') { $problems.Add("Unknown source '$($x.source)' on '$($x.name)'") }
}
if ($problems.Count -gt 0) { throw "Seed files are inconsistent:`n  " + ($problems -join "`n  ") }
function Get-Source($Row) { if ($Row.PSObject.Properties['source']) { $Row.source } else { 'Microsoft 365' } }

# ---------------------------------------------------------------- connect
$ctx = Connect-Dataverse -EnvironmentUrl $EnvironmentUrl
$publisher = (Invoke-Dv -Path "publishers?`$select=customizationoptionvalueprefix&`$filter=uniquename eq $(ConvertTo-ODataString $schema.solution.publisherUniqueName)").value | Select-Object -First 1
if (-not $publisher) { throw "Publisher '$($schema.solution.publisherUniqueName)' not found. Import the AITRoadmapWatch solution first." }
$optionBase = [int]$publisher.customizationoptionvalueprefix * 10000
function Get-OptionValue([string]$Choice, [string]$Label) {
    $opts = @(($schema.globalChoices | Where-Object name -eq $Choice).options)
    $i = [array]::IndexOf($opts, $Label)
    if ($i -lt 0) { throw "'$Label' is not an option of $Choice" }
    $optionBase + $i
}
function Get-EntitySet([string]$Table) { (Invoke-Dv -Path "EntityDefinitions(LogicalName='$Table')?`$select=EntitySetName").EntitySetName }

# Compares the wanted columns with the existing row and upserts (PATCH by alternate key) only when they differ.
function Sync-Row {
    param([string]$Set, [string]$KeySegment, [string]$Label, [hashtable]$Wanted, $Existing)
    $diff = if (-not $Existing) { @($Wanted.Keys) } else { @($Wanted.Keys | Where-Object { "$($Existing.$_)" -cne "$($Wanted[$_])" }) }
    if ($diff.Count -eq 0) { return }
    $action = if ($Existing) { "Update ($($diff -join ', '))" } else { 'Create' }
    $script:changes.Add("$action $Label")
    if ($PSCmdlet.ShouldProcess($Label, $action)) {
        Invoke-Dv -Method PATCH -Path "$Set($KeySegment)" -Body $Wanted | Out-Null
    }
}

# ---------------------------------------------------------------- products
$productSet = Get-EntitySet 'ait_product'
$haveProducts = @{}
foreach ($row in (Get-DvAll "$productSet`?`$select=ait_productid,ait_name,ait_displayname,ait_aliases,ait_source")) { $haveProducts[$row.ait_name.ToLowerInvariant()] = $row }
foreach ($p in $products) {
    Sync-Row -Set $productSet -KeySegment "ait_name=$(ConvertTo-KeySegment $p.name)" -Label "product '$($p.name)'" `
        -Existing $haveProducts[$p.name.ToLowerInvariant()] `
        -Wanted @{ ait_name = $p.name; ait_displayname = $p.displayName; ait_aliases = $p.aliases; ait_source = (Get-OptionValue 'ait_source' (Get-Source $p)) }
}

# ---------------------------------------------------------------- packs
$packSet = Get-EntitySet 'ait_pack'
$havePacks = @{}
foreach ($row in (Get-DvAll "$packSet`?`$select=ait_packid,ait_code,ait_name,ait_description,ait_source,ait_azurecategory")) { $havePacks[$row.ait_code] = $row }
foreach ($k in $packs) {
    Sync-Row -Set $packSet -KeySegment "ait_code=$(ConvertTo-KeySegment $k.code)" -Label "pack '$($k.code)'" `
        -Existing $havePacks[$k.code] `
        -Wanted @{ ait_code = $k.code; ait_name = $k.name; ait_description = $k.description; ait_source = (Get-OptionValue 'ait_source' (Get-Source $k)); ait_azurecategory = $(if ($k.PSObject.Properties['azureCategory']) { $k.azureCategory } else { $null }) }
}

# ---------------------------------------------------------------- pack-to-product links (add only)
$linkNav = ($schema.manyToMany | Where-Object { $_.entity1 -eq 'ait_pack' -and $_.entity2 -eq 'ait_product' }).schemaName
if (-not $WhatIfPreference) {
    # Re-read so rows created above have ids.
    $haveProducts = @{}; foreach ($row in (Get-DvAll "$productSet`?`$select=ait_productid,ait_name")) { $haveProducts[$row.ait_name.ToLowerInvariant()] = $row }
    $havePacks = @{}; foreach ($row in (Get-DvAll "$packSet`?`$select=ait_packid,ait_code")) { $havePacks[$row.ait_code] = $row }
}
foreach ($k in $packs) {
    $pack = $havePacks[$k.code]
    $linked = @{}
    if ($pack) { foreach ($row in (Get-DvAll "$packSet($($pack.ait_packid))/$linkNav`?`$select=ait_name")) { $linked[$row.ait_name.ToLowerInvariant()] = $true } }
    foreach ($n in $k.products) {
        if ($linked[$n.ToLowerInvariant()]) { continue }
        $script:changes.Add("Link pack '$($k.code)' -> '$n'")
        if ($PSCmdlet.ShouldProcess("$($k.code) -> $n", 'Link product to pack')) {
            $prod = $haveProducts[$n.ToLowerInvariant()]
            Invoke-Dv -Method POST -Path "$packSet($($pack.ait_packid))/$linkNav/`$ref" -Body @{ '@odata.id' = "$($ctx.Api)/$productSet($($prod.ait_productid))" } | Out-Null
        }
    }
}

# ---------------------------------------------------------------- classification rules
$ruleSet = Get-EntitySet 'ait_classificationrule'
$haveRules = @{}
foreach ($row in (Get-DvAll "$ruleSet`?`$select=ait_flag,ait_phrase,ait_field")) { $haveRules["$($row.ait_flag)|$($row.ait_phrase.ToLowerInvariant())"] = $row }
foreach ($r in $rules) {
    $flag = Get-OptionValue 'ait_flag' $r.flag
    Sync-Row -Set $ruleSet -KeySegment "ait_flag=$flag,ait_phrase=$(ConvertTo-KeySegment $r.phrase)" -Label "rule $($r.flag) '$($r.phrase)'" `
        -Existing $haveRules["$flag|$($r.phrase.ToLowerInvariant())"] `
        -Wanted @{ ait_flag = $flag; ait_phrase = $r.phrase; ait_field = (Get-OptionValue 'ait_field' $r.field) }
}

# ---------------------------------------------------------------- summary
Write-Host ''
$verb = if ($WhatIfPreference) { 'Planned changes' } else { 'Changes made' }
Write-Host "$verb`: $($script:changes.Count)"
$script:changes | ForEach-Object { Write-Host "  - $_" }
