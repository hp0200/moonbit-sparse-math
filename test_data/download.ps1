[CmdletBinding()]
param(
    [ValidatePattern('^[A-Za-z0-9_.-]+$')]
    [string]$Name = 'bcsstk01',

    [ValidatePattern('^[A-Za-z0-9_.-]+$')]
    [string]$Collection = 'HB',

    [string]$OutputDir,

    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if (-not $OutputDir) {
    $OutputDir = $PSScriptRoot
}

$outputFile = Join-Path $OutputDir "$Name.mtx"
if ((Test-Path -LiteralPath $outputFile) -and -not $Force) {
    Write-Host "Matrix already exists: $outputFile"
    exit 0
}

New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null

$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$extractDir = Join-Path $tempRoot "moonbit-sparse-math-$([Guid]::NewGuid().ToString('N'))"
$archive = Join-Path $extractDir "$Name.tar.gz"
$url = "https://sparse.tamu.edu/MM/$Collection/$Name.tar.gz"

New-Item -ItemType Directory -Path $extractDir | Out-Null
try {
    Write-Host "Downloading $url"
    Invoke-WebRequest -Uri $url -OutFile $archive

    & tar -xzf $archive -C $extractDir
    if ($LASTEXITCODE -ne 0) {
        throw "tar failed with exit code $LASTEXITCODE"
    }

    $downloaded = Join-Path $extractDir (Join-Path $Name "$Name.mtx")
    if (-not (Test-Path -LiteralPath $downloaded)) {
        throw "Downloaded archive does not contain $Name/$Name.mtx"
    }

    $header = Get-Content -LiteralPath $downloaded -TotalCount 1
    if ($header -notmatch '^%%MatrixMarket\s+matrix\s+coordinate\s+') {
        throw "Unexpected Matrix Market header in $downloaded"
    }

    Copy-Item -LiteralPath $downloaded -Destination $outputFile -Force
    Write-Host "Saved $outputFile"
}
finally {
    $resolvedExtractDir = [IO.Path]::GetFullPath($extractDir)
    if ($resolvedExtractDir.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -and
        (Test-Path -LiteralPath $resolvedExtractDir)) {
        Remove-Item -LiteralPath $resolvedExtractDir -Recurse -Force
    }
}
