#Requires -Version 7.0
<#
.SYNOPSIS
    Builds the Configuration Migration data file (AITRoadmapWatch_data.zip) with the reference records:
    products, packs, pack-to-product links and classification rules. Import it with the Configuration
    Migration Tool (`pac tool cmt`) after the solution is installed.

.DESCRIPTION
    Reads seed/products.json, seed/packs.json and seed/rules.json and writes data_schema.xml, data.xml and
    [Content_Types].xml into a zip. No network and no Dataverse: choice values come from solution/src/OptionSets.

    Rows are matched on import by their alternate key (the uniqueness condition, updateCompare in the schema):
    product ait_name, pack ait_code, rule ait_flag + ait_phrase. Record ids are derived from the same keys
    (name-based UUID), so the file is the same on every build and the pack-to-product links can refer to them.
    Only the seeded columns are written, as in seed/load-seed.ps1.

.EXAMPLE
    pwsh ./seed/build-seed-data.ps1
    pwsh ./seed/build-seed-data.ps1 -KeepFolder
#>
[CmdletBinding()]
param(
    [string]$SeedPath = $PSScriptRoot,
    [string]$OptionSetPath = (Join-Path $PSScriptRoot '../solution/src/OptionSets'),
    [string]$OutFile = (Join-Path $PSScriptRoot '../out/AITRoadmapWatch_data.zip'),
    # Also leave the unzipped files next to the zip, for review.
    [switch]$KeepFolder
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$products = Get-Content (Join-Path $SeedPath 'products.json') -Raw | ConvertFrom-Json
$packs = Get-Content (Join-Path $SeedPath 'packs.json') -Raw | ConvertFrom-Json
$rules = Get-Content (Join-Path $SeedPath 'rules.json') -Raw | ConvertFrom-Json

# ---------------------------------------------------------------- choice values from the solution source
function Get-OptionValue([string]$Choice, [string]$Label) {
    [xml]$xml = Get-Content (Join-Path $OptionSetPath "$Choice.xml") -Raw
    $opt = $xml.optionset.options.option | Where-Object { $_.labels.label.description -eq $Label } | Select-Object -First 1
    if (-not $opt) { throw "'$Label' is not an option of $Choice" }
    $opt.value
}
function Get-Source($Row) { if ($Row.PSObject.Properties['source']) { $Row.source } else { 'Microsoft 365' } }
function Get-Text($Row, [string]$Name) { if ($Row.PSObject.Properties[$Name] -and "$($Row.$Name)".Trim()) { "$($Row.$Name)" } else { $null } }

# ---------------------------------------------------------------- stable record ids (RFC 4122 version 5)
$namespace = [guid]'5f0c6a52-6a1e-4f63-9a43-3c7e2f1d8b4a'   # AIT Roadmap Watch seed data; never change it
function Get-SeedId([string]$Name) {
    $ns = $namespace.ToByteArray()
    [array]::Reverse($ns, 0, 4); [array]::Reverse($ns, 4, 2); [array]::Reverse($ns, 6, 2)   # to network order
    $hash = [System.Security.Cryptography.SHA1]::HashData([byte[]]($ns + [System.Text.Encoding]::UTF8.GetBytes($Name.ToLowerInvariant())))
    $b = $hash[0..15]
    $b[6] = ($b[6] -band 0x0F) -bor 0x50
    $b[8] = ($b[8] -band 0x3F) -bor 0x80
    [array]::Reverse($b, 0, 4); [array]::Reverse($b, 4, 2); [array]::Reverse($b, 6, 2)      # back to .NET order
    [guid]::new([byte[]]$b)
}

# ---------------------------------------------------------------- check keys and links
$productIds = @{}
foreach ($p in $products) {
    $key = $p.name.ToLowerInvariant()
    if ($productIds.ContainsKey($key)) { throw "Duplicate product '$($p.name)'" }
    $productIds[$key] = Get-SeedId "ait_product:$($p.name)"
}
$packCodes = @{}
foreach ($k in $packs) {
    if ($packCodes.ContainsKey($k.code)) { throw "Duplicate pack code '$($k.code)'" }
    $packCodes[$k.code] = $true
    foreach ($n in $k.products) { if (-not $productIds.ContainsKey($n.ToLowerInvariant())) { throw "Pack '$($k.code)' lists unknown product '$n'" } }
}
$ruleKeys = @{}
foreach ($r in $rules) {
    $rk = "$($r.flag)|$($r.phrase.ToLowerInvariant())"
    if ($ruleKeys.ContainsKey($rk)) { throw "Duplicate rule $rk" }
    $ruleKeys[$rk] = $true
}

# ---------------------------------------------------------------- data_schema.xml
$schemaXml = @'
<entities>
  <entity name="ait_product" displayname="Product" primaryidfield="ait_productid" primarynamefield="ait_name" disableplugins="false">
    <fields>
      <field displayname="Product" name="ait_productid" type="guid" primaryKey="true" />
      <field displayname="Name" name="ait_name" type="string" updateCompare="true" />
      <field displayname="Display name" name="ait_displayname" type="string" />
      <field displayname="Aliases" name="ait_aliases" type="string" />
      <field displayname="Source" name="ait_source" type="optionsetvalue" />
    </fields>
  </entity>
  <entity name="ait_pack" displayname="Pack" primaryidfield="ait_packid" primarynamefield="ait_name" disableplugins="false">
    <fields>
      <field displayname="Pack" name="ait_packid" type="guid" primaryKey="true" />
      <field displayname="Code" name="ait_code" type="string" updateCompare="true" />
      <field displayname="Name" name="ait_name" type="string" />
      <field displayname="Description" name="ait_description" type="string" />
      <field displayname="Source" name="ait_source" type="optionsetvalue" />
      <field displayname="Azure category" name="ait_azurecategory" type="string" />
    </fields>
    <relationships>
      <relationship name="ait_pack_product" manyToMany="true" isreflexive="false" relatedEntityName="ait_pack_product" m2mTargetEntity="ait_product" m2mTargetEntityPrimaryKey="ait_productid" />
    </relationships>
  </entity>
  <entity name="ait_classificationrule" displayname="Classification rule" primaryidfield="ait_classificationruleid" primarynamefield="ait_phrase" disableplugins="false">
    <fields>
      <field displayname="Classification rule" name="ait_classificationruleid" type="guid" primaryKey="true" />
      <field displayname="Flag" name="ait_flag" type="optionsetvalue" updateCompare="true" />
      <field displayname="Phrase" name="ait_phrase" type="string" updateCompare="true" />
      <field displayname="Field" name="ait_field" type="optionsetvalue" />
    </fields>
  </entity>
</entities>
'@

# ---------------------------------------------------------------- data.xml
$settings = [System.Xml.XmlWriterSettings]@{ Indent = $true; IndentChars = '  '; OmitXmlDeclaration = $true; Encoding = [System.Text.UTF8Encoding]::new($false) }
$sb = [System.Text.StringBuilder]::new()
$w = [System.Xml.XmlWriter]::Create($sb, $settings)
function Write-Field([string]$Name, $Value) {
    if ($null -eq $Value) { return }
    $w.WriteStartElement('field'); $w.WriteAttributeString('name', $Name); $w.WriteAttributeString('value', "$Value"); $w.WriteEndElement()
}
function Write-Record([string]$IdField, [guid]$Id, [System.Collections.Specialized.OrderedDictionary]$Fields) {
    $w.WriteStartElement('record'); $w.WriteAttributeString('id', "$Id")
    Write-Field $IdField $Id
    foreach ($f in $Fields.Keys) { Write-Field $f $Fields[$f] }
    $w.WriteEndElement()
}

$w.WriteStartElement('entities')

# Products first: the pack links refer to them.
$w.WriteStartElement('entity'); $w.WriteAttributeString('name', 'ait_product'); $w.WriteAttributeString('displayname', 'Product')
$w.WriteStartElement('records')
foreach ($p in $products) {
    Write-Record 'ait_productid' $productIds[$p.name.ToLowerInvariant()] ([ordered]@{
            ait_name = $p.name; ait_displayname = (Get-Text $p 'displayName'); ait_aliases = (Get-Text $p 'aliases')
            ait_source = (Get-OptionValue 'ait_source' (Get-Source $p))
        })
}
$w.WriteEndElement(); $w.WriteStartElement('m2mrelationships'); $w.WriteEndElement(); $w.WriteEndElement()

$w.WriteStartElement('entity'); $w.WriteAttributeString('name', 'ait_pack'); $w.WriteAttributeString('displayname', 'Pack')
$w.WriteStartElement('records')
foreach ($k in $packs) {
    Write-Record 'ait_packid' (Get-SeedId "ait_pack:$($k.code)") ([ordered]@{
            ait_code = $k.code; ait_name = $k.name; ait_description = (Get-Text $k 'description')
            ait_source = (Get-OptionValue 'ait_source' (Get-Source $k)); ait_azurecategory = (Get-Text $k 'azureCategory')
        })
}
$w.WriteEndElement()
$w.WriteStartElement('m2mrelationships')
$linkCount = 0
foreach ($k in $packs | Where-Object { @($_.products).Count -gt 0 }) {
    $w.WriteStartElement('m2mrelationship')
    $w.WriteAttributeString('sourceid', "$(Get-SeedId "ait_pack:$($k.code)")")
    $w.WriteAttributeString('targetentityname', 'ait_product')
    $w.WriteAttributeString('targetentitynameidfield', 'ait_productid')
    $w.WriteAttributeString('m2mrelationshipname', 'ait_pack_product')
    $w.WriteStartElement('targetids')
    foreach ($n in $k.products) { $w.WriteElementString('targetid', "$($productIds[$n.ToLowerInvariant()])"); $linkCount++ }
    $w.WriteEndElement(); $w.WriteEndElement()
}
$w.WriteEndElement(); $w.WriteEndElement()

$w.WriteStartElement('entity'); $w.WriteAttributeString('name', 'ait_classificationrule'); $w.WriteAttributeString('displayname', 'Classification rule')
$w.WriteStartElement('records')
foreach ($r in $rules) {
    $flag = Get-OptionValue 'ait_flag' $r.flag
    Write-Record 'ait_classificationruleid' (Get-SeedId "ait_classificationrule:$flag|$($r.phrase)") ([ordered]@{
            ait_flag = $flag; ait_phrase = $r.phrase; ait_field = (Get-OptionValue 'ait_field' $r.field)
        })
}
$w.WriteEndElement(); $w.WriteStartElement('m2mrelationships'); $w.WriteEndElement(); $w.WriteEndElement()

$w.WriteEndElement()
$w.Flush(); $w.Dispose()

# ---------------------------------------------------------------- zip
$contentTypes = '<?xml version="1.0" encoding="utf-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/octet-stream" /></Types>'
$stage = Join-Path ([System.IO.Path]::GetTempPath()) "ait-seed-$([guid]::NewGuid())"
New-Item -ItemType Directory $stage | Out-Null
try {
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText((Join-Path $stage 'data_schema.xml'), $schemaXml, $utf8)
    [System.IO.File]::WriteAllText((Join-Path $stage 'data.xml'), $sb.ToString(), $utf8)
    [System.IO.File]::WriteAllText((Join-Path $stage '[Content_Types].xml'), $contentTypes, $utf8)
    $OutFile = [System.IO.Path]::GetFullPath($OutFile)
    New-Item -ItemType Directory -Force (Split-Path $OutFile) | Out-Null
    if (Test-Path $OutFile) { Remove-Item $OutFile }
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $OutFile)
    if ($KeepFolder) {
        $folder = [System.IO.Path]::ChangeExtension($OutFile, $null).TrimEnd('.')
        if (Test-Path $folder) { Remove-Item $folder -Recurse }
        Copy-Item $stage $folder -Recurse
    }
}
finally { Remove-Item $stage -Recurse -Force }

Write-Host "Seed data: $($products.Count) products, $($packs.Count) packs, $linkCount links, $($rules.Count) rules -> $OutFile"
