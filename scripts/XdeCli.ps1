param(
    [Parameter(Position = 0)]
    [ValidateSet('status', 'start')]
    [string]$Command = 'status',
    [string]$PatchedDirectory = (Join-Path $env:LOCALAPPDATA 'Microsoft\HoloLensEmulatorPatch\Emulator'),
    [string]$ImagePath = 'C:\Program Files (x86)\Windows Kits\10\Emulation\HoloLens\10.0.17763.0\Flash.vhd',
    [ValidateRange(0, 300)]
    [int]$VhdAccessTimeoutSeconds = 60
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell 5.1.'
}

if ($Command -eq 'start') {
    & (Join-Path $PSScriptRoot 'Start-Xde.ps1') -Mode Patched `
        -PatchedDirectory $PatchedDirectory -ImagePath $ImagePath `
        -VhdAccessTimeoutSeconds $VhdAccessTimeoutSeconds
    return
}

$exe = Join-Path $PatchedDirectory 'XDE.exe'
$fullExe = [IO.Path]::GetFullPath($exe)
$processes = @(Get-CimInstance -ClassName Win32_Process -Filter "Name = 'XDE.exe'" -ErrorAction Stop | ForEach-Object {
    $path = $_.ExecutablePath
    $matchesPatch = if ([string]::IsNullOrWhiteSpace($path)) {
        $null
    } else {
        [string]::Equals([IO.Path]::GetFullPath($path), $fullExe, [StringComparison]::OrdinalIgnoreCase)
    }
    [pscustomobject]@{
        ProcessId = $_.ProcessId
        ExecutablePath = $path
        IsPatched = $matchesPatch
    }
})
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$status = [pscustomobject]@{
    IsAdministrator = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    PatchedDirectory = $PatchedDirectory
    PatchedExe = $exe
    PatchedExeExists = Test-Path -LiteralPath $exe -PathType Leaf
    PatchedWmiExists = Test-Path -LiteralPath (Join-Path $PatchedDirectory 'Microsoft.Xde.Wmi.dll') -PathType Leaf
    NetworkHelperExists = Test-Path -LiteralPath (Join-Path $PatchedDirectory 'Xde.NetworkCompatibility.dll') -PathType Leaf
    ImagePath = $ImagePath
    ImageExists = Test-Path -LiteralPath $ImagePath -PathType Leaf
    Processes = $processes
}
$status | ConvertTo-Json -Depth 4
