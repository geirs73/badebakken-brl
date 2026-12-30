#Requires -Version 7.5

<#
.SYNOPSIS
    Maintains permanent IDs (pid) and per-document <verifikasjon> SHA-256 checksums for rule-set XML documents.

.DESCRIPTION
    Reads a Norwegian housing company rule-set XML document (such as vedtekter.xml or ordensregler.xml) and
    processes each <dokument> element in the root element's XML namespace. Target elements within each
    <dokument> are:

      - <p>       (punktum / plain-text sentence)
      - <pf>      (formatert punktum / formatted sentence)
      - <ledd-p>  (single-sentence subsection shorthand)
      - <punkt>   (plain-text list item)
      - <punkt-f> (formatted list item)
      - <tittel>  (headings for <kapittel> and <paragraf>; document-level <dokument>/<tittel> is excluded)

    For each target element, the script computes the 64-character lowercase hexadecimal SHA-256 digest of its
    UTF-8 text content after collapsing runs of Unicode whitespace (\s+) to a single ASCII space (' ').

    In default (generate/update) mode:
      - Preserves existing non-empty 'pid' attributes on target elements and generates unique 12-character
        lowercase hexadecimal 'pid' values (from 6 cryptographically random bytes) only where missing.
      - Removes any legacy inline 'hash' attributes from target elements.
      - Throws an error if duplicate 'pid' attributes exist within a <dokument>.
      - Writes a single <verifikasjon algoritme="sha256"> element at the end of each <dokument>, containing
        <sjekksum pid="..." hash="..." /> entries sorted alphabetically by 'pid'.

    In -Verify mode:
      - Performs a read-only check without writing -Outfile.
      - Checks for duplicate 'pid's, missing <verifikasjon>, unsupported 'algoritme', missing/unverified
        'pid's, SHA-256 hash mismatches, orphaned <sjekksum> entries, and stale inline 'hash' attributes.
      - Prints all issues found and exits with code 1 if any check fails; exits with code 0 on success.

.PARAMETER Infile
    Path to the input rule-set XML file.
    Defaults to 'vedtekter.xml' in the same directory as this script.

.PARAMETER Outfile
    Path where the processed XML file will be written in generate/update mode. Ignored when -Verify is set.
    Parent directories are created automatically if missing.
    Defaults to 'output/vedtekter-eksempel-proc.xml' relative to this script's directory.

.PARAMETER RegeneratePid
    When specified, overwrites existing 'pid' attributes on all target elements with newly generated unique
    random values instead of preserving existing 'pid's. Cannot be combined with -Verify.

.PARAMETER Verify
    When specified, verifies each <dokument>'s target elements against its <verifikasjon> checksums without
    modifying or writing any file. Exits with code 0 if valid, or code 1 if any issue is found.

.PARAMETER OmitXmlDeclaration
    When specified, omits the '<?xml version="1.0" encoding="utf-8"?>' declaration and writes UTF-8 without
    a byte-order mark (BOM), matching the formatting of the source XML files and XSLT stylesheets.

.EXAMPLE
    pwsh -NoProfile -File .\src\static\process-rules.ps1

    Processes src/static/vedtekter.xml, preserving existing pids, moving hashes to <verifikasjon>, and writing
    src/static/output/vedtekter-eksempel-proc.xml.

.EXAMPLE
    pwsh -NoProfile -File .\src\static\process-rules.ps1 -Infile .\src\static\output\vedtekter-eksempel-proc.xml -Verify

    Verifies that all target elements match their <verifikasjon> SHA-256 checksums without modifying the file.

.EXAMPLE
    pwsh -NoProfile -File .\src\static\process-rules.ps1 -Infile .\src\static\ordensregler.xml -Outfile .\src\static\output\ordensregler-proc.xml -OmitXmlDeclaration

    Processes ordensregler.xml and writes UTF-8 without BOM or XML declaration.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string] $Infile = (Join-Path $PSScriptRoot 'vedtekter.xml'),

    [Parameter(Mandatory = $false)]
    [string] $Outfile = (Join-Path $PSScriptRoot 'output' 'vedtekter-eksempel-proc.xml'),

    [Parameter(Mandatory = $false)]
    [switch] $RegeneratePid,

    [Parameter(Mandatory = $false)]
    [switch] $Verify,

    [Parameter(Mandatory = $false)]
    [switch] $OmitXmlDeclaration
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($Verify -and $RegeneratePid) {
    throw [System.ArgumentException]::new('The -Verify and -RegeneratePid switches cannot be used together.')
}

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
$dokumentName = $ns + 'dokument'
$tittelName = $ns + 'tittel'
$verifikasjonName = $ns + 'verifikasjon'
$sjekksumName = $ns + 'sjekksum'

$targetNames = [System.Collections.Generic.HashSet[System.Xml.Linq.XName]]::new([System.Xml.Linq.XName[]]@(
    ($ns + 'p'),
    ($ns + 'pf'),
    ($ns + 'ledd-p'),
    ($ns + 'punkt'),
    ($ns + 'punkt-f'),
    $tittelName
))

function Test-IsTargetElement {
    param(
        [Parameter(Mandatory = $true)]
        [System.Xml.Linq.XElement] $Element
    )

    if (-not $targetNames.Contains($Element.Name)) {
        return $false
    }
    if ($Element.Name -eq $tittelName -and $null -ne $Element.Parent -and $Element.Parent.Name -eq $dokumentName) {
        return $false
    }
    return $true
}

function Get-ElementSha256Hex {
    param(
        [Parameter(Mandatory = $true)]
        [System.Xml.Linq.XElement] $Element
    )

    $normalizedText = $multiWhitespaceRegex.Replace($Element.Value, ' ')
    $textBytes = [System.Text.Encoding]::UTF8.GetBytes($normalizedText)
    $hashBytes = [System.Security.Cryptography.SHA256]::HashData($textBytes)
    return [System.Convert]::ToHexStringLower($hashBytes)
}

function Test-IsInsideVerifikasjon {
    param(
        [Parameter(Mandatory = $true)]
        [System.Xml.Linq.XElement] $Element
    )

    $curr = $Element
    while ($null -ne $curr) {
        if ($curr.Name -eq $verifikasjonName) {
            return $true
        }
        $curr = $curr.Parent
    }
    return $false
}

function Get-ElementIndent {
    param(
        [Parameter(Mandatory = $true)]
        [System.Xml.Linq.XElement] $Element,
        [string] $Default = '    '
    )

    $prev = $Element.PreviousNode
    if ($prev -is [System.Xml.Linq.XText]) {
        $text = $prev.Value
        $lastNl = $text.LastIndexOf("`n")
        if ($lastNl -ge 0) {
            $afterNl = $text.Substring($lastNl + 1)
            if ([string]::IsNullOrWhiteSpace($afterNl)) {
                return $afterNl
            }
        }
    }
    return $Default
}

function Get-DocumentLabel {
    param(
        [Parameter(Mandatory = $true)]
        [System.Xml.Linq.XElement] $Dokument
    )

    $idAttr = $Dokument.Attribute('id')
    if ($null -ne $idAttr -and -not [string]::IsNullOrEmpty($idAttr.Value)) {
        return $idAttr.Value
    }
    return '<unnamed dokument>'
}

$dokumenter = @($doc.Root.Descendants($dokumentName))

if ($Verify) {
    $issues = [System.Collections.Generic.List[string]]::new()
    $totalChecked = 0

    foreach ($dokument in $dokumenter) {
        $docLabel = Get-DocumentLabel -Dokument $dokument

        # 1. Check duplicate pids across <dokument> and non-<verifikasjon> descendants
        $seenDocPids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $docElementsToCheck = [System.Collections.Generic.List[System.Xml.Linq.XElement]]::new()
        $docElementsToCheck.Add($dokument)
        foreach ($desc in $dokument.Descendants()) {
            if (-not (Test-IsInsideVerifikasjon -Element $desc)) {
                $docElementsToCheck.Add($desc)
            }
        }
        foreach ($el in $docElementsToCheck) {
            $pidAttr = $el.Attribute('pid')
            if ($null -ne $pidAttr -and -not [string]::IsNullOrEmpty($pidAttr.Value)) {
                if (-not $seenDocPids.Add($pidAttr.Value)) {
                    $issues.Add("[$docLabel] Duplicate pid '$($pidAttr.Value)' on <$($el.Name.LocalName)>.")
                }
            }
        }

        # 2. Collect target elements
        $targets = [System.Collections.Generic.List[System.Xml.Linq.XElement]]::new()
        foreach ($desc in $dokument.Descendants()) {
            if (-not (Test-IsInsideVerifikasjon -Element $desc) -and (Test-IsTargetElement -Element $desc)) {
                $targets.Add($desc)
            }
        }
        $totalChecked += $targets.Count

        # 3. Inspect <verifikasjon>
        $verifikasjonElements = @($dokument.Elements($verifikasjonName))
        if ($verifikasjonElements.Count -eq 0) {
            if ($targets.Count -gt 0) {
                $issues.Add("[$docLabel] Missing <verifikasjon> element ($($targets.Count) target element(s) present).")
            }
            foreach ($t in $targets) {
                if ($null -ne $t.Attribute('hash')) {
                    $issues.Add("[$docLabel] Stale inline 'hash' attribute on <$($t.Name.LocalName)>.")
                }
            }
            continue
        }
        if ($verifikasjonElements.Count -gt 1) {
            $issues.Add("[$docLabel] Found $($verifikasjonElements.Count) <verifikasjon> elements; expected exactly 1.")
        }

        $verifikasjon = $verifikasjonElements[0]
        $algAttr = $verifikasjon.Attribute('algoritme')
        if ($null -ne $algAttr -and $algAttr.Value -ne 'sha256') {
            $issues.Add("[$docLabel] Unsupported <verifikasjon algoritme='$($algAttr.Value)'>; expected 'sha256'.")
        }

        $expectedHashes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($sjekksum in $verifikasjon.Elements($sjekksumName)) {
            $sPid = $sjekksum.Attribute('pid')
            $sHash = $sjekksum.Attribute('hash')
            if ($null -eq $sPid -or [string]::IsNullOrEmpty($sPid.Value)) {
                $issues.Add("[$docLabel] <sjekksum> entry is missing 'pid' attribute.")
                continue
            }
            if ($null -eq $sHash -or [string]::IsNullOrEmpty($sHash.Value)) {
                $issues.Add("[$docLabel] <sjekksum pid='$($sPid.Value)'> is missing 'hash' attribute.")
                continue
            }
            if (-not $expectedHashes.TryAdd($sPid.Value, $sHash.Value.ToLowerInvariant())) {
                $issues.Add("[$docLabel] Duplicate <sjekksum pid='$($sPid.Value)'> in <verifikasjon>.")
            }
        }

        # 4. Compare target elements against <verifikasjon>
        $matchedPids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($t in $targets) {
            if ($null -ne $t.Attribute('hash')) {
                $tPidAttr = $t.Attribute('pid')
                $tPidLabel = if ($null -ne $tPidAttr) { $tPidAttr.Value } else { '' }
                $issues.Add("[$docLabel] Stale inline 'hash' attribute on <$($t.Name.LocalName) pid='$tPidLabel'>.")
            }

            $pidAttr = $t.Attribute('pid')
            if ($null -eq $pidAttr -or [string]::IsNullOrEmpty($pidAttr.Value)) {
                $snippet = $multiWhitespaceRegex.Replace($t.Value, ' ').Trim()
                if ($snippet.Length -gt 50) { $snippet = $snippet.Substring(0, 50) + '...' }
                $issues.Add("[$docLabel] Target <$($t.Name.LocalName)> is missing 'pid' attribute: '$snippet'.")
                continue
            }

            $pidValue = $pidAttr.Value
            [void]$matchedPids.Add($pidValue)

            $expectedHash = $null
            if (-not $expectedHashes.TryGetValue($pidValue, [ref]$expectedHash)) {
                $issues.Add("[$docLabel] Unverified <$($t.Name.LocalName) pid='$pidValue'>: missing from <verifikasjon>.")
                continue
            }

            $actualHash = Get-ElementSha256Hex -Element $t
            if ($actualHash -ne $expectedHash) {
                $issues.Add("[$docLabel] Hash mismatch for <$($t.Name.LocalName) pid='$pidValue'>: expected $expectedHash, got $actualHash.")
            }
        }

        # 5. Check orphaned <sjekksum> entries
        foreach ($entry in $expectedHashes.GetEnumerator()) {
            if (-not $matchedPids.Contains($entry.Key)) {
                $issues.Add("[$docLabel] Orphaned <sjekksum pid='$($entry.Key)'> in <verifikasjon>: no matching target element.")
            }
        }
    }

    if ($issues.Count -gt 0) {
        foreach ($issue in $issues) {
            Write-Error -Message $issue -ErrorAction Continue
        }
        Write-Host "Verification failed with $($issues.Count) issue(s) across $($dokumenter.Count) document(s)."
        exit 1
    }

    Write-Host "Verification OK: $totalChecked element(s) verified across $($dokumenter.Count) document(s)."
    exit 0
}

# Generate / update mode
$randomBytes = [byte[]]::new(6)

foreach ($dokument in $dokumenter) {
    $docLabel = Get-DocumentLabel -Dokument $dokument

    # Collect existing pids across <dokument> and non-<verifikasjon> descendants
    # (skip target element pids when -RegeneratePid is specified)
    $usedPids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $allDocElements = [System.Collections.Generic.List[System.Xml.Linq.XElement]]::new()
    $allDocElements.Add($dokument)
    foreach ($desc in $dokument.Descendants()) {
        if (-not (Test-IsInsideVerifikasjon -Element $desc)) {
            $allDocElements.Add($desc)
        }
    }

    foreach ($el in $allDocElements) {
        $isTarget = ($el -ne $dokument) -and (Test-IsTargetElement -Element $el)
        if ($RegeneratePid -and $isTarget) {
            continue
        }
        $pidAttr = $el.Attribute('pid')
        if ($null -ne $pidAttr -and -not [string]::IsNullOrEmpty($pidAttr.Value)) {
            if (-not $usedPids.Add($pidAttr.Value)) {
                throw [System.InvalidOperationException]::new("[$docLabel] Duplicate pid '$($pidAttr.Value)' found on <$($el.Name.LocalName)>.")
            }
        }
    }

    # Process target elements and compute checksums
    $checksums = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)

    foreach ($desc in $dokument.Descendants()) {
        if ((Test-IsInsideVerifikasjon -Element $desc) -or -not (Test-IsTargetElement -Element $desc)) {
            continue
        }

        # Remove any legacy inline hash attribute
        if ($null -ne $desc.Attribute('hash')) {
            $desc.SetAttributeValue('hash', $null)
        }

        $pidAttr = $desc.Attribute('pid')
        $pidValue = if ($null -ne $pidAttr) { $pidAttr.Value } else { $null }

        if ($RegeneratePid -or [string]::IsNullOrEmpty($pidValue)) {
            do {
                [System.Security.Cryptography.RandomNumberGenerator]::Fill($randomBytes)
                $pidValue = [System.Convert]::ToHexStringLower($randomBytes)
            } while (-not $usedPids.Add($pidValue))
            $desc.SetAttributeValue('pid', $pidValue)
        }

        $hash = Get-ElementSha256Hex -Element $desc
        $checksums[$pidValue] = $hash
    }

    # Remove existing <verifikasjon> elements
    foreach ($existingVerifikasjon in @($dokument.Elements($verifikasjonName))) {
        $existingVerifikasjon.Remove()
    }

    # Trim trailing pure-whitespace text nodes so re-running is idempotent
    while ($null -ne $dokument.LastNode -and $dokument.LastNode -is [System.Xml.Linq.XText] -and [string]::IsNullOrWhiteSpace($dokument.LastNode.Value)) {
        $dokument.LastNode.Remove()
    }

    $docIndent = Get-ElementIndent -Element $dokument -Default '    '
    $verifikasjonIndent = $docIndent + '  '
    $sjekksumIndent = $docIndent + '    '

    $verifikasjonElement = [System.Xml.Linq.XElement]::new(
        $verifikasjonName,
        [System.Xml.Linq.XAttribute]::new('algoritme', 'sha256')
    )

    $sortedPids = [System.Collections.Generic.List[string]]::new($checksums.Keys)
    $sortedPids.Sort([System.StringComparer]::Ordinal)

    foreach ($pidKey in $sortedPids) {
        $verifikasjonElement.Add([System.Xml.Linq.XText]::new("`n$sjekksumIndent"))
        $verifikasjonElement.Add(
            [System.Xml.Linq.XElement]::new(
                $sjekksumName,
                [System.Xml.Linq.XAttribute]::new('pid', $pidKey),
                [System.Xml.Linq.XAttribute]::new('hash', $checksums[$pidKey])
            )
        )
    }

    if ($sortedPids.Count -gt 0) {
        $verifikasjonElement.Add([System.Xml.Linq.XText]::new("`n$verifikasjonIndent"))
    }

    $dokument.Add([System.Xml.Linq.XText]::new("`n$verifikasjonIndent"))
    $dokument.Add($verifikasjonElement)
    $dokument.Add([System.Xml.Linq.XText]::new("`n$docIndent"))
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
