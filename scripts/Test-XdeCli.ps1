$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this test with Windows PowerShell 5.1.'
}
Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility

$installer = Join-Path $PSScriptRoot 'Install-CopilotSkill.ps1'
$destination = Join-Path ([IO.Path]::GetTempPath()) ('xde-skill-' + [guid]::NewGuid().ToString('N'))
try {
    & $installer -DestinationDirectory $destination
    $skill = Join-Path $destination 'SKILL.md'
    $config = Join-Path $destination 'patch-root.txt'
    $source = Join-Path $PSScriptRoot '..\.github\skills\hololens-1-emulator\SKILL.md'
    if ((Get-Content -LiteralPath $skill -Raw) -ne (Get-Content -LiteralPath $source -Raw) -or
        (Get-Content -LiteralPath $config -Raw).Trim() -ne [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))) {
        throw 'Skill installation did not preserve the source and repository path.'
    }
    Set-Content -LiteralPath $skill -Value 'existing skill'
    $rejected = $false
    try { & $installer -DestinationDirectory $destination } catch { $rejected = $true }
    if (-not $rejected -or (Get-Content -LiteralPath $skill -Raw).Trim() -ne 'existing skill') {
        throw 'Existing skill files were overwritten without -Force.'
    }
    & $installer -DestinationDirectory $destination -Force
    if ((Get-Content -LiteralPath $skill -Raw) -ne (Get-Content -LiteralPath $source -Raw)) {
        throw 'Explicit update did not restore the skill.'
    }
    Write-Host 'PASS: personal skill install, collision guard, and explicit update.'
} finally {
    if (Test-Path -LiteralPath $destination) {
        foreach ($name in @('SKILL.md', 'patch-root.txt')) {
            $file = Join-Path $destination $name
            if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
        }
        Remove-Item -LiteralPath $destination
    }
}

$global:XdeCliTest = @{
    Directory = 'C:\XDE test\Patched'
    Image = Join-Path ([IO.Path]::GetTempPath()) ('xde-cli-' + [guid]::NewGuid().ToString('N') + '.vhd')
    Processes = @()
    Running = $false
    FailProcessQuery = $false
    HelperExists = $true
    Launch = $null
}
function Get-CimInstance {
    param($ClassName, $Filter, $ErrorAction)
    if ($ClassName -ne 'Win32_Process' -or $Filter -ne "Name = 'XDE.exe'") { throw 'Unexpected process query.' }
    if ($global:XdeCliTest.FailProcessQuery) { throw 'Process query failed.' }
    $global:XdeCliTest.Processes
}
function Get-Process {
    param($Name, $ErrorAction)
    if ($global:XdeCliTest.Running) { [pscustomobject]@{ Id = 42 } }
}
function Test-Path {
    param($LiteralPath, $PathType)
    if ($LiteralPath -eq (Join-Path $global:XdeCliTest.Directory 'Xde.NetworkCompatibility.dll')) {
        return $global:XdeCliTest.HelperExists
    }
    if ($LiteralPath -in @(
        (Join-Path $global:XdeCliTest.Directory 'XDE.exe'),
        (Join-Path $global:XdeCliTest.Directory 'Microsoft.Xde.Wmi.dll'),
        $global:XdeCliTest.Image
    )) { return $true }
    return $false
}
function Get-FileHash {
    param($LiteralPath, $Algorithm)
    [pscustomobject]@{ Hash = 'MODIFIED' }
}
function Get-VM {
    param($Name, $ErrorAction)
    [pscustomobject]@{ State = 'Off' }
}
function Start-Process {
    param($FilePath, $ArgumentList, [switch]$PassThru)
    $global:XdeCliTest.Launch = @{ FilePath = $FilePath; Arguments = @($ArgumentList) }
    [pscustomobject]@{ Id = 1234 }
}

$cli = Join-Path $PSScriptRoot 'XdeCli.ps1'
try {
    [IO.File]::WriteAllText($global:XdeCliTest.Image, 'test disk')
    $parameters = @{ PatchedDirectory = $global:XdeCliTest.Directory; ImagePath = $global:XdeCliTest.Image }
    $status = & $cli status @parameters | ConvertFrom-Json
    if (@($status.Processes).Count -ne 0 -or -not $status.PatchedExeExists -or
        -not $status.PatchedWmiExists -or -not $status.NetworkHelperExists -or -not $status.ImageExists) {
        throw 'Empty status or file checks were incorrect.'
    }
    $global:XdeCliTest.Processes = @(
        [pscustomobject]@{ ProcessId = 1; ExecutablePath = 'c:\xde TEST\patched\XDE.exe' },
        [pscustomobject]@{ ProcessId = 2; ExecutablePath = 'C:\Other\XDE.exe' },
        [pscustomobject]@{ ProcessId = 3; ExecutablePath = $null }
    )
    $status = & $cli status @parameters | ConvertFrom-Json
    if (@($status.Processes).Count -ne 3 -or $status.Processes[0].IsPatched -ne $true -or
        $status.Processes[1].IsPatched -ne $false -or $null -ne $status.Processes[2].IsPatched) {
        throw 'Status did not distinguish patched, original, and inaccessible process paths.'
    }
    $global:XdeCliTest.FailProcessQuery = $true
    $rejected = $false
    try { & $cli status @parameters } catch { $rejected = $_.Exception.Message -like '*Process query failed*' }
    if (-not $rejected) { throw 'Status hid a process-query failure.' }
    $global:XdeCliTest.FailProcessQuery = $false
    $global:XdeCliTest.HelperExists = $false
    $status = & $cli status @parameters | ConvertFrom-Json
    if ($status.NetworkHelperExists) { throw 'Status missed the missing helper.' }
    $global:XdeCliTest.HelperExists = $true
    & $cli start @parameters -VhdAccessTimeoutSeconds 0
    if ($global:XdeCliTest.Launch.FilePath -ne (Join-Path $global:XdeCliTest.Directory 'XDE.exe') -or
        $global:XdeCliTest.Launch.Arguments -notcontains ('"{0}"' -f $global:XdeCliTest.Image)) {
        throw 'CLI did not forward the patched executable and image to the launcher.'
    }
    $global:XdeCliTest.Launch = $null
    $global:XdeCliTest.Running = $true
    $rejected = $false
    try { & $cli start @parameters } catch { $rejected = $_.Exception.Message -like '*XDE is already running*' }
    if (-not $rejected -or $null -ne $global:XdeCliTest.Launch) {
        throw 'CLI failed to propagate the running-XDE guard.'
    }
    Write-Host 'PASS: CLI status, process identification, patched launch, and launch guard.'
} finally {
    [IO.File]::Delete($global:XdeCliTest.Image)
}
