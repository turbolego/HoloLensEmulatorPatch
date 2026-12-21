param(
    [string]$PackagePath,
    [string]$ExpectedIdentityName = 'HoloLensEmulatorControl.LocalDraft',
    [string]$ExpectedPublisher,
    [string]$ExpectedPublisherDisplayName,
    [string]$ExpectedDisplayName,
    [string]$ExpectedVersion
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this test with Windows PowerShell 5.1.'
}

$repo = Split-Path -Parent $PSScriptRoot
$package = if ([string]::IsNullOrWhiteSpace($PackagePath)) {
    Join-Path $repo 'artifacts\store-package\HoloLensEmulatorControl-LocalDraft.msix'
} else { $PackagePath }
if (-not (Test-Path -LiteralPath $package -PathType Leaf)) {
    throw "Build the MSIX before running this test: $package"
}
$sdkRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
$sdkDirectory = Get-ChildItem -LiteralPath $sdkRoot -Directory |
    Where-Object { $_.Name -match '^10\.\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'x64\makeappx.exe') } |
    Select-Object -First 1
if ($null -eq $sdkDirectory) { throw 'Windows SDK MakeAppx.exe was not found.' }
$makeAppx = Join-Path $sdkDirectory.FullName 'x64\makeappx.exe'
$unpacked = Join-Path (Split-Path -Parent $package) ('test-unpack-' + [guid]::NewGuid().ToString('N'))
try {
    & $makeAppx unpack /p $package /d $unpacked
    if ($LASTEXITCODE -ne 0) { throw "MakeAppx unpack failed with exit code $LASTEXITCODE." }
    [xml]$manifest = Get-Content -LiteralPath (Join-Path $unpacked 'AppxManifest.xml') -Raw
    $ns = New-Object Xml.XmlNamespaceManager($manifest.NameTable)
    $ns.AddNamespace('f', 'http://schemas.microsoft.com/appx/manifest/foundation/windows10')
    $ns.AddNamespace('u', 'http://schemas.microsoft.com/appx/manifest/uap/windows10')
    $ns.AddNamespace('u10', 'http://schemas.microsoft.com/appx/manifest/uap/windows10/10')
    $ns.AddNamespace('r', 'http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities')
    $identity = $manifest.SelectSingleNode('/f:Package/f:Identity', $ns)
    if ($identity.GetAttribute('Name') -ne $ExpectedIdentityName -or
        $identity.GetAttribute('ProcessorArchitecture') -ne 'x64') {
        throw 'Package identity or architecture is incorrect.'
    }
    if ($ExpectedPublisher -and $identity.GetAttribute('Publisher') -ne $ExpectedPublisher) {
        throw 'Package publisher does not match the expected Store publisher.'
    }
    if ($ExpectedVersion -and $identity.GetAttribute('Version') -ne $ExpectedVersion) {
        throw 'Package version does not match the requested Store version.'
    }
    if ($ExpectedPublisherDisplayName -and
        $manifest.SelectSingleNode('/f:Package/f:Properties/f:PublisherDisplayName', $ns).InnerText -ne $ExpectedPublisherDisplayName) {
        throw 'Package publisher display name does not match the expected Store publisher.'
    }
    if ($ExpectedDisplayName -and
        ($manifest.SelectSingleNode('/f:Package/f:Properties/f:DisplayName', $ns).InnerText -ne $ExpectedDisplayName -or
         $manifest.SelectSingleNode('/f:Package/f:Applications/f:Application/u:VisualElements', $ns).GetAttribute('DisplayName') -ne $ExpectedDisplayName)) {
        throw 'Package display name does not match the reserved Store app name.'
    }
    if ($manifest.SelectSingleNode('/f:Package/f:Applications/f:Application/u:VisualElements', $ns).GetAttribute('BackgroundColor') -ne '#0F1B3D') {
        throw 'Package tile background color does not match the supplied icon artwork.'
    }
    if ($null -eq $manifest.SelectSingleNode('/f:Package/f:Applications/f:Application[@Executable="HoloLensEmulatorGui.exe"][@u10:RuntimeBehavior="packagedClassicApp"][@u10:TrustLevel="mediumIL"]', $ns)) {
        throw 'Manifest does not declare the WPF app as a full-trust desktop application.'
    }
    if ($null -eq $manifest.SelectSingleNode('/f:Package/f:Capabilities/r:Capability[@Name="runFullTrust"]', $ns)) {
        throw 'The packaged desktop app is missing the runFullTrust capability.'
    }
    foreach ($path in @(
        'HoloLensEmulatorGui.exe',
        'scripts\Start-Xde.ps1',
        'scripts\Invoke-XdeLaunch.ps1',
        'scripts\Invoke-XdeBuild.ps1',
        'scripts\Repair-XdeNetwork.ps1',
        'scripts\Repair-XdeCursor.ps1',
        'scripts\HostAddressLookup.cs',
        'scripts\Install-CopilotSkill.ps1',
        'scripts\XdeCli.ps1',
        'tools\Mono.Cecil.dll',
        'tools\Mono.Cecil.LICENSE.txt',
        '.github\skills\hololens-1-emulator\SKILL.md',
        'Themes\Light.xaml',
        'Themes\Dark.xaml',
        'Themes\Y2K.xaml',
        'Themes\Controls.xaml',
        'Assets\StoreLogo.png',
        'Assets\Square44x44Logo.png',
        'Assets\Square150x150Logo.png',
        'Assets\Wide310x150Logo.png',
        'Assets\Square44x44Logo.targetsize-16.png',
        'Assets\Square44x44Logo.targetsize-24.png',
        'Assets\StoreListing-1080.png',
        'Assets\app-icon-A.png'
    )) {
        if (-not (Test-Path -LiteralPath (Join-Path $unpacked $path) -PathType Leaf)) {
            throw "Package payload is missing: $path"
        }
    }
    Add-Type -AssemblyName System.Drawing
    foreach ($image in @(
        @{ Name = 'StoreLogo.png'; Width = 50; Height = 50 },
        @{ Name = 'Square44x44Logo.png'; Width = 44; Height = 44 },
        @{ Name = 'Square150x150Logo.png'; Width = 150; Height = 150 },
        @{ Name = 'Wide310x150Logo.png'; Width = 310; Height = 150 },
        @{ Name = 'Square44x44Logo.targetsize-16.png'; Width = 16; Height = 16 },
        @{ Name = 'Square44x44Logo.targetsize-24.png'; Width = 24; Height = 24 },
        @{ Name = 'StoreListing-1080.png'; Width = 1080; Height = 1080 },
        @{ Name = 'app-icon-A.png'; Width = 1080; Height = 1080 }
    )) {
        $bitmap = [Drawing.Image]::FromFile((Join-Path $unpacked ('Assets\' + $image.Name)))
        try {
            if ($bitmap.Width -ne $image.Width -or $bitmap.Height -ne $image.Height) {
                throw "Incorrect dimensions for $($image.Name)."
            }
        } finally { $bitmap.Dispose() }
    }
    if (Test-Path -LiteralPath (Join-Path $unpacked 'AppxSignature.p7x')) {
        throw 'The draft should remain unsigned; Microsoft Store signs the submitted package.'
    }
    Write-Host 'PASS: MSIX archive, manifest, x64 full-trust app, scripts and logo assets.'
    if ($ExpectedIdentityName -eq 'HoloLensEmulatorControl.LocalDraft') {
        Write-Warning 'This is a placeholder-identity draft. It is not installable or ready to upload to Partner Center.'
    }
} finally {
    if (Test-Path -LiteralPath $unpacked) { Remove-Item -LiteralPath $unpacked -Recurse -Force }
}

$buildScript = Join-Path $PSScriptRoot 'Build-XdeMsix.ps1'
$storeGateFailed = $false
try { & $buildScript -StoreSubmission } catch { $storeGateFailed = $_.Exception.Message -like '*requires IdentityName*' }
if (-not $storeGateFailed) {
    throw 'StoreSubmission must require the actual Partner Center identity.'
}
Write-Host 'PASS: Store build requires Partner Center identity values.'
