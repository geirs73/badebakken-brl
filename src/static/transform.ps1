param(
    [Parameter(Mandatory = $true)]
    [string] $Infile,

    [Parameter(Mandatory = $true)]
    [string] $Template,

    [Parameter(Mandatory = $false)]
    [string] $Outfile,

    [Parameter(Mandatory = $false)]
    [string] $ParameterString
)

[string] $SaxonLib = ""

function Transform {
    Write-Host -ForegroundColor DarkMagenta "$Template $Infile $Outfile"
    if ($Outfile) {
        $(java -jar $SaxonLib -s:"$Infile" -xsl:"$Template" -o:"$Outfile" $ParameterString )
    } else {
        $(java -jar $SaxonLib -s:"$Infile" -xsl:"$Template" $ParameterString )
    }
}


function Main() {

    # $(java -jar $SaxonLib -?)
    Transform
}

[string] $SaxonLib = & (Join-Path $PSScriptRoot 'get-tools.ps1')

Main
