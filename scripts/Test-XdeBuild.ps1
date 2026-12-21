$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this test with Windows PowerShell 5.1.'
}

$repo = Split-Path -Parent $PSScriptRoot
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('xde-build-' + [guid]::NewGuid().ToString('N'))
$fixtureScripts = Join-Path $fixture 'scripts'
$source = Join-Path $fixture 'original XDE'
$destination = Join-Path $fixture 'patched XDE'
$cecil = Join-Path $fixture 'Mono.Cecil.dll'
$helper = Join-Path $fixtureScripts 'Invoke-XdeBuild.ps1'
$log = Join-Path $fixture 'build.log'
$powerShell = Join-Path $PSHOME 'powershell.exe'

try {
    New-Item -ItemType Directory -Path $fixtureScripts,$source | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo 'scripts\Invoke-XdeBuild.ps1') -Destination $helper
    Set-Content -LiteralPath (Join-Path $fixtureScripts 'Repair-XdeCursor.ps1') -Value '# mock dependency'
    Set-Content -LiteralPath (Join-Path $fixtureScripts 'HostAddressLookup.cs') -Value '// mock dependency'
    Set-Content -LiteralPath $cecil -Value 'mock dependency'
    @'
param([string]$SourceDirectory, [string]$DestinationDirectory, [string]$CecilPath, [string]$CursorRepairScript)
if (-not (Test-Path -LiteralPath $SourceDirectory -PathType Container)) { throw 'Source path was not forwarded.' }
if (-not (Test-Path -LiteralPath $CecilPath -PathType Leaf)) { throw 'Cecil path was not forwarded.' }
if (-not (Test-Path -LiteralPath $CursorRepairScript -PathType Leaf)) { throw 'Cursor repair path was not forwarded.' }
New-Item -ItemType Directory -Path $DestinationDirectory | Out-Null
foreach ($name in @('XDE.exe', 'Microsoft.Xde.Wmi.dll', 'Xde.NetworkCompatibility.dll')) {
    Set-Content -LiteralPath (Join-Path $DestinationDirectory $name) -Value 'mock patched output'
}
Write-Output 'Mock patch pipeline completed.'
'@ | Set-Content -LiteralPath (Join-Path $fixtureScripts 'Repair-XdeNetwork.ps1')

    $arguments = @(
        '-NoProfile', '-NonInteractive', '-File', $helper,
        '-SourceDirectory', $source,
        '-DestinationDirectory', $destination,
        '-CecilPath', $cecil,
        '-LogPath', $log
    )
    & $powerShell @arguments
    if ($LASTEXITCODE -ne 0) { throw "Build wrapper failed with exit code $LASTEXITCODE." }
    if ((Get-Content -LiteralPath $log -Raw -Encoding UTF8) -notlike '*Mock patch pipeline completed*completed successfully*') {
        throw 'Build wrapper did not preserve progress and success output in its log.'
    }
    foreach ($name in @('XDE.exe', 'Microsoft.Xde.Wmi.dll', 'Xde.NetworkCompatibility.dll')) {
        if (-not (Test-Path -LiteralPath (Join-Path $destination $name) -PathType Leaf)) {
            throw "Build wrapper did not verify required output: $name"
        }
    }
    Write-Host 'PASS: build wrapper forwards paths, streams logs, and verifies the patched files.'

    $failureDestination = Join-Path $fixture 'failed patched XDE'
    $failureLog = Join-Path $fixture 'failed-build.log'
    Set-Content -LiteralPath (Join-Path $fixtureScripts 'Repair-XdeNetwork.ps1') `
        -Value "throw 'Mock patch failure.'"
    $failureArguments = @($arguments)
    $failureArguments[7] = $failureDestination
    $failureArguments[11] = $failureLog
    & $powerShell @failureArguments
    if ($LASTEXITCODE -eq 0 -or
        (Get-Content -LiteralPath $failureLog -Raw -Encoding UTF8) -notlike '*Mock patch failure*') {
        throw 'Build wrapper did not return and log a patch-pipeline failure.'
    }
    Write-Host 'PASS: patch-pipeline failures are returned and preserved in the activity log.'

    $sentinel = Join-Path $destination 'keep.txt'
    Set-Content -LiteralPath $sentinel -Value 'must not be overwritten'
    & $powerShell @arguments
    if ($LASTEXITCODE -eq 0 -or (Get-Content -LiteralPath $sentinel -Raw).Trim() -ne 'must not be overwritten') {
        throw 'Build wrapper accepted an existing destination or changed its contents.'
    }
    if ((Get-Content -LiteralPath $log -Raw -Encoding UTF8) -notlike '*Refusing to overwrite an existing destination*') {
        throw 'Build wrapper did not report the existing-destination refusal.'
    }
    Write-Host 'PASS: existing patched destinations are refused without modifying user files.'
} finally {
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
}
