param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Original', 'Patched')]
    [string]$Mode,
    [string]$OriginalDirectory = 'C:\Program Files (x86)\Windows Kits\10\Microsoft XDE\10.0.17763.0',
    [string]$PatchedDirectory = (Join-Path $env:LOCALAPPDATA 'Microsoft\HoloLensEmulatorPatch\Emulator'),
    [string]$ImagePath = 'C:\Program Files (x86)\Windows Kits\10\Emulation\HoloLens\10.0.17763.0\Flash.vhd',
    [ValidateRange(0, 300)]
    [int]$VhdAccessTimeoutSeconds = 60,
    [switch]$SkipPreflight
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell 5.1.'
}
if (-not (Get-Command Get-FileHash -ErrorAction SilentlyContinue)) {
    Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Utility\Microsoft.PowerShell.Utility.psd1')
}

Write-Output "Preflight: checking for an existing XDE process before launching $Mode."
$running = @(Get-Process -Name XDE -ErrorAction SilentlyContinue)
if ($running.Count -ne 0) {
    throw 'XDE is already running. Close it normally and wait for it to exit before switching modes.'
}
Write-Output 'Preflight passed: no XDE process is running.'

$directory = if ($Mode -eq 'Original') { $OriginalDirectory } else { $PatchedDirectory }
$exe = Join-Path $directory 'XDE.exe'
$wmi = Join-Path $directory 'Microsoft.Xde.Wmi.dll'
Write-Output "Preflight: checking XDE, WMI and VHD paths for $Mode mode."
foreach ($path in @($exe, $wmi, $ImagePath)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required file not found: $path"
    }
}
Write-Output 'Preflight passed: required files are present.'

if (-not $SkipPreflight) {
    Write-Output "Preflight: checking the HoloLens 1 Emulator VM state."
    try {
        $vm = Get-VM -Name 'HoloLens 1 Emulator' -ErrorAction Stop
        Write-Output "Preflight: VM state is $($vm.State)."
        if ($vm.State -ne 'Off') {
            throw "The 'HoloLens 1 Emulator' VM is $($vm.State). Stop it and close XDE before switching modes."
        }
    } catch [Microsoft.HyperV.PowerShell.VirtualizationException] {
        throw "Could not verify the 'HoloLens 1 Emulator' VM state: $($_.Exception.Message)"
    }
    Write-Output "Preflight: waiting up to $VhdAccessTimeoutSeconds seconds for exclusive VHD access."
    $vhdWait = [Diagnostics.Stopwatch]::StartNew()
    $waitingReported = $false
    while ($true) {
        try {
            $vhdStream = [IO.File]::Open($ImagePath, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
            $vhdStream.Dispose()
            Write-Output 'Preflight passed: exclusive VHD access acquired.'
            break
        } catch [IO.IOException] {
            $code = $_.Exception.HResult -band 0xFFFF
            if ($code -notin @(32, 33)) { throw }
            if ($vhdWait.Elapsed.TotalSeconds -ge $VhdAccessTimeoutSeconds) {
                throw "Timed out waiting for exclusive VHD access after $VhdAccessTimeoutSeconds seconds. Close other disk users or let security scans finish, then retry. VHD: $ImagePath. $($_.Exception.Message)"
            }
            if (-not $waitingReported) {
                Write-Host "Waiting up to $VhdAccessTimeoutSeconds seconds for exclusive VHD access (another process has the disk open): $ImagePath"
                $waitingReported = $true
            }
            Start-Sleep -Milliseconds 250
        }
    }
}

Write-Output "Preflight: validating the $Mode XDE toolchain."
$originalExeHash = '6FCCDC1FABBE36B4E376A6C94F7FCE486A3E2C668107FF6F420BD6838718214D'
$originalWmiHash = 'B475F9CD6D3804BF4767D5DC67B61E7BF3C8012C5FA5D285524091FA8B409E4D'
$exeHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
$wmiHash = (Get-FileHash -LiteralPath $wmi -Algorithm SHA256).Hash
if ($Mode -eq 'Original') {
    if ($exeHash -ne $originalExeHash -or $wmiHash -ne $originalWmiHash) {
        throw 'Original mode requires the inspected, unmodified XDE and WMI files.'
    }
} else {
    $helper = Join-Path $directory 'Xde.NetworkCompatibility.dll'
    if ($exeHash -eq $originalExeHash -or $wmiHash -eq $originalWmiHash -or
        -not (Test-Path -LiteralPath $helper -PathType Leaf)) {
        throw 'Patched mode requires the complete combined patched toolchain. Build it and run both regressions first.'
    }
}
Write-Output "Preflight passed: $Mode XDE toolchain validation succeeded."

$arguments = @(
    '/sku', 'HDE',
    '/name', '"HoloLens 1 Emulator"',
    '/vhd', ('"{0}"' -f $ImagePath),
    '/video', '1268x720',
    '/diagonalSize', '17',
    '/memsize', '2048',
    '/showName'
)
Write-Output "Launching $Mode XDE: $exe"
$process = Start-Process -FilePath $exe -ArgumentList $arguments -PassThru
Write-Host "Started $Mode XDE (PID $($process.Id)): $exe"
