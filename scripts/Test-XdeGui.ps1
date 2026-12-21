$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this test with Windows PowerShell 5.1.'
}
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    throw 'Run this test with the -STA switch.'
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
Add-Type -AssemblyName System.Drawing
$icon = [Drawing.Icon]::ExtractAssociatedIcon($executable)
if ($null -eq $icon) { throw 'The GUI executable has no associated application icon.' }
$iconBitmap = $icon.ToBitmap()
try {
    $corner = $iconBitmap.GetPixel(0, 0)
    if ($corner.R -ne 15 -or $corner.G -ne 27 -or $corner.B -ne 61) {
        throw 'The GUI executable icon does not contain the supplied app artwork.'
    }
} finally {
    $iconBitmap.Dispose()
    $icon.Dispose()
}
Write-Host 'PASS: executable contains the supplied HoloLens application icon.'
$type = $assembly.GetType('EmulatorControl', $true)
$flags = [Reflection.BindingFlags]'Static, NonPublic'
$statusError = [string][char]0x274C
$statusOk = [string][char]0x2705
$describeOriginalStatus = $type.GetMethod('DescribeOriginalEmulatorStatus', $flags)
$describeImageStatus = $type.GetMethod('DescribeImageStatus', $flags)
$describePatchedStatus = $type.GetMethod('DescribePatchedEmulatorStatus', $flags)
$describeCopilotStatus = $type.GetMethod('DescribeCopilotSkillStatus', $flags)
$missingOriginalStatus = [string]$describeOriginalStatus.Invoke($null, @('C:\missing HoloLens XDE'))
$missingImageStatus = [string]$describeImageStatus.Invoke($null, @('C:\missing HoloLens image.vhd'))
$missingPatchedStatus = [string]$describePatchedStatus.Invoke($null, @('C:\missing patched XDE'))
if (-not $missingOriginalStatus.StartsWith($statusError) -or
    -not $missingImageStatus.StartsWith($statusError) -or
    -not $missingPatchedStatus.StartsWith($statusError)) {
    throw 'Missing emulator components were not shown as errors.'
}
Write-Host 'PASS: missing original files, image and patched copy report error status.'
$shouldOfferRetry = $type.GetMethod('IsPreviousInstanceNotClosed', $flags)
foreach ($message in @(
    'XDE is already running.',
    'Timed out waiting for exclusive VHD access.',
    'The HoloLens 1 Emulator VM is Running. Stop it and close XDE.'
)) {
    if (-not $shouldOfferRetry.Invoke($null, @($message))) {
        throw "The previous-instance dialog was not selected for: $message"
    }
}
if ($shouldOfferRetry.Invoke($null, @('Required file not found.'))) {
    throw 'The previous-instance dialog was selected for an unrelated launch error.'
}
$readLogDelta = $type.GetMethod('ReadLogDelta', $flags)
$tailFixture = Join-Path ([IO.Path]::GetTempPath()) ('xde-gui-log-' + [guid]::NewGuid().ToString('N') + '.log')
try {
    [IO.File]::WriteAllText($tailFixture, "Preflight step 1`r`nPartial")
    $readArguments = [object[]]@([string]$tailFixture, [int]0, [bool]$false)
    if ($readLogDelta.Invoke([object]$null, [object[]]$readArguments) -ne "Preflight step 1`r`n") {
        throw 'Activity log tailing did not return a complete preflight line.'
    }
    [IO.File]::AppendAllText($tailFixture, " line`r`n")
    $readArguments[2] = $true
    if ($readLogDelta.Invoke([object]$null, [object[]]$readArguments) -ne "Partial line`r`n") {
        throw 'Activity log tailing did not retain and complete a partial line.'
    }
} finally {
    if (Test-Path -LiteralPath $tailFixture) { Remove-Item -LiteralPath $tailFixture }
}
Write-Host 'PASS: previous-instance detection and incremental activity-log tailing.'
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

$skillFixture = Join-Path ([IO.Path]::GetTempPath()) ('xde gui skill ' + [guid]::NewGuid().ToString('N'))
$fixtureRepo = Join-Path $skillFixture 'checkout'
$fixtureScripts = Join-Path $fixtureRepo 'scripts'
$fixtureSource = Join-Path $fixtureRepo '.github\skills\hololens-1-skill'
$fixtureDestination = Join-Path $skillFixture 'personal skill'
$patchedStatusFixture = Join-Path $skillFixture 'patched copy'
$imageStatusFixture = Join-Path $skillFixture 'Flash.vhd'
try {
    New-Item -ItemType Directory -Path $fixtureScripts,$fixtureSource -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo 'scripts\Install-CopilotSkill.ps1') -Destination $fixtureScripts
    Copy-Item -LiteralPath (Join-Path $repo 'scripts\XdeCli.ps1') -Destination $fixtureScripts
    Copy-Item -LiteralPath (Join-Path $repo '.github\skills\hololens-1-skill\SKILL.md') -Destination $fixtureSource
    $describeSkill = $type.GetMethod('DescribeSkillStatus', $flags)
    if ($describeSkill.Invoke($null, @([string]$fixtureRepo, [string]$fixtureDestination)) -notlike 'Not installed*') {
        throw 'Missing skill was not reported.'
    }

    Add-Type -AssemblyName PresentationFramework
    $xaml = $assembly.GetManifestResourceStream('MainWindow.xaml')
    try { $window = [Windows.Markup.XamlReader]::Load($xaml) } finally { $xaml.Dispose() }
    foreach ($name in @('ThemeLight', 'ThemeDark', 'ThemeY2K', 'MusicToggle', 'MarqueeBar',
        'OperationProgress', 'LaunchOriginal', 'BuildPatched', 'LaunchPatched',
        'EmulatorInstalledStatus', 'EmulatorImageStatus', 'EmulatorPatchedStatus', 'SkillStatus')) {
        if ($null -eq $window.FindName($name)) { throw "UI control is missing: $name" }
    }
    if ($window.FindName('BuildPatched').Content -ne 'Build patched emulator') {
        throw 'The separate patched-emulator build button is missing or mislabeled.'
    }
    $application = New-Object Windows.Application
    $themeManager = $assembly.GetType('HoloLensEmulatorPatch.Gui.ThemeManager', $true)
    $applyTheme = $themeManager.GetMethod('Apply', [Reflection.BindingFlags]'Static, Public')
    $themeValues = @{}
    foreach ($name in @('Light', 'Dark', 'Y2K')) {
        $theme = [Enum]::Parse($assembly.GetType('HoloLensEmulatorPatch.Gui.AppTheme', $true), $name)
        $applyTheme.Invoke($null, @($window, $theme))
        $background = $window.Resources['WindowBackground']
        if ($null -eq $background -or $null -eq $window.Resources['FocusBrush']) {
            throw "$name theme did not provide its required resources."
        }
        if ($application.Resources.Contains('WindowBackground')) {
            throw "$name theme was incorrectly applied to application resources instead of this window."
        }
        $themeValues[$name] = $background.ToString()
    }
    if ($themeValues.Light -eq $themeValues.Dark -or $themeValues.Dark -eq $themeValues.Y2K -or
        $themeValues.Light -eq $themeValues.Y2K) {
        throw 'Light, Dark and Y2K themes did not resolve to distinct window backgrounds.'
    }
    $chiptune = $assembly.GetType('HoloLensEmulatorPatch.Gui.Chiptune', $true)
    $startMusic = $chiptune.GetMethod('Start', [Reflection.BindingFlags]'Static, Public')
    $stopMusic = $chiptune.GetMethod('Stop', [Reflection.BindingFlags]'Static, Public')
    $isPlaying = $chiptune.GetProperty('IsPlaying', [Reflection.BindingFlags]'Static, Public')
    try {
        $startMusic.Invoke($null, @())
        if (-not $isPlaying.GetValue($null, $null)) { throw 'Chiptune did not enter the playing state.' }
    } finally {
        $stopMusic.Invoke($null, @())
    }
    if ($isPlaying.GetValue($null, $null)) {
        throw 'Chiptune did not stop when requested.'
    }
    Write-Host 'PASS: Light, Dark and Y2K window resources stay distinct with a live Application; chiptune starts and stops.'
    $repositoryInput = $window.FindName('SkillRepository')
    $repositoryRow = [Windows.Controls.Grid]::GetRow($repositoryInput)
    if ($repositoryRow -ge $repositoryInput.Parent.RowDefinitions.Count -or
        $repositoryRow -eq [Windows.Controls.Grid]::GetRow($window.FindName('ImagePath'))) {
        throw 'Skill repository field does not have its own grid row.'
    }
    $constructor = $type.GetConstructor([Reflection.BindingFlags]'Instance, NonPublic',
        $null, [Type[]]@([Windows.Window]), $null)
    $control = $constructor.Invoke(@($window))
    $setControlsEnabled = $type.GetMethod('SetControlsEnabled', [Reflection.BindingFlags]'Instance, NonPublic')
    $progress = $window.FindName('OperationProgress')
    $setControlsEnabled.Invoke($control, @($false))
    if ($progress.Visibility -ne [Windows.Visibility]::Visible) {
        throw 'The activity progress indicator was not shown during work.'
    }
    if ($window.FindName('BuildPatched').IsEnabled) {
        throw 'The patched-emulator build button remained enabled during an operation.'
    }
    $setControlsEnabled.Invoke($control, @($true))
    if ($progress.Visibility -ne [Windows.Visibility]::Collapsed) {
        throw 'The activity progress indicator was not hidden after work.'
    }
    if (-not $window.FindName('BuildPatched').IsEnabled) {
        throw 'The patched-emulator build button remained disabled after an operation.'
    }
    New-Item -ItemType Directory -Path $patchedStatusFixture | Out-Null
    foreach ($name in @('XDE.exe', 'Microsoft.Xde.Wmi.dll', 'Xde.NetworkCompatibility.dll')) {
        Set-Content -LiteralPath (Join-Path $patchedStatusFixture $name) -Value 'test patched component'
    }
    $window.FindName('PatchedDirectory').Text = $patchedStatusFixture
    if (-not $window.FindName('EmulatorPatchedStatus').Text.StartsWith($statusOk)) {
        throw 'A complete patched emulator copy was not shown as detected.'
    }
    Set-Content -LiteralPath $imageStatusFixture -Value 'test image'
    $window.FindName('ImagePath').Text = $imageStatusFixture
    if (-not $window.FindName('EmulatorImageStatus').Text.StartsWith($statusOk)) {
        throw 'An existing emulator image was not shown as detected.'
    }
    $field = $type.GetField('skillDirectory', [Reflection.BindingFlags]'Instance, NonPublic')
    $field.SetValue($control, $fixtureDestination)
    $window.FindName('SkillRepository').Text = $fixtureRepo
    $button = $window.FindName('InstallSkill')
    if ($window.FindName('SkillStatus').Text -notlike '*Not installed*') {
        throw 'GUI did not display the initial skill status.'
    }
    if (-not $window.FindName('SkillStatus').Text.StartsWith($statusError)) {
        throw 'A missing Copilot skill was not shown as an error.'
    }
    $button.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Button]::ClickEvent)))
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while (-not $button.IsEnabled -and $timer.Elapsed.TotalSeconds -lt 30) {
        $frame = New-Object Windows.Threading.DispatcherFrame
        $null = $window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background,
            [Action]{ $frame.Continue = $false })
        [Windows.Threading.Dispatcher]::PushFrame($frame)
        Start-Sleep -Milliseconds 50
    }
    if (-not $button.IsEnabled) { throw 'GUI skill installation timed out.' }
    $installedSkillStatus = [string]$describeCopilotStatus.Invoke(
        $null, @([string]$fixtureRepo, [string]$fixtureDestination))
    if (-not $window.FindName('SkillStatus').Text.StartsWith($statusOk) -or
        $window.FindName('SkillStatus').Text -notlike '*Copilot skill installed*' -or
        -not $installedSkillStatus.StartsWith($statusOk) -or
        $window.FindName('Log').Text -notlike '*Copilot skill installed successfully*' -or
        (Get-Content -LiteralPath (Join-Path $fixtureDestination 'patch-root.txt') -Raw).Trim() -ne $fixtureRepo) {
        throw 'GUI skill install did not produce the expected files and status.'
    }
    if ($describeSkill.Invoke($null, @('C:\different checkout', [string]$fixtureDestination)) -notlike '*different repository*') {
        throw 'Skill status missed a different configured checkout.'
    }
    Add-Content -LiteralPath (Join-Path $fixtureSource 'SKILL.md') -Value 'Update fixture'
    if ($describeSkill.Invoke($null, @([string]$fixtureRepo, [string]$fixtureDestination)) -notlike '*update available*') {
        throw 'Skill status missed an updated skill source.'
    }
    Remove-Item -LiteralPath (Join-Path $fixtureRepo 'scripts\XdeCli.ps1')
    if ($describeSkill.Invoke($null, @([string]$fixtureRepo, [string]$fixtureDestination)) -notlike '*CLI is missing*') {
        throw 'Skill status missed a missing configured CLI.'
    }
    Remove-Item -LiteralPath (Join-Path $fixtureDestination 'SKILL.md')
    if ($describeSkill.Invoke($null, @([string]$fixtureRepo, [string]$fixtureDestination)) -notlike 'Incomplete*') {
        throw 'Skill status missed an incomplete installation.'
    }
    $button.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Button]::ClickEvent)))
    if ($window.FindName('Log').Text -notlike '*Skill CLI not found*' -or -not $button.IsEnabled) {
        throw 'GUI did not report a missing CLI without starting installation.'
    }
    Write-Host 'PASS: GUI skill button, installed files, and missing, stale, different and incomplete status.'
} finally {
    if (Test-Path -LiteralPath $patchedStatusFixture) {
        Remove-Item -LiteralPath $patchedStatusFixture -Recurse -Force
    }
    if (Test-Path -LiteralPath $imageStatusFixture) {
        Remove-Item -LiteralPath $imageStatusFixture -Force
    }
    foreach ($path in @(
        (Join-Path $fixtureDestination 'SKILL.md'),
        (Join-Path $fixtureDestination 'patch-root.txt'),
        (Join-Path $fixtureSource 'SKILL.md'),
        (Join-Path $fixtureScripts 'Install-CopilotSkill.ps1'),
        (Join-Path $fixtureScripts 'XdeCli.ps1')
    )) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
    foreach ($path in @(
        $fixtureDestination, $fixtureSource,
        (Join-Path $fixtureRepo '.github\skills'),
        (Join-Path $fixtureRepo '.github'),
        $fixtureScripts, $fixtureRepo, $skillFixture
    )) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
}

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
    @'
param([string]$Mode, [string]$OriginalDirectory, [string]$PatchedDirectory, [string]$ImagePath)
    Write-Host 'Preflight: checking mocked VHD access.'
    Start-Sleep -Seconds 2
throw 'Timed out waiting for exclusive VHD access after 60 seconds.'
'@ | Set-Content -LiteralPath (Join-Path $fixture 'Start-Xde.ps1')
    $failureLog = Join-Path $fixture 'Patched-failure.log'
    $failureArguments = @('-NoProfile', '-NonInteractive', '-File',
        $quote.Invoke($null, @([string](Join-Path $fixture 'Invoke-XdeLaunch.ps1'))),
        '-Mode', 'Patched', '-PatchedDirectory', $quote.Invoke($null, @('C:\test patched\')),
        '-ImagePath', $quote.Invoke($null, @('C:\test image\Flash.vhd')),
        '-LogPath', $quote.Invoke($null, @([string]$failureLog)))
    $failureProcess = Start-Process -FilePath $windowsPowerShell `
        -ArgumentList ($failureArguments -join ' ') -PassThru -NoNewWindow
    $streamWatch = [Diagnostics.Stopwatch]::StartNew()
    $preflightStreamed = $false
    while (-not $failureProcess.HasExited -and $streamWatch.Elapsed.TotalSeconds -lt 10) {
        if ((Test-Path -LiteralPath $failureLog -PathType Leaf) -and
            (Get-Content -LiteralPath $failureLog -Raw -Encoding UTF8) -like '*Preflight: checking mocked VHD access.*') {
            $preflightStreamed = $true
            break
        }
        Start-Sleep -Milliseconds 100
    }
    if (-not $preflightStreamed) {
        $failureProcess.WaitForExit()
        throw 'The elevation helper did not stream preflight output while the launch was still running.'
    }
    if ($failureProcess.HasExited) {
        throw 'The elevation helper completed before its delayed preflight check.'
    }
    $failureProcess.WaitForExit()
    $failureProcess.Refresh()
    $failureText = Get-Content -LiteralPath $failureLog -Raw -Encoding UTF8
    if ($failureText -notlike '*Timed out waiting for exclusive VHD access after 60 seconds*' -or
        $failureText -match '楔敭') {
        throw "The elevated helper did not preserve the readable VHD timeout error. Log: $failureText"
    }
    $synchronousLog = Join-Path $fixture 'Patched-failure-synchronous.log'
    $synchronousArguments = @($failureArguments)
    $synchronousArguments[$synchronousArguments.Count - 1] = $quote.Invoke($null, @([string]$synchronousLog))
    $synchronousProcess = Start-Process -FilePath $windowsPowerShell `
        -ArgumentList ($synchronousArguments -join ' ') -Wait -PassThru -NoNewWindow
    if ($synchronousProcess.ExitCode -ne 1) {
        throw "The elevation helper returned unexpected failure exit code $($synchronousProcess.ExitCode)."
    }
    Write-Host 'PASS: elevated helper preserves launch errors as readable UTF-8.'
    Write-Host 'PASS: both GUI launch modes reach the launcher with only the selected directory.'
} finally {
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
}
