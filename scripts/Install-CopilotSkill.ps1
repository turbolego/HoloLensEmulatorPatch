param(
    [string]$DestinationDirectory = (Join-Path $env:USERPROFILE '.copilot\skills\hololens-1-emulator'),
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell 5.1.'
}

$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$source = Join-Path $root '.github\skills\hololens-1-emulator\SKILL.md'
$skill = Join-Path $DestinationDirectory 'SKILL.md'
$config = Join-Path $DestinationDirectory 'patch-root.txt'
if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
    throw "Skill source not found: $source"
}
if (-not $Force -and ((Test-Path -LiteralPath $skill) -or (Test-Path -LiteralPath $config))) {
    throw "Skill files already exist in $DestinationDirectory. Use -Force to replace them."
}
New-Item -ItemType Directory -Path $DestinationDirectory -Force | Out-Null
Copy-Item -LiteralPath $source -Destination $skill -Force
[IO.File]::WriteAllText($config, $root + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false)))
Write-Host "Installed personal Copilot skill in $DestinationDirectory"
