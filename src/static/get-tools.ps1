function GetSaxon {
    [string] $SaxonUrl = 'https://github.com/Saxonica/Saxon-HE/releases/download/SaxonHE12-10/SaxonHE12-10J.zip'
    [string] $SaxonLibFile = 'saxon-he-12.10.jar'
    [string] $SaxonLibDir = Join-Path '..' 'lib'
    [string] $SaxonLib = Join-Path $SaxonLibDir $SaxonLibFile
    [string] $tempDir = Join-Path '..' 'temp'
    [string] $unzipArea = Join-Path $tempDir 'SaxonHE12-10J'
    [string] $dlPath = Join-Path $tempDir 'SaxonHE12-10J.zip'

    if (Test-Path -Path $SaxonLib -PathType Leaf) {
        return $SaxonLib
    }

    if (Test-Path -Path $tempDir) {
        Remove-Item -Recurse -Force -Path $tempDir | Out-Null
    }

    if (!(Test-Path $unzipArea -PathType Container)) {
        New-Item -ItemType Directory $unzipArea | Out-Null
    }

    if (!(Test-Path $SaxonLibDir -PathType Container)) {
        New-Item -ItemType Directory $SaxonLibDir | Out-Null
    }

    Invoke-WebRequest -Uri $SaxonUrl -OutFile $dlPath | Out-Null
    Expand-Archive -Path $dlPath -DestinationPath $unzipArea | Out-Null
    Copy-Item $(Join-Path $unzipArea $SaxonLibFile) $SaxonLib | Out-Null
    Copy-Item $(Join-Path $unzipArea 'lib') $SaxonLibDir -Recurse | Out-Null

    return $SaxonLib
}

#& winget.exe install --id 'Microsoft.OpenJDK.25'

[string] $SaxonLib = GetSaxon

return $SaxonLib
