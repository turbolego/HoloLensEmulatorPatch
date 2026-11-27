param(
    [Parameter(Mandatory = $true)][string]$SourceDirectory,
    [Parameter(Mandatory = $true)][string]$DestinationDirectory,
    [Parameter(Mandatory = $true)][string]$CecilPath,
    [Parameter(Mandatory = $true)][string]$CursorRepairScript
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell 5.1.'
}
$source = (Resolve-Path -LiteralPath $SourceDirectory).Path
$sourceWmi = Join-Path $source 'Microsoft.Xde.Wmi.dll'
$expectedHash = 'B475F9CD6D3804BF4767D5DC67B61E7BF3C8012C5FA5D285524091FA8B409E4D'
if ((Get-FileHash -LiteralPath $sourceWmi -Algorithm SHA256).Hash -ne $expectedHash) {
    throw 'The source WMI assembly must match the inspected installed Microsoft build.'
}

& $CursorRepairScript -SourceDirectory $source -DestinationDirectory $DestinationDirectory -CecilPath $CecilPath
$destination = (Resolve-Path -LiteralPath $DestinationDirectory).Path
$helperPath = Join-Path $destination 'Xde.NetworkCompatibility.dll'
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:library `
    "/out:$helperPath" (Join-Path $PSScriptRoot 'HostAddressLookup.cs')
if ($LASTEXITCODE -ne 0) { throw 'Network helper compilation failed.' }
Add-Type -Path $CecilPath
$helperToSign = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($helperPath)
$rsa = New-Object Security.Cryptography.RSACryptoServiceProvider 2048
$rsa.PersistKeyInCsp = $false
try {
    $signing = New-Object Mono.Cecil.WriterParameters
    $signing.StrongNameKeyBlob = $rsa.ExportCspBlob($true)
    $helperToSign.Write($helperPath + '.signed', $signing)
} finally {
    $rsa.Dispose()
    $helperToSign.Dispose()
}
Move-Item -LiteralPath ($helperPath + '.signed') -Destination $helperPath -Force
if ([Reflection.AssemblyName]::GetAssemblyName($helperPath).GetPublicKeyToken().Length -eq 0) {
    throw 'The helper must have a strong name for the existing WMI assembly reference.'
}
$assembly = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($sourceWmi)
$helper = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($helperPath)
try {
    $module = $assembly.MainModule
    $service = @($module.Types | Where-Object FullName -eq 'Microsoft.Xde.Wmi.XdeHyperVManagementService')
    $type = @($service[0].NestedTypes | Where-Object Name -eq 'XdeVirtualSwitchInformation')
    $method = @($type[0].Methods | Where-Object Name -eq 'DetectHostIpAddressAndMask')[0]
    if ($method.Body.CodeSize -ne 265 -or $method.Body.ExceptionHandlers.Count -ne 0) {
        throw 'Unexpected host-address detection method.'
    }
    $returns = @($method.Body.Instructions | Where-Object {$_.OpCode.Code -eq [Mono.Cecil.Cil.Code]::Ret})
    if ($returns.Count -ne 3 -or $returns[1].Previous.OpCode.Code -ne [Mono.Cecil.Cil.Code]::Brtrue_S) {
        throw 'Could not identify the missing-WMI-instance return.'
    }
    $fallbackReturn = $returns[1]
    $helperType = @($helper.MainModule.Types | Where-Object FullName -eq 'XdeCompatibility.HostAddressLookup')[0]
    $resolve = $module.ImportReference(@($helperType.Methods | Where-Object Name -eq 'TryResolve')[0])
    $getMac = @($type[0].Methods | Where-Object Name -eq 'get_HostMacAddress')[0]
    $ip = @($type[0].Fields | Where-Object Name -eq 'hostIpAddress')[0]
    $mask = @($type[0].Fields | Where-Object Name -eq 'hostIpMask')[0]
    $il = $method.Body.GetILProcessor()
    $fallback = @(
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldarg_0)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Call, $getMac)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldarg_0)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldflda, $ip)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldarg_0)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldflda, $mask)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Call, $resolve)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Pop)
    )
    foreach ($instruction in $fallback) {
        $il.InsertBefore($fallbackReturn, $instruction)
    }
    $assembly.Write((Join-Path $destination 'Microsoft.Xde.Wmi.dll'))
} finally {
    $assembly.Dispose()
    $helper.Dispose()
}
if ((Get-FileHash -LiteralPath $sourceWmi -Algorithm SHA256).Hash -ne $expectedHash) {
    throw 'The source WMI assembly changed.'
}
[pscustomobject]@{
    PatchedWmi = Join-Path $destination 'Microsoft.Xde.Wmi.dll'
    PatchedWmiSha256 = (Get-FileHash (Join-Path $destination 'Microsoft.Xde.Wmi.dll')).Hash
    Helper = $helperPath
    Change = 'Only when legacy WMI has no adapter instance: resolve paired IPv4/mask using the same host MAC through NetworkInterface.'
    NetworkSettingsChanged = $false
} | ConvertTo-Json
