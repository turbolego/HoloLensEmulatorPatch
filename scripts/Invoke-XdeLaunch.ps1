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
$logLines = New-Object 'System.Collections.Generic.List[string]'
$utf8 = New-Object System.Text.UTF8Encoding($false)
try {
    $parameters = @{ Mode = $Mode; ImagePath = $ImagePath }
    $directoryParameter = if ($Mode -eq 'Original') { 'OriginalDirectory' } else { 'PatchedDirectory' }
    $directory = if ($Mode -eq 'Original') { $OriginalDirectory } else { $PatchedDirectory }
    if ([string]::IsNullOrWhiteSpace($directory)) {
        throw "$directoryParameter is required for $Mode mode."
    }
    $parameters[$directoryParameter] = $directory
    & (Join-Path $PSScriptRoot 'Start-Xde.ps1') @parameters *>&1 |
        ForEach-Object { $logLines.Add($_.ToString()) }
    [IO.File]::WriteAllLines($LogPath, $logLines.ToArray(), $utf8)
} catch {
    $logLines.Add($_.ToString())
    [IO.File]::WriteAllLines($LogPath, $logLines.ToArray(), $utf8)
    exit 1
}
exit 0
