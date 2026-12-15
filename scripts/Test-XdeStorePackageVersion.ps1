$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$resolver = Join-Path $PSScriptRoot 'Resolve-XdeStorePackageVersion.ps1'

$automatic = & $resolver -CurrentVersion '1.0.4.0'
if ($automatic -ne '1.0.5.0') {
    throw "Expected 1.0.5.0 after manifest version 1.0.4.0, got $automatic."
}

$explicit = & $resolver -Version '2.3.4.0' -CurrentVersion '1.0.4.0'
if ($explicit -ne '2.3.4.0') {
    throw "Explicit package version changed unexpectedly: $explicit."
}

foreach ($invalid in @(
    @{ Version = '1.0.1.1'; CurrentVersion = '1.0.0.0' },
    @{ Version = '1.0.65536.0'; CurrentVersion = '1.0.0.0' },
    @{ Version = '1.0.0.0'; CurrentVersion = '1.0.0.0' },
    @{ Version = ''; CurrentVersion = '1.0.65535.0' },
    @{ Version = ''; CurrentVersion = 'invalid' }
)) {
    $failed = $false
    try {
        $null = & $resolver -Version $invalid.Version -CurrentVersion $invalid.CurrentVersion
    } catch {
        $failed = $true
    }
    if (-not $failed) {
        throw 'The Store package version resolver accepted invalid or unavailable version data.'
    }
}

Write-Host 'PASS: manifest auto-increment, explicit, overflow, and invalid package versions.'
