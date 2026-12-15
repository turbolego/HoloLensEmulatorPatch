$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this test with Windows PowerShell 5.1.'
}
Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility

$global:XdeLauncherTest = @{
    Original = 'C:\XDE test\Original'
    Patched = 'C:\XDE test\Patched'
    Image = 'C:\XDE test\Flash.vhd'
    Running = $false
    HelperExists = $true
    Launch = $null
}

function Get-Process {
    param($Name, $ErrorAction)
    if ($global:XdeLauncherTest.Running) { [pscustomobject]@{ Id = 42 } }
}
function Test-Path {
    param($LiteralPath, $PathType)
    if ($LiteralPath -eq (Join-Path $global:XdeLauncherTest.Patched 'Xde.NetworkCompatibility.dll')) {
        return $global:XdeLauncherTest.HelperExists
    }
    return $LiteralPath -in @(
        (Join-Path $global:XdeLauncherTest.Original 'XDE.exe'),
        (Join-Path $global:XdeLauncherTest.Original 'Microsoft.Xde.Wmi.dll'),
        (Join-Path $global:XdeLauncherTest.Patched 'XDE.exe'),
        (Join-Path $global:XdeLauncherTest.Patched 'Microsoft.Xde.Wmi.dll'),
        $global:XdeLauncherTest.Image
    )
}
function Get-FileHash {
    param($LiteralPath, $Algorithm)
    $hash = if ($LiteralPath -eq (Join-Path $global:XdeLauncherTest.Original 'XDE.exe')) {
        '6FCCDC1FABBE36B4E376A6C94F7FCE486A3E2C668107FF6F420BD6838718214D'
    } elseif ($LiteralPath -eq (Join-Path $global:XdeLauncherTest.Original 'Microsoft.Xde.Wmi.dll')) {
        'B475F9CD6D3804BF4767D5DC67B61E7BF3C8012C5FA5D285524091FA8B409E4D'
    } else {
        'MODIFIED'
    }
    [pscustomobject]@{ Hash = $hash }
}
function Start-Process {
    param($FilePath, $ArgumentList, [switch]$PassThru)
    $global:XdeLauncherTest.Launch = @{ FilePath = $FilePath; Arguments = @($ArgumentList) }
    [pscustomobject]@{ Id = 1234 }
}
function Get-VM {
    param($Name, $ErrorAction)
    [pscustomobject]@{ State = 'Off' }
}
function Assert-Failure {
    param([scriptblock]$Action, [string]$Message)
    $global:XdeLauncherTest.Launch = $null
    $failure = $null
    try { & $Action } catch { $failure = $_ }
    if ($null -eq $failure -or $failure.Exception.Message -notlike "*$Message*") {
        throw "Expected failure containing '$Message'."
    }
    if ($null -ne $global:XdeLauncherTest.Launch) { throw 'A rejected launch started XDE.' }
}

$launcher = Join-Path $PSScriptRoot 'Start-Xde.ps1'
$expectedArguments = @(
    '/sku', 'HDE', '/name', '"HoloLens 1 Emulator"',
    '/vhd', ('"{0}"' -f $global:XdeLauncherTest.Image), '/video', '1268x720',
    '/diagonalSize', '17', '/memsize', '2048', '/showName'
)
foreach ($mode in @('Original', 'Patched')) {
    & $launcher -Mode $mode -OriginalDirectory $global:XdeLauncherTest.Original `
        -PatchedDirectory $global:XdeLauncherTest.Patched -ImagePath $global:XdeLauncherTest.Image -SkipPreflight
    $directory = if ($mode -eq 'Original') { $global:XdeLauncherTest.Original } else { $global:XdeLauncherTest.Patched }
    if ($global:XdeLauncherTest.Launch.FilePath -ne (Join-Path $directory 'XDE.exe') -or
        ($global:XdeLauncherTest.Launch.Arguments -join '|') -ne ($expectedArguments -join '|')) {
        throw "Incorrect executable or arguments for $mode mode."
    }
}

$global:XdeLauncherTest.Running = $true
Assert-Failure { & $launcher -Mode Patched -SkipPreflight } 'XDE is already running'
$global:XdeLauncherTest.Running = $false
Assert-Failure {
    & $launcher -Mode Original -OriginalDirectory $global:XdeLauncherTest.Patched -ImagePath $global:XdeLauncherTest.Image -SkipPreflight
} 'unmodified XDE'
Assert-Failure {
    & $launcher -Mode Patched -PatchedDirectory $global:XdeLauncherTest.Original -ImagePath $global:XdeLauncherTest.Image -SkipPreflight
} 'complete combined patched toolchain'
$global:XdeLauncherTest.HelperExists = $false
Assert-Failure {
    & $launcher -Mode Patched -PatchedDirectory $global:XdeLauncherTest.Patched -ImagePath $global:XdeLauncherTest.Image -SkipPreflight
} 'complete combined patched toolchain'
Assert-Failure {
    & $launcher -Mode Original -OriginalDirectory $global:XdeLauncherTest.Original -ImagePath 'C:\missing\Flash.vhd' -SkipPreflight
} 'Required file not found'

$disk = Join-Path ([IO.Path]::GetTempPath()) ('xde-launcher-' + [guid]::NewGuid().ToString('N') + '.vhd')
$global:XdeLauncherTest.Image = $disk
$global:XdeLauncherTest.HelperExists = $true
$global:XdeLauncherTest.DiskLock = $null
try {
    [IO.File]::WriteAllText($disk, 'test disk')
    $global:XdeLauncherTest.DiskLock = [IO.File]::Open($disk, [IO.FileMode]::Open,
        [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    Assert-Failure {
        & $launcher -Mode Patched -PatchedDirectory $global:XdeLauncherTest.Patched `
            -ImagePath $disk -VhdAccessTimeoutSeconds 0
    } 'exclusive VHD access'
    function Start-Sleep {
        param($Milliseconds)
        $global:XdeLauncherTest.DiskLock.Dispose()
        $global:XdeLauncherTest.DiskLock = $null
    }
    $preflightOutput = & $launcher -Mode Patched -PatchedDirectory $global:XdeLauncherTest.Patched `
        -ImagePath $disk -VhdAccessTimeoutSeconds 2
    if ($null -ne $global:XdeLauncherTest.DiskLock -or $null -eq $global:XdeLauncherTest.Launch) {
        throw 'The launcher did not wait for the shared reader to release the disk.'
    }
    $preflightText = $preflightOutput -join "`n"
    foreach ($message in @(
        'Preflight passed: no XDE process is running.',
        'Preflight passed: required files are present.',
        'Preflight: VM state is Off.',
        'Preflight passed: exclusive VHD access acquired.',
        'Preflight passed: Patched XDE toolchain validation succeeded.'
    )) {
        if ($preflightText -notlike "*$message*") {
            throw "Launcher did not report the expected preflight step: $message"
        }
    }
    Write-Host 'PASS: exclusive VHD preflight rejects shared readers and waits for lock release.'
} finally {
    if ($null -ne $global:XdeLauncherTest.DiskLock) { $global:XdeLauncherTest.DiskLock.Dispose() }
    [IO.File]::Delete($disk)
}
Write-Host 'PASS: both modes, launch arguments and rejected launches.'
