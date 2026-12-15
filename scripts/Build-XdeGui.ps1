$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell 5.1.'
}

$repo = Split-Path -Parent $PSScriptRoot
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$compiler = Join-Path $framework 'csc.exe'
$outputDirectory = Join-Path $repo 'artifacts'
$output = Join-Path $outputDirectory 'HoloLensEmulatorGui.exe'
$source = Join-Path $repo 'gui\EmulatorControl.cs'
$themeSupport = Join-Path $repo 'gui\ThemeSupport.cs'
$chiptune = Join-Path $repo 'gui\Chiptune.cs'
$xaml = Join-Path $repo 'gui\MainWindow.xaml'
$themeSourceDirectory = Join-Path $repo 'gui\Themes'
$themeOutputDirectory = Join-Path $outputDirectory 'Themes'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
& $compiler /nologo /target:winexe /platform:x64 "/out:$output" "/resource:$xaml,MainWindow.xaml" `
    "/reference:$(Join-Path $framework 'WPF\PresentationFramework.dll')" `
    "/reference:$(Join-Path $framework 'WPF\PresentationCore.dll')" `
    "/reference:$(Join-Path $framework 'WPF\WindowsBase.dll')" `
    "/reference:$(Join-Path $framework 'System.Xaml.dll')" `
    $source $themeSupport $chiptune
if ($LASTEXITCODE -ne 0) { throw 'WPF control panel build failed.' }
if (-not (Test-Path -LiteralPath $themeSourceDirectory -PathType Container)) {
    throw "Theme resources were not found: $themeSourceDirectory"
}
if (Test-Path -LiteralPath $themeOutputDirectory) {
    Remove-Item -LiteralPath $themeOutputDirectory -Recurse -Force
}
Copy-Item -LiteralPath $themeSourceDirectory -Destination $themeOutputDirectory -Recurse
Write-Host "Built $output"
