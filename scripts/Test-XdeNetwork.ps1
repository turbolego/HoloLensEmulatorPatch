param(
    [Parameter(Mandatory = $true)][string]$EmulatorDirectory,
    [switch]$ExpectPatched
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Use Windows PowerShell 5.1.' }
Add-Type -Path (Join-Path $EmulatorDirectory 'Microsoft.Xde.Wmi.dll')
$service = [Microsoft.Xde.Wmi.XdeHyperVManagementService]::GetService()
$switch = $service.FindDefaultSwitch()
$info = $service.GetSwitchInformation($switch)
$infoAddress = $info.GetType().GetProperty('HostIpAddress').GetValue($info, $null)
$infoMask = $info.GetType().GetProperty('HostIpMask').GetValue($info, $null)
$adapter = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
    Where-Object {$_.GetPhysicalAddress().ToString() -eq $info.HostMacAddress})[0]
$expected = @($adapter.GetIPProperties().UnicastAddresses |
    Where-Object {$_.Address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork})[0]
if ($ExpectPatched) {
    if ($infoAddress -ne $expected.Address.ToString() -or
        $infoMask -ne $expected.IPv4Mask.ToString()) {
        throw "Patched XDE returned the wrong host pair: $infoAddress/$infoMask."
    }
    Add-Type -Path (Join-Path $EmulatorDirectory 'Xde.NetworkCompatibility.dll')
    $unusedMac = '020000000000'
    if (@([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
        Where-Object {$_.GetPhysicalAddress().ToString() -eq $unusedMac}).Count) {
        throw 'The negative-test MAC unexpectedly exists on this host.'
    }
    [string]$address = $null
    [string]$mask = $null
    if ([XdeCompatibility.HostAddressLookup]::TryResolve($unusedMac, [ref]$address, [ref]$mask) -or
        $address -or $mask) {
        throw 'The fallback incorrectly selected an unrelated network adapter.'
    }
} elseif ($infoAddress -or $infoMask) {
    throw 'Original XDE no longer reproduces the missing Default Switch address.'
}

$legacySwitches = @(Get-WmiObject -Namespace 'root\virtualization\v2' -Class Msvm_VirtualEthernetSwitch |
    Where-Object ElementName -eq 'Microsoft Emulator NAT Switch')
$legacyPreserved = $null
if ($legacySwitches.Count -gt 0) {
    $legacyInfo = $service.GetSwitchInformation($legacySwitches[0])
    $legacyAddress = $legacyInfo.GetType().GetProperty('HostIpAddress').GetValue($legacyInfo, $null)
    $legacyMask = $legacyInfo.GetType().GetProperty('HostIpMask').GetValue($legacyInfo, $null)
    $legacyAdapter = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
        Where-Object {$_.GetPhysicalAddress().ToString() -eq $legacyInfo.HostMacAddress})[0]
    $legacyExpected = @($legacyAdapter.GetIPProperties().UnicastAddresses |
        Where-Object {$_.Address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork})[0]
    if ($legacyAddress -ne $legacyExpected.Address.ToString() -or
        $legacyMask -ne $legacyExpected.IPv4Mask.ToString()) {
        throw "Existing legacy-WMI adapter behavior changed: $legacyAddress/$legacyMask."
    }
    $legacyPreserved = $true
} else {
    Write-Warning 'Legacy-WMI preservation check skipped: no existing Microsoft Emulator NAT Switch. No switch was created.'
}
[pscustomobject]@{
    Patched = $ExpectPatched.IsPresent
    Switch = $info.Name
    HostMacAddress = $info.HostMacAddress
    HostIpAddress = $infoAddress
    HostIpMask = $infoMask
    ExpectedHostIpAddress = $expected.Address.ToString()
    ExpectedHostIpMask = $expected.IPv4Mask.ToString()
    LegacyWmiAdapterPreserved = $legacyPreserved
    UnrelatedAdapterRejected = $ExpectPatched.IsPresent
    Result = 'PASS'
} | ConvertTo-Json
