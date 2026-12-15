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
$utf8 = New-Object System.Text.UTF8Encoding($false)
try {
    [IO.File]::WriteAllText($LogPath, [string]::Empty, $utf8)
    $parameters = @{ Mode = $Mode; ImagePath = $ImagePath }
    $directoryParameter = if ($Mode -eq 'Original') { 'OriginalDirectory' } else { 'PatchedDirectory' }
    $directory = if ($Mode -eq 'Original') { $OriginalDirectory } else { $PatchedDirectory }
    if ([string]::IsNullOrWhiteSpace($directory)) {
        throw "$directoryParameter is required for $Mode mode."
    }
    $parameters[$directoryParameter] = $directory
    & (Join-Path $PSScriptRoot 'Start-Xde.ps1') @parameters *>&1 |
        ForEach-Object {
            [IO.File]::AppendAllText($LogPath, $_.ToString() + [Environment]::NewLine, $utf8)
        }
} catch {
    [IO.File]::AppendAllText($LogPath, $_.ToString() + [Environment]::NewLine, $utf8)
    exit 1
}
exit 0
