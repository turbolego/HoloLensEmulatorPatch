param(
    [AllowEmptyString()]
    [string]$Version,
    [Parameter(Mandatory = $true)]
    [string]$CurrentVersion
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ($CurrentVersion -notmatch '^\d{1,5}\.\d{1,5}\.\d{1,5}\.\d{1,5}$' -or
    @($CurrentVersion.Split('.') | Where-Object { [int]$_ -gt 65535 }).Count -gt 0) {
    throw "The package manifest contains an invalid version: $CurrentVersion"
}
$current = [version]$CurrentVersion

if ([string]::IsNullOrWhiteSpace($Version)) {
    if ($current.Build -ge 65535) {
        throw "Cannot auto-increment package version $current because its build component is already at the maximum."
    }
    $Version = '{0}.{1}.{2}.0' -f $current.Major, $current.Minor, ($current.Build + 1)
}

if ($Version -notmatch '^\d{1,5}\.\d{1,5}\.\d{1,5}\.0$' -or
    @($Version.Split('.') | Where-Object { [int]$_ -gt 65535 }).Count -gt 0) {
    throw 'The package version must have four numeric segments from 0 to 65535 and a revision of 0.'
}
if ([version]$Version -le $current) {
    throw "The package version $Version must be greater than the current manifest version $current."
}

Write-Output $Version
