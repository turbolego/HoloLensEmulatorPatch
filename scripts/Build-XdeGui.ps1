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
$iconFile = Join-Path $outputDirectory 'HoloLensEmulatorGui.ico'
$themeSourceDirectory = Join-Path $repo 'gui\Themes'
$themeOutputDirectory = Join-Path $outputDirectory 'Themes'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$iconAssets = Join-Path $repo 'packaging\Assets'
$iconSpecs = @(
    @{ Size = 16; Name = 'Square44x44Logo.targetsize-16.png' },
    @{ Size = 24; Name = 'Square44x44Logo.targetsize-24.png' },
    @{ Size = 32; Name = 'Square44x44Logo.targetsize-32.png' },
    @{ Size = 48; Name = 'Square44x44Logo.targetsize-48.png' },
    @{ Size = 256; Name = 'Square44x44Logo.targetsize-256.png' }
)
Add-Type -AssemblyName System.Drawing
$iconFrames = New-Object 'System.Collections.Generic.List[object]'
foreach ($spec in $iconSpecs) {
    $asset = Join-Path $iconAssets $spec.Name
    if (-not (Test-Path -LiteralPath $asset -PathType Leaf)) {
        throw "Required executable icon asset was not found: $asset"
    }
    $image = [Drawing.Image]::FromFile($asset)
    try {
        if ($image.Width -ne $spec.Size -or $image.Height -ne $spec.Size) {
            throw "Executable icon asset has incorrect dimensions: $asset"
        }
    } finally { $image.Dispose() }
    $iconFrames.Add([pscustomobject]@{
        Size = $spec.Size
        Data = [IO.File]::ReadAllBytes($asset)
    })
}
$iconStream = New-Object IO.MemoryStream
$iconWriter = New-Object IO.BinaryWriter($iconStream)
try {
    $iconWriter.Write([UInt16]0)
    $iconWriter.Write([UInt16]1)
    $iconWriter.Write([UInt16]$iconFrames.Count)
    $offset = 6 + 16 * $iconFrames.Count
    foreach ($frame in $iconFrames) {
        $dimension = if ($frame.Size -eq 256) { 0 } else { $frame.Size }
        $iconWriter.Write([byte]$dimension)
        $iconWriter.Write([byte]$dimension)
        $iconWriter.Write([byte]0)
        $iconWriter.Write([byte]0)
        $iconWriter.Write([UInt16]1)
        $iconWriter.Write([UInt16]32)
        $iconWriter.Write([UInt32]$frame.Data.Length)
        $iconWriter.Write([UInt32]$offset)
        $offset += $frame.Data.Length
    }
    foreach ($frame in $iconFrames) { $iconWriter.Write([byte[]]$frame.Data) }
    $iconWriter.Flush()
    [IO.File]::WriteAllBytes($iconFile, $iconStream.ToArray())
} finally {
    $iconWriter.Dispose()
    $iconStream.Dispose()
}
& $compiler /nologo /target:winexe /platform:x64 "/out:$output" "/win32icon:$iconFile" "/resource:$xaml,MainWindow.xaml" `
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
