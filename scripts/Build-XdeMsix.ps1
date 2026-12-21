param(
    [string]$IdentityName = 'HoloLensEmulatorControl.LocalDraft',
    [string]$Publisher = 'CN=HoloLensEmulatorPatchLocalDraft',
    [string]$PublisherDisplayName = 'Local Draft - Replace with Store Publisher',
    [string]$DisplayName = 'HoloLens Emulator Control (Local Draft)',
    [ValidatePattern('^\d+\.\d+\.\d+\.\d+$')]
    [string]$Version = '1.0.0.0',
    [switch]$StoreSubmission
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell 5.1.'
}

$identityWasProvided = $PSBoundParameters.ContainsKey('IdentityName')
$publisherWasProvided = $PSBoundParameters.ContainsKey('Publisher')
$publisherDisplayWasProvided = $PSBoundParameters.ContainsKey('PublisherDisplayName')
$displayNameWasProvided = $PSBoundParameters.ContainsKey('DisplayName')
if ($StoreSubmission -and
    (-not $identityWasProvided -or -not $publisherWasProvided -or -not $publisherDisplayWasProvided -or -not $displayNameWasProvided)) {
    throw 'StoreSubmission requires IdentityName, Publisher, PublisherDisplayName, and DisplayName from the reserved Partner Center product identity and Store listing.'
}
if ($IdentityName -notmatch '^[A-Za-z0-9][A-Za-z0-9.]{2,49}$') {
    throw 'IdentityName must be a valid package identity from Partner Center.'
}
if ([string]::IsNullOrWhiteSpace($Publisher) -or [string]::IsNullOrWhiteSpace($PublisherDisplayName)) {
    throw 'Publisher and PublisherDisplayName must be provided.'
}

$repo = Split-Path -Parent $PSScriptRoot
$artifacts = Join-Path $repo 'artifacts'
$executable = Join-Path $artifacts 'HoloLensEmulatorGui.exe'
$guiBuild = Join-Path $PSScriptRoot 'Build-XdeGui.ps1'
& $guiBuild
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $executable -PathType Leaf)) {
    throw 'The WPF control panel did not build.'
}

$sdkRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
$sdkDirectory = Get-ChildItem -LiteralPath $sdkRoot -Directory |
    Where-Object { $_.Name -match '^10\.\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'x64\makeappx.exe') } |
    Select-Object -First 1
if ($null -eq $sdkDirectory) { throw "Windows SDK MakeAppx.exe was not found under $sdkRoot." }
$makeAppx = Join-Path $sdkDirectory.FullName 'x64\makeappx.exe'
$stage = Join-Path $artifacts ('msix-stage-' + [guid]::NewGuid().ToString('N'))
$packageDirectory = Join-Path $artifacts 'store-package'
$packageName = if ($StoreSubmission) { 'HoloLensEmulatorControl.msix' } else { 'HoloLensEmulatorControl-LocalDraft.msix' }
$package = Join-Path $packageDirectory $packageName

try {
    New-Item -ItemType Directory -Path $stage,$packageDirectory -Force | Out-Null
    Copy-Item -LiteralPath $executable -Destination $stage
    $scriptDirectory = Join-Path $stage 'scripts'
    New-Item -ItemType Directory -Path $scriptDirectory | Out-Null
    foreach ($scriptName in @(
        'Start-Xde.ps1',
        'Invoke-XdeLaunch.ps1',
        'Invoke-XdeBuild.ps1',
        'Repair-XdeNetwork.ps1',
        'Repair-XdeCursor.ps1',
        'HostAddressLookup.cs',
        'Install-CopilotSkill.ps1',
        'XdeCli.ps1'
    )) {
        Copy-Item -LiteralPath (Join-Path $repo ('scripts\' + $scriptName)) -Destination $scriptDirectory
    }
    $toolDirectory = Join-Path $stage 'tools'
    New-Item -ItemType Directory -Path $toolDirectory | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo 'tools\Mono.Cecil.dll') -Destination $toolDirectory
    Copy-Item -LiteralPath (Join-Path $repo 'tools\Mono.Cecil.LICENSE.txt') -Destination $toolDirectory
    $skillSourceDirectory = Join-Path $repo '.github\skills\hololens-1-emulator'
    $stageSkillDirectory = Join-Path $stage '.github\skills\hololens-1-emulator'
    New-Item -ItemType Directory -Path $stageSkillDirectory | Out-Null
    Copy-Item -LiteralPath (Join-Path $skillSourceDirectory 'SKILL.md') -Destination $stageSkillDirectory
    Copy-Item -LiteralPath (Join-Path $artifacts 'Themes') -Destination $stage -Recurse
    $assets = Join-Path $stage 'Assets'
    New-Item -ItemType Directory -Path $assets | Out-Null
    $sourceAssets = Join-Path $repo 'packaging\Assets'
    $pngAssets = Get-ChildItem -LiteralPath $sourceAssets -Filter '*.png' -File
    if ($pngAssets.Count -eq 0) { throw "No PNG package assets were found in $sourceAssets." }
    $pngAssets | Copy-Item -Destination $assets
    foreach ($logo in @(
        @{ Source = 'StoreLogo.scale-100.png'; Target = 'StoreLogo.png' },
        @{ Source = 'Square44x44Logo.scale-100.png'; Target = 'Square44x44Logo.png' },
        @{ Source = 'Square150x150Logo.scale-100.png'; Target = 'Square150x150Logo.png' },
        @{ Source = 'Wide310x150Logo.scale-100.png'; Target = 'Wide310x150Logo.png' }
    )) {
        $sourceLogo = Join-Path $assets $logo.Source
        if (-not (Test-Path -LiteralPath $sourceLogo -PathType Leaf)) {
            throw "Required package logo is missing: $sourceLogo"
        }
        Copy-Item -LiteralPath $sourceLogo -Destination (Join-Path $assets $logo.Target) -Force
    }

    $manifestPath = Join-Path $stage 'AppxManifest.xml'
    $manifest = New-Object Xml.XmlDocument
    $manifest.PreserveWhitespace = $true
    $manifest.Load((Join-Path $repo 'packaging\AppxManifest.xml'))
    $namespaces = New-Object Xml.XmlNamespaceManager($manifest.NameTable)
    $namespaces.AddNamespace('f', 'http://schemas.microsoft.com/appx/manifest/foundation/windows10')
    $namespaces.AddNamespace('u', 'http://schemas.microsoft.com/appx/manifest/uap/windows10')
    $identityNode = $manifest.SelectSingleNode('/f:Package/f:Identity', $namespaces)
    $identityNode.SetAttribute('Name', $IdentityName)
    $identityNode.SetAttribute('Publisher', $Publisher)
    $identityNode.SetAttribute('Version', $Version)
    $manifest.SelectSingleNode('/f:Package/f:Properties/f:PublisherDisplayName', $namespaces).InnerText = $PublisherDisplayName
    $manifest.SelectSingleNode('/f:Package/f:Properties/f:DisplayName', $namespaces).InnerText = $DisplayName
    $manifest.SelectSingleNode('/f:Package/f:Applications/f:Application/u:VisualElements', $namespaces).SetAttribute(
        'DisplayName', $DisplayName)
    $manifest.Save($manifestPath)

    if (Test-Path -LiteralPath $package) { Remove-Item -LiteralPath $package -Force }
    & $makeAppx pack /d $stage /p $package /o
    if ($LASTEXITCODE -ne 0) { throw "MakeAppx failed with exit code $LASTEXITCODE." }
    Write-Host "Built unsigned MSIX: $package"
    if (-not $StoreSubmission) {
        Write-Warning 'This local draft uses a placeholder package identity. It is not installable or uploadable to Partner Center until rebuilt with your reserved Store identity.'
    } else {
        Write-Host 'The Store submission package uses the provided Partner Center identity. Microsoft Store signs it during submission.'
    }
} finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
