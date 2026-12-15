param(
    [AllowEmptyString()]
    [string]$Version,
    [string[]]$StoreVersions = @()
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ([string]::IsNullOrWhiteSpace($Version)) {
    $validVersions = @($StoreVersions | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($validVersions.Count -eq 0) {
        throw 'No Store package versions were found; provide a package version explicitly.'
    }

    foreach ($storeVersion in $validVersions) {
        if ($storeVersion -notmatch '^\d{1,5}\.\d{1,5}\.\d{1,5}\.\d{1,5}$' -or
            @($storeVersion.Split('.') | Where-Object { [int]$_ -gt 65535 }).Count -gt 0) {
            throw "The Store returned an invalid package version: $storeVersion"
        }
    }

    $latestVersion = $validVersions | ForEach-Object { [version]$_ } |
        Sort-Object -Descending | Select-Object -First 1
    $major = $latestVersion.Major
    $minor = $latestVersion.Minor
    $build = $latestVersion.Build
    if ($build -lt 65535) {
        $build++
    } elseif ($minor -lt 65535) {
        $minor++
        $build = 0
    } elseif ($major -lt 65535) {
        $major++
        $minor = 0
        $build = 0
    } else {
        throw "No higher package version is available after $latestVersion."
    }
    $Version = "$major.$minor.$build.0"
}

if ($Version -notmatch '^\d{1,5}\.\d{1,5}\.\d{1,5}\.0$' -or
    @($Version.Split('.') | Where-Object { [int]$_ -gt 65535 }).Count -gt 0) {
    throw 'The package version must have four numeric segments from 0 to 65535 and a revision of 0.'
}

Write-Output $Version
