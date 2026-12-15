[CmdletBinding()]
param(
    [string]$ProductId = '9MWST2VC7S2S'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$storeCli = Get-Command msstore -CommandType Application -ErrorAction SilentlyContinue
if ($null -eq $storeCli) {
    throw 'Microsoft Store CLI was not found on PATH. Install it and open a new PowerShell session.'
}
$tenantId = Read-Host 'Microsoft Entra tenant ID'
$clientId = Read-Host 'Microsoft Entra application client ID'
$sellerId = Read-Host 'Partner Center seller ID'
$secureSecret = Read-Host 'Client secret VALUE (not its ID)' -AsSecureString
$secretPointer = [IntPtr]::Zero
$clientSecret = $null

try {
    if ([string]::IsNullOrWhiteSpace($tenantId) -or
        [string]::IsNullOrWhiteSpace($clientId) -or
        [string]::IsNullOrWhiteSpace($sellerId) -or
        $secureSecret.Length -eq 0) {
        throw 'All four Store credentials are required.'
    }

    $secretPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureSecret)
    $clientSecret = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($secretPointer)

    Write-Host 'Testing Microsoft Store CLI authentication. Verbose output may contain diagnostic details; do not share it unredacted.'
    & $storeCli.Source reconfigure `
        --tenantId $tenantId `
        --sellerId $sellerId `
        --clientId $clientId `
        --clientSecret $clientSecret `
        --verbose
    $reconfigureExitCode = $LASTEXITCODE
    $clientSecret = $null
    if ($reconfigureExitCode -ne 0) {
        throw "Store CLI authentication/configuration failed with exit code $reconfigureExitCode."
    }

    Write-Host "Authentication succeeded. Checking read access to Store product $ProductId."
    & $storeCli.Source apps get $ProductId --verbose
    if ($LASTEXITCODE -ne 0) {
        throw "Store app lookup failed with exit code $LASTEXITCODE. Check Partner Center authorization and product access."
    }

    Write-Host 'PASS: Store CLI authenticated and retrieved the product.'
} finally {
    $clientSecret = $null
    if ($secretPointer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secretPointer)
    }
    if ($null -ne $secureSecret) {
        $secureSecret.Dispose()
    }
}
