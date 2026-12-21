param(
    [Parameter(Mandatory = $true)][string]$SourceDirectory,
    [Parameter(Mandatory = $true)][string]$DestinationDirectory,
    [Parameter(Mandatory = $true)][string]$CecilPath,
    [Parameter(Mandatory = $true)][string]$LogPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell 5.1.'
}

$utf8 = New-Object System.Text.UTF8Encoding($false)
try {
    [IO.Directory]::CreateDirectory((Split-Path -Parent $LogPath)) | Out-Null
    [IO.File]::WriteAllText($LogPath, [string]::Empty, $utf8)
    if (-not (Test-Path -LiteralPath $SourceDirectory -PathType Container)) {
        throw "Original XDE folder not found: $SourceDirectory"
    }
    if (-not (Test-Path -LiteralPath $CecilPath -PathType Leaf)) {
        throw "Mono.Cecil dependency not found: $CecilPath"
    }
    $repair = Join-Path $PSScriptRoot 'Repair-XdeNetwork.ps1'
    $cursorRepair = Join-Path $PSScriptRoot 'Repair-XdeCursor.ps1'
    foreach ($path in @($repair, $cursorRepair, (Join-Path $PSScriptRoot 'HostAddressLookup.cs'))) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Patch component not found: $path"
        }
    }
    if (Test-Path -LiteralPath $DestinationDirectory) {
        throw "Refusing to overwrite an existing destination: $DestinationDirectory. Choose a new patched XDE folder."
    }
    $parent = Split-Path -Parent ([IO.Path]::GetFullPath($DestinationDirectory))
    [IO.Directory]::CreateDirectory($parent) | Out-Null
    & $repair -SourceDirectory $SourceDirectory -DestinationDirectory $DestinationDirectory `
        -CecilPath $CecilPath -CursorRepairScript $cursorRepair *>&1 |
        ForEach-Object {
            [IO.File]::AppendAllText($LogPath, $_.ToString() + [Environment]::NewLine, $utf8)
            if ($_ -is [System.Management.Automation.ErrorRecord]) {
                throw $_.Exception
            }
        }
    foreach ($name in @('XDE.exe', 'Microsoft.Xde.Wmi.dll', 'Xde.NetworkCompatibility.dll')) {
        $output = Join-Path $DestinationDirectory $name
        if (-not (Test-Path -LiteralPath $output -PathType Leaf)) {
            throw "Patch build did not produce the required file: $output"
        }
    }
    [IO.File]::AppendAllText($LogPath, "Patched emulator build completed successfully.$([Environment]::NewLine)", $utf8)
} catch {
    [IO.File]::AppendAllText($LogPath, $_.ToString() + [Environment]::NewLine, $utf8)
    exit 1
}
exit 0
