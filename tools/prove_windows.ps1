param(
    [string]$Package = "src/contracts_proof"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$moonCommand = Get-Command moon.exe -ErrorAction SilentlyContinue
if (-not $moonCommand) {
    $moonCommand = Get-Command moon -ErrorAction SilentlyContinue
}
$mooncProveCommand = Get-Command moonc-prove.exe -ErrorAction SilentlyContinue
if (-not $moonCommand -or -not $mooncProveCommand) {
    Write-Error "moon and moonc-prove.exe must be available in PATH (MoonBit toolchain v1.0.0-rc3 or newer)."
    exit 1
}

$moonHome = $env:MOON_HOME
if (-not $moonHome) {
    $moonHome = Split-Path -Parent (Split-Path -Parent $moonCommand.Source)
}
if (-not $moonHome) {
    $moonHome = Join-Path $env:USERPROFILE ".moon"
}
$preludeProof = Join-Path $moonHome "lib\prelude_proof"
$preludeFile = Join-Path $preludeProof "moonbit_builtin_prelude.mlw"
if (-not (Test-Path -LiteralPath $preludeFile)) {
    Write-Error "MoonBit proof prelude not found: $preludeFile"
    exit 1
}

$packageName = Split-Path -Leaf $Package
$reportDir = Join-Path $RepoRoot ("_build\verif\src\" + $packageName)
$reportPath = Join-Path $reportDir ($packageName + ".proof.json")

Write-Host "Running: moon prove $Package"
$oldPreference = $ErrorActionPreference
$ErrorActionPreference = "Continue"
& $moonCommand.Source prove $Package
$moonExit = $LASTEXITCODE
$ErrorActionPreference = $oldPreference

if ($moonExit -eq 0) {
    if (Test-Path -LiteralPath $reportPath) {
        $reportText = Get-Content -LiteralPath $reportPath -Raw -Encoding UTF8
        Write-Host $reportText
    }
    Write-Host "moon prove completed without the Windows path workaround."
    exit 0
}

$knownAnomaly = $false
if (Test-Path -LiteralPath $reportPath) {
    try {
        $failedReport = Get-Content -LiteralPath $reportPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($failedReport.result -eq "harness_error" -and
            $failedReport.message -like "*Unix.Unix_error*" -and
            $failedReport.message -like "*mkdir*") {
            $knownAnomaly = $true
        }
    } catch {
        $knownAnomaly = $false
    }
}
if (-not $knownAnomaly) {
    Write-Error "moon prove failed without the known Windows Why3 mkdir path anomaly; see output above."
    exit $moonExit
}

Write-Host "Known Windows Why3 verbatim-path anomaly detected; running equivalent moonc-prove workflow."

$mlwFile = Get-ChildItem -LiteralPath $reportDir -Filter "*.mlw" -File |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1
if (-not $mlwFile) {
    Write-Error "No generated .mlw file found under $reportDir"
    exit 1
}

$configPath = Join-Path $RepoRoot "_build\verif\why3.conf"
if (-not (Test-Path -LiteralPath $configPath)) {
    Write-Error "Generated Why3 config not found: $configPath"
    exit 1
}
$normalizedConfigPath = Join-Path $RepoRoot "_build\verif\why3.windows.conf"
$configText = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8
$normalizedConfig = $configText.Replace("//?/", "")
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($normalizedConfigPath, $normalizedConfig, $utf8NoBom)

$relativeMlw = $mlwFile.FullName.Substring($RepoRoot.Length + 1).Replace('\', '/')
$relativeReport = $reportPath.Substring($RepoRoot.Length + 1).Replace('\', '/')
$relativeConfig = "_build/verif/why3.windows.conf"
$preludeLoadPath = $preludeProof.Replace('\', '/')

$arguments = @(
    "-prove-whyml", $relativeMlw,
    "-proof-report-output-path", $relativeReport,
    "-why3-config", $relativeConfig,
    "-why3-loadpath", $preludeLoadPath,
    "-why3-loadpath", "_build/verif"
)

Write-Host ("Running: moonc-prove.exe " + ($arguments -join " "))
$ErrorActionPreference = "Continue"
& $mooncProveCommand.Source @arguments
$proveExit = $LASTEXITCODE
$ErrorActionPreference = $oldPreference

if ($proveExit -ne 0) {
    Write-Error "moonc-prove.exe failed with exit code $proveExit"
    exit $proveExit
}
if (-not (Test-Path -LiteralPath $reportPath)) {
    Write-Error "Proof report was not written: $reportPath"
    exit 1
}

$report = Get-Content -LiteralPath $reportPath -Raw -Encoding UTF8 | ConvertFrom-Json
$valid = [int]$report.summary.valid
$invalid = [int]$report.summary.invalid
$reportText = Get-Content -LiteralPath $reportPath -Raw -Encoding UTF8
Write-Host $reportText
if ($report.result -ne "success" -or $valid -lt 4 -or $invalid -ne 0) {
    Write-Error "Proof verification failed: result=$($report.result), valid=$valid, invalid=$invalid"
    exit 1
}
Write-Host "Proof verified via Windows workaround: $valid valid / $invalid invalid"
exit 0
