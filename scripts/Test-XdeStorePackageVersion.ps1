$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$resolver = Join-Path $PSScriptRoot 'Resolve-XdeStorePackageVersion.ps1'

$automatic = & $resolver -StoreVersions @('1.0.3.0', '1.0.4.0', '1.0.4.0')
if ($automatic -ne '1.0.5.0') {
    throw "Expected 1.0.5.0 after the highest Store version, got $automatic."
}

$revisionCarry = & $resolver -StoreVersions @('1.0.4.9')
if ($revisionCarry -ne '1.0.5.0') {
    throw "Expected a revision reset to 1.0.5.0, got $revisionCarry."
}

$buildCarry = & $resolver -StoreVersions @('1.0.65535.0')
if ($buildCarry -ne '1.1.0.0') {
    throw "Expected a build overflow to 1.1.0.0, got $buildCarry."
}

$explicit = & $resolver -Version '2.3.4.0'
if ($explicit -ne '2.3.4.0') {
    throw "Explicit package version changed unexpectedly: $explicit."
}

foreach ($invalid in @(
    @{ Version = '1.0.1.1'; StoreVersions = @() },
    @{ Version = '1.0.65536.0'; StoreVersions = @() },
    @{ Version = ''; StoreVersions = @() },
    @{ Version = ''; StoreVersions = @('1.0.bad.0') }
)) {
    $failed = $false
    try {
        $null = & $resolver -Version $invalid.Version -StoreVersions $invalid.StoreVersions
    } catch {
        $failed = $true
    }
    if (-not $failed) {
        throw 'The Store package version resolver accepted invalid or unavailable version data.'
    }
}

Write-Host 'PASS: automatic, explicit, overflow, and invalid Store package versions.'
