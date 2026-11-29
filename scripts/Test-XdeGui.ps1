$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this test with Windows PowerShell 5.1.'
}

$repo = Split-Path -Parent $PSScriptRoot
$executable = Join-Path $repo 'artifacts\HoloLensEmulatorGui.exe'
if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) {
    throw 'Build the WPF control panel before running this test.'
}
if (-not (Test-Path -LiteralPath (Join-Path $repo 'scripts\Invoke-XdeLaunch.ps1') -PathType Leaf)) {
    throw 'The elevation helper is missing.'
}
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CommandLineTest
{
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CommandLineToArgvW(string commandLine, out int count);
    [DllImport("kernel32.dll")]
    private static extern IntPtr LocalFree(IntPtr memory);
    public static string ParseArgument(string argument)
    {
        int count;
        IntPtr argv = CommandLineToArgvW("test.exe " + argument, out count);
        if (argv == IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
        try {
            if (count != 2) throw new InvalidOperationException("Expected one argument.");
            return Marshal.PtrToStringUni(Marshal.ReadIntPtr(argv, IntPtr.Size));
        } finally { LocalFree(argv); }
    }
}
'@
$assembly = [Reflection.Assembly]::LoadFrom($executable)
$type = $assembly.GetType('EmulatorControl', $true)
$flags = [Reflection.BindingFlags]'Static, NonPublic'
$quote = $type.GetMethod('QuoteArgument', $flags)
$fullPath = $type.GetMethod('FullPath', $flags)
$describeFile = $type.GetMethod('DescribeFile', $flags)
foreach ($value in @('C:\Program Files\XDE', 'C:\', '\\server\share\folder\', 'a"b', '')) {
    $encoded = $quote.Invoke($null, @($value))
    if ([CommandLineTest]::ParseArgument($encoded) -cne $value) {
        throw "Command-line argument did not round-trip: $value"
    }
}
foreach ($value in @('', 'relative\folder', 'C:relative')) {
    $failed = $false
    try { $null = $fullPath.Invoke($null, @($value, 'Test path')) }
    catch {
        $exception = $_.Exception
        while ($null -ne $exception.InnerException -and $exception -isnot [ArgumentException]) {
            $exception = $exception.InnerException
        }
        if ($exception -isnot [ArgumentException]) { throw }
        $failed = $true
    }
    if (-not $failed) { throw "Non-absolute or empty path was accepted: $value" }
}
if ($fullPath.Invoke($null, @('C:\XDE test\', 'Test path')) -ne 'C:\XDE test\') {
    throw 'An absolute path was not preserved.'
}
if ($describeFile.Invoke($null, @('C:\bad"folder', 'XDE.exe')) -notlike 'invalid path (*)') {
    throw 'Diagnostics did not report an invalid folder path.'
}
Write-Host 'PASS: GUI argument quoting, path validation and invalid-path diagnostics.'

$fixture = Join-Path ([IO.Path]::GetTempPath()) ('xde-gui-helper-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $fixture | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo 'scripts\Invoke-XdeLaunch.ps1') -Destination $fixture
    @'
param([string]$Mode, [string]$OriginalDirectory, [string]$PatchedDirectory, [string]$ImagePath)
if ($Mode -eq 'Original') {
    if ($OriginalDirectory -ne 'C:\test original\' -or $PatchedDirectory) { throw 'Incorrect original parameters.' }
} else {
    if ($PatchedDirectory -ne 'C:\test patched\' -or $OriginalDirectory) { throw 'Incorrect patched parameters.' }
}
if ($ImagePath -ne 'C:\test image\Flash.vhd') { throw 'Incorrect image path.' }
Write-Output "PASS: $Mode helper reached launcher."
'@ | Set-Content -LiteralPath (Join-Path $fixture 'Start-Xde.ps1')
    $windowsPowerShell = Join-Path $PSHOME 'powershell.exe'
    foreach ($mode in @('Original', 'Patched')) {
        $logPath = Join-Path $fixture ($mode + '.log')
        $parameters = @{
            Mode = $mode
            ImagePath = 'C:\test image\Flash.vhd'
            LogPath = $logPath
        }
        if ($mode -eq 'Original') { $parameters.OriginalDirectory = 'C:\test original\' }
        else { $parameters.PatchedDirectory = 'C:\test patched\' }
        $arguments = @('-NoProfile', '-NonInteractive', '-File',
            $quote.Invoke($null, @([string](Join-Path $fixture 'Invoke-XdeLaunch.ps1'))))
        foreach ($name in $parameters.Keys) {
            $arguments += '-' + $name
            $arguments += $quote.Invoke($null, @([string]$parameters[$name]))
        }
        $process = Start-Process -FilePath $windowsPowerShell -ArgumentList ($arguments -join ' ') -Wait -PassThru -NoNewWindow
        if ($process.ExitCode -ne 0 -or
            (Get-Content -LiteralPath $logPath -Raw).Trim() -ne "PASS: $mode helper reached launcher.") {
            throw "$mode GUI helper failed when only its selected directory was provided."
        }
    }
    Write-Host 'PASS: both GUI launch modes reach the launcher with only the selected directory.'
} finally {
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
}
