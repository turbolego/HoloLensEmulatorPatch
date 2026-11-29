param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Original', 'Patched')]
    [string]$Mode,
    [string]$OriginalDirectory,
    [string]$PatchedDirectory,
    [Parameter(Mandatory = $true)][string]$ImagePath,
    [Parameter(Mandatory = $true)][string]$LogPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
try {
    $parameters = @{ Mode = $Mode; ImagePath = $ImagePath }
    $directoryParameter = if ($Mode -eq 'Original') { 'OriginalDirectory' } else { 'PatchedDirectory' }
    $directory = if ($Mode -eq 'Original') { $OriginalDirectory } else { $PatchedDirectory }
    if ([string]::IsNullOrWhiteSpace($directory)) {
        throw "$directoryParameter is required for $Mode mode."
    }
    $parameters[$directoryParameter] = $directory
    & (Join-Path $PSScriptRoot 'Start-Xde.ps1') @parameters *> $LogPath
} catch {
    [IO.File]::AppendAllText($LogPath, $_.ToString() + [Environment]::NewLine)
    exit 1
}
exit 0
