#Requires -Version 7.0

<#
.SYNOPSIS
    Computes content hashes and permanent IDs (pid) for sentence (<p>) elements in a rule-set XML document.

.DESCRIPTION
    Reads a Norwegian housing company rule-set XML document (such as vedtekter.xml or ordensregler.xml),
    iterates over all <p> (punktum / sentence) elements in the root element's XML namespace, and sets two
    attributes on each <p> element:

      - hash: Base64-encoded SHA-1 digest of the element's UTF-8 text content after collapsing runs of
              Unicode whitespace (\s+) to a single ASCII space (' ').
      - pid:  12-character lowercase hexadecimal permanent ID generated from 6 cryptographically random bytes.

    Insignificant whitespace, comments, and structure from the input XML are preserved. By default, output
    serialization matches the legacy .NET Processor CLI (UTF-8 with BOM and XML declaration, overwriting
    any existing pid values).

.PARAMETER Infile
    Path to the input rule-set XML file.
    Defaults to 'vedtekter.xml' in the same directory as this script.

.PARAMETER Outfile
    Path where the processed XML file will be written. Parent directories are created automatically if missing.
    Defaults to 'output/vedtekter-eksempel-proc.xml' relative to this script's directory.

.PARAMETER PreserveExistingPid
    When specified, keeps any existing non-empty 'pid' attribute on <p> elements instead of generating
    and overwriting it with a new random value. The 'hash' attribute is always recomputed.

.PARAMETER OmitXmlDeclaration
    When specified, omits the '<?xml version="1.0" encoding="utf-8"?>' declaration and writes UTF-8 without
    a byte-order mark (BOM), matching the formatting of the source XML files and XSLT stylesheets.

.EXAMPLE
    pwsh -NoProfile -File .\src\static\process-rules.ps1

    Processes src/static/vedtekter.xml and writes src/static/output/vedtekter-eksempel-proc.xml using default
    1:1 legacy Processor behavior.

.EXAMPLE
    pwsh -NoProfile -File .\src\static\process-rules.ps1 -Infile .\src\static\ordensregler.xml -Outfile .\src\static\output\ordensregler-proc.xml -PreserveExistingPid -OmitXmlDeclaration

    Processes ordensregler.xml, preserves existing pid attributes, and writes UTF-8 without BOM or XML declaration.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string] $Infile = (Join-Path $PSScriptRoot 'vedtekter.xml'),

    [Parameter(Mandatory = $false)]
    [string] $Outfile = (Join-Path $PSScriptRoot 'output' 'vedtekter-eksempel-proc.xml'),

    [Parameter(Mandatory = $false)]
    [switch] $PreserveExistingPid,

    [Parameter(Mandatory = $false)]
    [switch] $OmitXmlDeclaration
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$resolvedInfile = (Resolve-Path -LiteralPath $Infile).ProviderPath
$resolvedOutfile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Outfile)

$multiWhitespaceRegex = [System.Text.RegularExpressions.Regex]::new(
    '\s+',
    [System.Text.RegularExpressions.RegexOptions]::Compiled
)

$readerSettings = [System.Xml.XmlReaderSettings]@{
    DtdProcessing    = [System.Xml.DtdProcessing]::Ignore
    IgnoreWhitespace = $false
}

$reader = [System.Xml.XmlReader]::Create($resolvedInfile, $readerSettings)
try {
    $doc = [System.Xml.Linq.XDocument]::Load($reader)
}
finally {
    $reader.Dispose()
}

if ($null -eq $doc -or $null -eq $doc.Root) {
    throw [System.ArgumentException]::new('Document or root element is null.')
}

$ns = $doc.Root.Name.Namespace
$pName = $ns + 'p'

$sha1 = [System.Security.Cryptography.SHA256]::Create()
try {
    $randomBytes = [byte[]]::new(6)

    foreach ($p in $doc.Root.Descendants($pName)) {
        $normalizedText = $multiWhitespaceRegex.Replace($p.Value, ' ')
        $textBytes = [System.Text.Encoding]::UTF8.GetBytes($normalizedText)
        $hashBytes = $sha1.ComputeHash($textBytes)
        $hash = [System.Convert]::ToHexStringLower($hashBytes)
        $p.SetAttributeValue('hash', $hash)

        $existingPid = $p.Attribute('pid')
        if (-not ($PreserveExistingPid -and $null -ne $existingPid -and -not [string]::IsNullOrEmpty($existingPid.Value))) {
            [System.Security.Cryptography.RandomNumberGenerator]::Fill($randomBytes)
            $newId = [System.BitConverter]::ToString($randomBytes).Replace('-', '').ToLowerInvariant()
            $p.SetAttributeValue('pid', $newId)
        }
    }
}
finally {
    $sha1.Dispose()
}

$outDir = Split-Path -Parent $resolvedOutfile
if (-not [string]::IsNullOrEmpty($outDir) -and -not (Test-Path -LiteralPath $outDir -PathType Container)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
}

$writerSettings = [System.Xml.XmlWriterSettings]::new()
if ($OmitXmlDeclaration) {
    $writerSettings.OmitXmlDeclaration = $true
    $writerSettings.Encoding = [System.Text.UTF8Encoding]::new($false)
}

$writer = [System.Xml.XmlWriter]::Create($resolvedOutfile, $writerSettings)
try {
    $doc.Save($writer)
}
finally {
    $writer.Dispose()
}
