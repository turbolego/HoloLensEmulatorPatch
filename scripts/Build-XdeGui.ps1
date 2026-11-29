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
$xaml = Join-Path $repo 'gui\MainWindow.xaml'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
& $compiler /nologo /target:winexe /platform:x64 "/out:$output" "/resource:$xaml,MainWindow.xaml" `
    "/reference:$(Join-Path $framework 'WPF\PresentationFramework.dll')" `
    "/reference:$(Join-Path $framework 'WPF\PresentationCore.dll')" `
    "/reference:$(Join-Path $framework 'WPF\WindowsBase.dll')" `
    "/reference:$(Join-Path $framework 'System.Xaml.dll')" `
    $source
if ($LASTEXITCODE -ne 0) { throw 'WPF control panel build failed.' }
Write-Host "Built $output"
